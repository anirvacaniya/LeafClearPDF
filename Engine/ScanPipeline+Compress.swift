import Foundation
import CoreGraphics
import ImageIO
import PDFKit

extension ScanPipeline {
    struct IAMaskPlan {
        let stream: CGPDFStreamRef
        let dict: CGPDFDictionaryRef
        let width: Int
        let height: Int
        let bpc: Int
        let isStencil: Bool
        let decode: (Double, Double)?
    }

    /// 1:1 v35.html hasMaskKey(f): 8 MB chunked byte scan for literal `/Mask` or `/SMask`
    /// before doing any per-page PDF object traversal.
    static func hasMaskKey(in url: URL) -> Bool {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? fh.close() }
        let chunkSize = 8 * 1024 * 1024
        var tail = Data()
        while true {
            let chunk = (try? fh.read(upToCount: chunkSize)) ?? Data()
            if chunk.isEmpty { break }
            var buf = Data()
            buf.reserveCapacity(tail.count + chunk.count)
            buf.append(tail)
            buf.append(chunk)
            let found = buf.withUnsafeBytes { raw -> Bool in
                guard let p = raw.bindMemory(to: UInt8.self).baseAddress else { return false }
                let n = buf.count
                var i = 2
                while i + 3 < n {
                    if p[i] == 0x4D && p[i + 1] == 0x61 && p[i + 2] == 0x73 && p[i + 3] == 0x6B { // "Mask"
                        if p[i - 1] == 0x2F || (p[i - 1] == 0x53 && p[i - 2] == 0x2F) { // "/Mask" or "/SMask"
                            return true
                        }
                    }
                    i += 1
                }
                return false
            }
            if found { return true }
            if buf.count >= 8 {
                tail = buf.suffix(8)
            } else {
                tail = buf
            }
        }
        return false
    }

    /// 1:1 v35.html IA.walk + IA.plan:
    /// Walks XObjects (up to depth 3 inside /Form) looking ONLY for grayscale /Mask or /SMask
    /// sub-streams attached to /Image XObjects, picks the largest-area mask, and validates
    /// aspect ratio <= 4% vs page and total pixels <= 4.5e7.
    static func planIAMask(for cgPage: CGPDFPage) -> IAMaskPlan? {
        guard let pageDict = cgPage.dictionary else { return nil }
        let (visW, visH) = visiblePageSize(cgPage: cgPage)
        guard visW > 0, visH > 0 else { return nil }
        let pageAspect = Double(visW) / Double(visH)

        var candidates: [IAMaskPlan] = []

        walkImageXObjects(in: pageDict, maxDepth: 3) { _, imgDict in
            final class MaskHolder {
                var masks: [(CGPDFStreamRef, CGPDFDictionaryRef)] = []
            }
            let mh = MaskHolder()
            let ptr = Unmanaged.passUnretained(mh).toOpaque()
            CGPDFDictionaryApplyFunction(imgDict, { keyPtr, obj, info in
                guard let info else { return }
                let keyName = String(cString: keyPtr)
                guard keyName.contains("Mask") else { return }
                var mst: CGPDFStreamRef?
                guard CGPDFObjectGetValue(obj, .stream, &mst), let mst,
                      let mdict = CGPDFStreamGetDictionary(mst) else { return }
                var csObj: CGPDFObjectRef?
                if CGPDFDictionaryGetObject(mdict, "ColorSpace", &csObj), let csObj {
                    var csName: UnsafePointer<CChar>?
                    if CGPDFObjectGetValue(csObj, .name, &csName), let csName {
                        let cs = String(cString: csName)
                        guard cs == "DeviceGray" || cs == "G" else { return }
                    } else {
                        return
                    }
                }
                let holder = Unmanaged<MaskHolder>.fromOpaque(info).takeUnretainedValue()
                holder.masks.append((mst, mdict))
            }, ptr)

            for (mst, mdict) in mh.masks {
                var wInt: CGPDFInteger = 0
                var hInt: CGPDFInteger = 0
                guard CGPDFDictionaryGetInteger(mdict, "Width", &wInt),
                      CGPDFDictionaryGetInteger(mdict, "Height", &hInt),
                      wInt > 0, hInt > 0 else { continue }
                var isMaskBool: CGPDFBoolean = 0
                let isStencil = CGPDFDictionaryGetBoolean(mdict, "ImageMask", &isMaskBool) && isMaskBool != 0
                var bpcInt: CGPDFInteger = 8
                if isStencil {
                    bpcInt = 1
                } else {
                    _ = CGPDFDictionaryGetInteger(mdict, "BitsPerComponent", &bpcInt)
                    if bpcInt <= 0 { bpcInt = 8 }
                }
                var dec: (Double, Double)? = nil
                var decArr: CGPDFArrayRef?
                if CGPDFDictionaryGetArray(mdict, "Decode", &decArr), let decArr, CGPDFArrayGetCount(decArr) >= 2 {
                    var d0: CGPDFReal = 0, d1: CGPDFReal = 1
                    CGPDFArrayGetNumber(decArr, 0, &d0)
                    CGPDFArrayGetNumber(decArr, 1, &d1)
                    dec = (Double(d0), Double(d1))
                }
                candidates.append(IAMaskPlan(
                    stream: mst,
                    dict: mdict,
                    width: Int(wInt),
                    height: Int(hInt),
                    bpc: Int(bpcInt),
                    isStencil: isStencil,
                    decode: dec
                ))
            }
        }

        guard let pick = candidates.max(by: { $0.width * $0.height < $1.width * $1.height }) else {
            return nil
        }
        let maskAspect = Double(pick.width) / Double(pick.height)
        guard abs(maskAspect / pageAspect - 1.0) <= 0.04,
              Double(pick.width) * Double(pick.height) <= 4.5e7 else {
            return nil
        }
        return pick
    }

    /// 1:1 v35.html iaDec.binarize: Otsu threshold + 6% page-border polarity detection
    /// (page border is always background) -> always outputs white background (255) / black ink (0).
    static func binarizeIAMaskGray(_ g: [UInt8], width w: Int, height h: Int) -> (bin: [UInt8], hi: Bool) {
        let n = w * h
        guard n > 0 else { return ([], false) }
        var hist = [UInt32](repeating: 0, count: 256)
        for i in 0..<n { hist[Int(g[i])] &+= 1 }
        var sum: Double = 0
        for i in 0..<256 { sum += Double(i) * Double(hist[i]) }
        var sB: Double = 0
        var wB: Double = 0
        var mx: Double = -1
        var t = 127
        let nD = Double(n)
        for i in 0..<256 {
            wB += Double(hist[i])
            if wB == 0 { continue }
            let wF = nD - wB
            if wF == 0 { break }
            sB += Double(i) * Double(hist[i])
            let a = sB / wB
            let b = (sum - sB) / wF
            let v = wB * wF * (a - b) * (a - b)
            if v > mx { mx = v; t = i }
        }
        let bx = max(2, Int((Double(w) * 0.06).rounded()))
        let by = max(2, Int((Double(h) * 0.06).rounded()))
        var bh = 0
        var bn = 0
        for y in 0..<h {
            let o = y * w
            if y < by || y >= h - by {
                for x in 0..<w {
                    bn += 1
                    if Int(g[o + x]) > t { bh += 1 }
                }
            } else {
                for x in 0..<min(bx, w) {
                    bn += 1
                    if Int(g[o + x]) > t { bh += 1 }
                }
                for x in max(0, w - bx)..<w {
                    bn += 1
                    if Int(g[o + x]) > t { bh += 1 }
                }
            }
        }
        let hi = (bh * 2 < bn)
        var bin = [UInt8](repeating: 255, count: n)
        if hi {
            for i in 0..<n { bin[i] = Int(g[i]) > t ? 0 : 255 }
        } else {
            for i in 0..<n { bin[i] = Int(g[i]) <= t ? 0 : 255 }
        }
        return (bin, hi)
    }

    /// Decodes a JPEG / JP2 encoded mask stream to 8-bit grayscale via ImageIO.
    private static func decodeEncodedMaskToGray(data: Data) -> (gray: [UInt8], width: Int, height: Int)? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let w = cgImg.width
        let h = cgImg.height
        guard w > 0, h > 0 else { return nil }
        var gray = [UInt8](repeating: 255, count: w * h)
        let cs = CGColorSpaceCreateDeviceGray()
        let ok: Bool = gray.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(
                data: buf.baseAddress,
                width: w, height: h,
                bitsPerComponent: 8,
                bytesPerRow: w,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            ctx.draw(cgImg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? (gray, w, h) : nil
    }

    /// Counts 1-bits in the 6% page border directly on packed MSB-first 1-bit raster data (zero pixel-buffer allocation).
    private static func detectPacked1BitBorderPolarity(data: Data, width w: Int, height h: Int) -> Bool {
        guard w > 0, h > 0 else { return false }
        let rowBytes = (w + 7) >> 3
        let maxRows = min(h, data.count / max(1, rowBytes))
        let bx = max(2, Int((Double(w) * 0.06).rounded()))
        let by = max(2, Int((Double(h) * 0.06).rounded()))
        let leftEnd = min(bx, w)
        let rightStart = max(0, w - bx)
        var bh = 0
        var bn = 0

        @inline(__always)
        func countSetBits(_ row: UnsafePointer<UInt8>, from x0: Int, to x1: Int) -> Int {
            guard x0 < x1 else { return 0 }
            let b0 = x0 >> 3
            let b1 = (x1 - 1) >> 3
            let firstMask = UInt8(0xFF >> (x0 & 7))
            let lastMask = UInt8(truncatingIfNeeded: 0xFF << (7 - ((x1 - 1) & 7)))
            if b0 == b1 {
                return Int((row[b0] & firstMask & lastMask).nonzeroBitCount)
            }
            var c = Int((row[b0] & firstMask).nonzeroBitCount)
            for b in (b0 + 1)..<b1 {
                c += Int(row[b].nonzeroBitCount)
            }
            c += Int((row[b1] & lastMask).nonzeroBitCount)
            return c
        }

        data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            for y in 0..<h {
                if y < by || y >= h - by {
                    bn += w
                    if y < maxRows {
                        bh += countSetBits(base + y * rowBytes, from: 0, to: w)
                    }
                } else {
                    bn += leftEnd + (w - rightStart)
                    if y < maxRows {
                        let srcRow = base + y * rowBytes
                        bh += countSetBits(srcRow, from: 0, to: leftEnd)
                        bh += countSetBits(srcRow, from: rightStart, to: w)
                    }
                }
            }
        }
        return bh * 2 < bn
    }

    /// Fast IA mask polarity check: avoids 21MP unpack + Otsu when the mask stream is 1-bit packed.
    static func detectIAMaskPolarityFast(from cgPage: CGPDFPage) -> (width: Int, height: Int, hi: Bool)? {
        guard let plan = planIAMask(for: cgPage) else { return nil }
        var fmt: CGPDFDataFormat = .raw
        guard let cfData = copyImageData(plan.stream, &fmt) else { return nil }
        let data = cfData as Data
        if fmt != .jpegEncoded && fmt != .JPEG2000 && plan.bpc == 1 {
            let hi = detectPacked1BitBorderPolarity(data: data, width: plan.width, height: plan.height)
            return (plan.width, plan.height, hi)
        }
        guard let decoded = extractIAMaskLayerWithPolarity(from: cgPage) else { return nil }
        return (decoded.width, decoded.height, decoded.hi)
    }

    static func extractIAMaskLayer(from cgPage: CGPDFPage) -> (gray: [UInt8], width: Int, height: Int)? {
        guard let res = extractIAMaskLayerWithPolarity(from: cgPage) else { return nil }
        return (res.gray, res.width, res.height)
    }

    /// 1:1 v35.html IA.mask: extracts the page's grayscale /Mask or /SMask sub-stream,
    /// decodes 1-bit/8-bit Flate, DCT, JP2, or CG-decoded JBIG2/CCITT, and binarizes with
    /// Otsu + 6% border polarity detection (white background 255, black ink 0).
    static func extractIAMaskLayerWithPolarity(from cgPage: CGPDFPage) -> (gray: [UInt8], width: Int, height: Int, hi: Bool)? {
        guard let plan = planIAMask(for: cgPage) else { return nil }
        var fmt: CGPDFDataFormat = .raw
        guard let cfData = copyImageData(plan.stream, &fmt) else { return nil }
        let data = cfData as Data

        var g: [UInt8]
        var w = plan.width
        var h = plan.height

        if fmt == .jpegEncoded || fmt == .JPEG2000 {
            guard let dec = decodeEncodedMaskToGray(data: data) else { return nil }
            g = dec.gray
            w = dec.width
            h = dec.height
        } else if plan.bpc == 1 {
            // Fast single-pass 1-bit polarity check + direct 0/255 unpack (no Otsu or duplicate 21MB buffer).
            let hi = detectPacked1BitBorderPolarity(data: data, width: w, height: h)
            let zeroVal: UInt8 = hi ? 255 : 0
            let oneVal: UInt8 = hi ? 0 : 255
            let rowBytes = (w + 7) >> 3
            let n = w * h
            g = [UInt8](repeating: zeroVal, count: n)
            data.withUnsafeBytes { raw in
                g.withUnsafeMutableBufferPointer { dstBuf in
                    guard let base = raw.bindMemory(to: UInt8.self).baseAddress,
                          let dst = dstBuf.baseAddress else { return }
                    let maxRows = min(h, data.count / max(1, rowBytes))
                    let fullBytes = w >> 3
                    let remBits = w & 7
                    for y in 0..<maxRows {
                        let srcRow = base + y * rowBytes
                        let dstRow = dst + y * w
                        for bx in 0..<fullBytes {
                            let byte = srcRow[bx]
                            let out = dstRow + (bx << 3)
                            if byte == 0x00 {
                                // buffer already zeroVal
                            } else if byte == 0xFF {
                                out[0] = oneVal; out[1] = oneVal; out[2] = oneVal; out[3] = oneVal
                                out[4] = oneVal; out[5] = oneVal; out[6] = oneVal; out[7] = oneVal
                            } else {
                                out[0] = (byte & 0x80) != 0 ? oneVal : zeroVal
                                out[1] = (byte & 0x40) != 0 ? oneVal : zeroVal
                                out[2] = (byte & 0x20) != 0 ? oneVal : zeroVal
                                out[3] = (byte & 0x10) != 0 ? oneVal : zeroVal
                                out[4] = (byte & 0x08) != 0 ? oneVal : zeroVal
                                out[5] = (byte & 0x04) != 0 ? oneVal : zeroVal
                                out[6] = (byte & 0x02) != 0 ? oneVal : zeroVal
                                out[7] = (byte & 0x01) != 0 ? oneVal : zeroVal
                            }
                        }
                        if remBits > 0 {
                            let byte = srcRow[fullBytes]
                            let out = dstRow + (fullBytes << 3)
                            for k in 0..<remBits {
                                out[k] = ((byte >> (7 - k)) & 1) != 0 ? oneVal : zeroVal
                            }
                        }
                    }
                }
            }
            return (g, w, h, hi)
        } else if plan.bpc == 8 {
            let n = w * h
            if data.count >= n {
                g = [UInt8](data.prefix(n))
            } else {
                g = [UInt8](repeating: 0, count: n)
                data.copyBytes(to: &g, count: data.count)
            }
        } else {
            return nil
        }

        let (bin, hi) = binarizeIAMaskGray(g, width: w, height: h)
        return (bin, w, h, hi)
    }

    /// The resource count alone says nothing about placement, clipping or text.
    /// Accept only a single, full-page image draw with no other painting operators.
    /// Leave unfamiliar content streams, masks and colour spaces intact in PDFKit.
    private struct PageImage {
        let stream: CGPDFStreamRef
        let width: Int
        let height: Int
        let gray: Bool
        let bits: Int
    }

    private static func fullPageImage(_ page: CGPDFPage) -> PageImage? {
        let box = page.getBoxRect(.mediaBox)
        guard page.rotationAngle == 0, box == page.getBoxRect(.cropBox),
              let dict = page.dictionary, let resources = resources(of: dict, inherit: true) else { return nil }
        var obj: CGPDFObjectRef?
        var xobjects: CGPDFDictionaryRef?
        var contents: CGPDFStreamRef?
        var format: CGPDFDataFormat = .raw
        guard CGPDFDictionaryGetDictionary(resources, "XObject", &xobjects), let xobjects,
              CGPDFDictionaryGetCount(xobjects) == 1,
              !CGPDFDictionaryGetObject(dict, "Annots", &obj),
              CGPDFDictionaryGetStream(dict, "Contents", &contents), let contents,
              let bytes = CGPDFStreamCopyData(contents, &format), format == .raw,
              CFDataGetLength(bytes) <= 512,
              let program = String(data: bytes as Data, encoding: .ascii) else { return nil }

        var tokens = program.split(whereSeparator: { $0.isWhitespace })[...]
        if tokens.first == "q", tokens.last == "Q" { tokens = tokens.dropFirst().dropLast() }
        guard tokens.count == 9, tokens.last == "Do" else { return nil }
        let args = Array(tokens)
        guard args[6] == "cm", args[7].hasPrefix("/"), !args[7].contains("#") else { return nil }
        let expected = [box.width, 0, 0, box.height, box.minX, box.minY]
        for (token, value) in zip(args, expected) {
            guard let n = Double(token), abs(n - Double(value)) < 0.001 else { return nil }
        }

        var image: CGPDFStreamRef?
        var subtype: UnsafePointer<CChar>?
        var color: UnsafePointer<CChar>?
        var w = 0, h = 0, bits = 0
        guard CGPDFDictionaryGetStream(xobjects, String(args[7].dropFirst()), &image), let image,
              let sd = CGPDFStreamGetDictionary(image),
              CGPDFDictionaryGetName(sd, "Subtype", &subtype), let subtype, String(cString: subtype) == "Image",
              CGPDFDictionaryGetName(sd, "ColorSpace", &color), let color,
              CGPDFDictionaryGetInteger(sd, "Width", &w), CGPDFDictionaryGetInteger(sd, "Height", &h),
              w >= 64, h >= 64, CGPDFDictionaryGetInteger(sd, "BitsPerComponent", &bits) else { return nil }
        for key in ["Mask", "SMask", "ImageMask", "Decode", "OC"] {
            if CGPDFDictionaryGetObject(sd, key, &obj) { return nil }
        }
        let space = String(cString: color)
        guard space == "DeviceGray" || (space == "DeviceRGB" && bits == 8) else { return nil }
        return PageImage(stream: image, width: w, height: h, gray: space == "DeviceGray", bits: bits)
    }

    static func isPureSingle1BitPage(cgPage: CGPDFPage) -> Bool {
        fullPageImage(cgPage)?.bits == 1
    }

    static func extractStandalone1BitImage(from cgPage: CGPDFPage) -> (gray: [UInt8], width: Int, height: Int)? {
        guard let image = fullPageImage(cgPage), image.bits == 1 else { return nil }
        return unpackMono(image)
    }

    /// Only bypass PDF drawing for a single unmasked 1-bit image whose
    /// placement and pixel grid exactly match the requested output.
    static func nativeMonoPixels(_ page: CGPDFPage, width: Int, height: Int,
                                 pageNumber: Int) throws -> [UInt8]? {
        guard let image = fullPageImage(page), image.bits == 1,
              image.width == width, image.height == height else { return nil }
        return try checkedMonoPixels(decoded: unpackMono(image)?.gray, pageNumber: pageNumber) {
            var pixels = [UInt8](repeating: 255, count: width * height)
            let ok = pixels.withUnsafeMutableBytes { buf in
                guard let ctx = CGContext(data: buf.baseAddress, width: width, height: height,
                    bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
                drawPDFPage(page, into: ctx, pixelWidth: width, pixelHeight: height, crisp1Bit: true)
                return true
            }
            return ok ? pixels : nil
        }
    }

    /// Quartz drawing can silently leave a white buffer. Verify suspect blank
    /// decodes via the separate page renderer, and fail closed on decode errors.
    static func checkedMonoPixels(decoded: [UInt8]?, pageNumber: Int,
                                  redraw: () -> [UInt8]?) throws -> [UInt8] {
        if let decoded, decoded.contains(where: { $0 != 255 }) { return decoded }
        if let rendered = redraw(), decoded != nil || rendered.contains(where: { $0 != 255 }) {
            return rendered
        }
        throw NSError(domain: "LeafClearPDF", code: 54, userInfo: [
            NSLocalizedDescriptionKey: "无法确认第 \(pageNumber) 页的黑白图像是否为空，已停止导出"
        ])
    }

    private static func unpackMono(_ image: PageImage) -> (gray: [UInt8], width: Int, height: Int)? {
        let width = image.width, height = image.height
        guard width <= Int(Int32.max) / height else { return nil }
        var fmt: CGPDFDataFormat = .raw
        guard let cfData = copyImageData(image.stream, &fmt), fmt == .raw else { return nil }
        let data = cfData as Data
        let rowBytes = (width + 7) / 8
        guard height <= data.count / rowBytes else { return nil }

        var gray = [UInt8](repeating: 255, count: width * height)
        let zeroFill: UInt8 = 0
        let ffFill: UInt8 = 255
        let fullBytes = width >> 3
        let remBits = width & 7
        data.withUnsafeBytes { raw in
            gray.withUnsafeMutableBufferPointer { dstBuf in
                guard let base = raw.bindMemory(to: UInt8.self).baseAddress,
                      let dst = dstBuf.baseAddress else { return }
                for y in 0..<height {
                    let srcRow = base + y * rowBytes
                    let dstRow = dst + y * width
                    for bx in 0..<fullBytes {
                        let byte = srcRow[bx]
                        let out = dstRow + (bx << 3)
                        if byte == 0x00 {
                            out[0] = zeroFill; out[1] = zeroFill; out[2] = zeroFill; out[3] = zeroFill
                            out[4] = zeroFill; out[5] = zeroFill; out[6] = zeroFill; out[7] = zeroFill
                        } else if byte == 0xFF {
                            out[0] = ffFill; out[1] = ffFill; out[2] = ffFill; out[3] = ffFill
                            out[4] = ffFill; out[5] = ffFill; out[6] = ffFill; out[7] = ffFill
                        } else {
                            for k in 0..<8 {
                                let bit = (byte >> (7 - k)) & 1
                                out[k] = bit != 0 ? 255 : 0
                            }
                        }
                    }
                    if remBits > 0 {
                        let byte = srcRow[fullBytes]
                        let out = dstRow + (fullBytes << 3)
                        for k in 0..<remBits {
                            let bit = (byte >> (7 - k)) & 1
                            out[k] = bit != 0 ? 255 : 0
                        }
                    }
                }
            }
        }
        return (gray, width, height)
    }

    static func structureNote(_ page: CGPDFPage, codec: String) -> String {
        guard let image = fullPageImage(page) else { return "保留完整 PDF 页面" }
        if image.bits == 1 { return codec == "jbig2_lossy" ? "原生 1-bit 流有损重封" : "原生 1-bit 流无损重封" }
        return "原生 JPEG 直通"
    }

    static func recodeImage(_ page: CGPDFPage, index: Int, options: CompressOptions) throws -> Data? {
        var objects: CGPDFDictionaryRef?
        var stream: CGPDFStreamRef?
        var w = 0, h = 0
        guard let dict = page.dictionary, let res = resources(of: dict, inherit: true),
              CGPDFDictionaryGetDictionary(res, "XObject", &objects), let objects,
              CGPDFDictionaryGetStream(objects, "I\(index)", &stream), let stream,
              let sd = CGPDFStreamGetDictionary(stream),
              CGPDFDictionaryGetInteger(sd, "Width", &w), CGPDFDictionaryGetInteger(sd, "Height", &h),
              w > 0, h > 0, w <= 150_000_000 / h,
              let image = unpackMono(PageImage(stream: stream, width: w, height: h, gray: true, bits: 1)) else { return nil }
        if options.codec == "ccitt_g4" { return encodeCCITTG4(binarized: image.gray, width: w, height: h) }
        let lossy = options.codec == "jbig2_lossy"
        var pixels = image.gray
        if lossy && options.denoise {
            pixels.withUnsafeMutableBufferPointer { dst in
                image.gray.withUnsafeBufferPointer { src in lc_denoise(src.baseAddress, dst.baseAddress, Int32(w), Int32(h)) }
            }
        }
        return try encodeJBIG2(binarized: pixels, width: w, height: h, lossy: lossy, structure: true)
    }

    static func quickCompressPDF(
        sourceURL: URL,
        outputURL: URL,
        options: CompressOptions,
        bookmarks: [BookmarkItem],
        preserveCreationDate: Date? = nil,
        cancelToken: TaskCancelToken? = nil,
        allowPartialOnCancel: Bool = false,
        progress: ((Int, Int, String) -> Void)? = nil
    ) throws -> ExportSummary {
        if options.passThroughLossless {
            let t0 = DispatchTime.now().uptimeNanoseconds
            let attrs = try FileManager.default.attributesOfItem(atPath: sourceURL.path)
            let inputBytes = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            let (actualOutputURL, pageCount, cancelled) = try PDFObjectEditor.edit(
                source: sourceURL, destination: outputURL, bookmarks: options.keepBookmarks ? bookmarks : [],
                creation: preserveCreationDate, options: options, token: cancelToken,
                partial: allowPartialOnCancel, progress: progress)
            let outAttrs = try? FileManager.default.attributesOfItem(atPath: actualOutputURL.path)
            let outputBytes = (outAttrs?[.size] as? NSNumber)?.int64Value ?? 0
            let savedPct = inputBytes > 0 ? (1.0 - Double(outputBytes) / Double(inputBytes)) * 100.0 : 0.0
            let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
            return ExportSummary(
                outputPath: actualOutputURL.path,
                pageCount: pageCount,
                inputBytes: inputBytes,
                outputBytes: outputBytes,
                savedPercent: savedPct,
                elapsedMs: elapsedMs,
                wasPartial: cancelled
            )
        }

        var scanOpts = ScanExportOptions()
        scanOpts.mode = "mono"
        scanOpts.thrMode = "otsu"
        scanOpts.denoise = options.denoise ? 1 : 0
        scanOpts.dpi = options.dpi
        scanOpts.monoCodec = options.codec
        scanOpts.uniformWidth = options.uniformWidth
        scanOpts.writeBookmarks = options.keepBookmarks
        return try exportProcessedPDF(
            sourceURL: sourceURL,
            outputURL: outputURL,
            options: scanOpts,
            bookmarks: bookmarks,
            preserveCreationDate: preserveCreationDate,
            cancelToken: cancelToken,
            allowPartialOnCancel: allowPartialOnCancel,
            progress: progress
        )
    }
}
