import Foundation
import PDFKit
import Darwin

extension LeafClearTestMain {
    private static func peakMiB() -> Int {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Int(usage.ru_maxrss / (1024 * 1024))
    }

    /// Decode every page with a bounded working set. In addition to opening the
    /// document, check for an unexpectedly blank page after scan conversion.
    private static func inspectPages(_ url: URL, expected: Int) -> [Int] {
        let workers = expected > 100 ? min(ProcessInfo.processInfo.activeProcessorCount, 4) : 1
        var ink = [Int](repeating: 0, count: expected)
        let lock = NSLock()
        var completed = 0
        DispatchQueue.concurrentPerform(iterations: workers) { id in
            var doc: CGPDFDocument?
            for (i, n) in stride(from: id + 1, through: expected, by: workers).enumerated() {
                autoreleasepool {
                    if i % 4 == 0 {
                        doc = CGPDFDocument(url as CFURL)
                        assertTrue(doc?.numberOfPages == expected, "Page count mismatch in \(url.lastPathComponent)")
                    }
                    let page = doc!.page(at: n)!
                    let box = page.getBoxRect(.cropBox)
                    assertTrue(!box.isEmpty && !box.isInfinite, "Invalid crop on page \(n)")
                    let bounds = CGRect(x: 0, y: 0, width: 128, height: 128)
                    var pixels = [UInt8](repeating: 255, count: 128 * 128)
                    pixels.withUnsafeMutableBytes { raw in
                        let ctx = CGContext(data: raw.baseAddress, width: 128, height: 128, bitsPerComponent: 8, bytesPerRow: 128,
                                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
                        ctx.interpolationQuality = .none
                        ctx.concatenate(page.getDrawingTransform(.cropBox, rect: bounds, rotate: 0, preserveAspectRatio: false))
                        ctx.drawPDFPage(page)
                    }
                    let dark = pixels.reduce(0) { $0 + ($1 < 190 ? 1 : 0) }
                    lock.lock()
                    ink[n - 1] = dark
                    completed += 1
                    if completed % 100 == 0 { print("Decoded \(completed)/\(expected) pages") }
                    lock.unlock()
                }
            }
        }
        return ink
    }

    // A grey sheet can register as ink on the source thumbnail, while a
    // one-bit scan contains just a few dots missed by nearest-neighbour sampling.
    // Require exact full-resolution equality with the source mask in that case.
    private static func verifyMaskPixels(source: URL, output: URL, number: Int) -> Bool {
        guard let src = CGPDFDocument(source as CFURL), let dest = CGPDFDocument(output as CFURL),
              let original = src.page(at: number), let scanned = dest.page(at: number),
              let mask = ScanPipeline.extractIAMaskLayer(from: original) else { return false }
        let w = mask.width, h = mask.height
        guard maskMatches(scanned, number, w, h, mask.gray) else { return false }
        print("Full-resolution mask matched page \(number), \(w)x\(h), black pixels=\(mask.gray.filter { $0 == 0 }.count)")
        return true
    }

    // Compare unpacked bits and the page's drawing command directly. Drawing
    // the PDF into a bitmap introduces antialiasing even at native dimensions.
    private static func maskMatches(_ scanned: CGPDFPage, _ number: Int, _ w: Int, _ h: Int, _ gray: [UInt8]) -> Bool {
        var resources: CGPDFDictionaryRef?, objects: CGPDFDictionaryRef?, image: CGPDFStreamRef?
        var content: CGPDFStreamRef?
        var format = CGPDFDataFormat.raw, decode: CGPDFArrayRef?
        var width: CGPDFInteger = 0, height: CGPDFInteger = 0, bits: CGPDFInteger = 0
        var zero: CGPDFReal = 0, one: CGPDFReal = 1
        guard let page = scanned.dictionary,
              CGPDFDictionaryGetStream(page, "Contents", &content), let content,
              let program = CGPDFStreamCopyData(content, &format),
              let code = String(data: program as Data, encoding: .ascii),
              code == String(format: "q %.3f 0 0 %.3f 0 0 cm /Im%d Do Q", scanned.getBoxRect(.mediaBox).width,
                             scanned.getBoxRect(.mediaBox).height, number),
              CGPDFDictionaryGetDictionary(page, "Resources", &resources), let resources,
              CGPDFDictionaryGetDictionary(resources, "XObject", &objects), let objects,
              CGPDFDictionaryGetCount(objects) == 1,
              CGPDFDictionaryGetStream(objects, "Im\(number)", &image), let image,
              let dict = CGPDFStreamGetDictionary(image),
              CGPDFDictionaryGetInteger(dict, "Width", &width), width == w,
              CGPDFDictionaryGetInteger(dict, "Height", &height), height == h,
              CGPDFDictionaryGetInteger(dict, "BitsPerComponent", &bits), bits == 1,
              let bytes = CGPDFStreamCopyData(image, &format), format == .raw,
              CFDataGetLength(bytes) == (w + 7)/8 * h, let data = CFDataGetBytePtr(bytes) else { return false }
        if CGPDFDictionaryGetArray(dict, "Decode", &decode) {
            guard let decode, CGPDFArrayGetNumber(decode, 0, &zero), CGPDFArrayGetNumber(decode, 1, &one),
                  (zero == 1 && one == 0) || (zero == 0 && one == 1) else { return false }
        }
        return withExtendedLifetime(bytes) {
            for y in 0..<h {
                let row = y * ((w + 7) / 8)
                for x in 0..<w {
                    let set = data[row + x / 8] & (0x80 >> (x % 8)) != 0
                    let pixel: UInt8 = (set == (one == 1)) ? 255 : 0
                    if pixel != gray[y * w + x] { return false }
                }
            }
            return true
        }
    }

    static func runCorpus() throws {
        let fm = FileManager.default
        let input = URL(fileURLWithPath: testDir)
        let sources = try fm.contentsOfDirectory(at: input, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension.lowercased() == "pdf" }.sorted { $0.path < $1.path }
        assertTrue(sources.count >= 13, "Missing corpus files")
        var pages = 0, extracted = 0
        let store = DocumentStore.shared
        for (index, url) in sources.enumerated() {
            try autoreleasepool {
                let dir = tmpOut.appendingPathComponent("sample-\(index)")
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let info = try store.open(url: url)
                defer { store.close(docId: info.docId) }
                let count = info.pageCount
                let bms = store.bookmarks(for: info.docId)
                let edited = dir.appendingPathComponent("bookmarks.pdf")
                let optimized = dir.appendingPathComponent("structure.pdf")
                let scanned = dir.appendingPathComponent("scan.pdf")
                try BookmarkEngine.saveBookmarks(sourceURL: url, destinationURL: edited, bookmarks: bms)
                _ = try ScanPipeline.quickCompressPDF(sourceURL: url, outputURL: optimized, options: CompressOptions(), bookmarks: bms)
                let result = try ImageExtractor.extract(from: url, to: dir.appendingPathComponent("images"), minSize: 0)
                assertTrue(result.failedCount == 0 && result.totalExtracted == result.items.count, "Image extraction failed")
                var opts = ScanExportOptions()
                opts.iaMaskMode = store.detectIAMaskDocument(docId: info.docId)
                if opts.iaMaskMode { opts.autoLevel = 0 }
                var cover = opts
                cover.mode = "orig"
                cover.autoLevel = 1
                let exported = try ScanPipeline.exportProcessedPDF(sourceURL: url, outputURL: scanned, options: opts,
                                                                  perPageOptions: [1: cover], bookmarks: bms)
                assertTrue(exported.pageCount == count && !exported.wasPartial, "Incomplete scan")
                print("Sample \(index+1) exports complete  peakMiB=\(peakMiB())")
                let sourceInk = inspectPages(url, expected: count)
                for output in [edited, optimized, scanned] {
                    let reread = DocumentStore.extractBookmarks(from: PDFDocument(url: output))
                    assertTrue(BookmarkEngine.formatText(reread) == BookmarkEngine.formatText(bms), "Outline mismatch \(index+1) \(output)")
                    let ink = inspectPages(output, expected: count)
                    for p in sourceInk.indices where sourceInk[p] > 100 {
                        if ink[p] == 0 {
                            let exact = output == scanned && opts.iaMaskMode && p > 0 &&
                                verifyMaskPixels(source: url, output: output, number: p+1)
                            assertTrue(exact, "Unexpected blank page in sample \(index+1) \(output) page \(p+1)")
                        }
                    }
                }
                pages += count
                extracted += result.totalExtracted
                print("Sample \(index+1)  pages=\(count)  images=\(result.totalExtracted)  outlines=\(bms.count)  peakMiB=\(peakMiB())")
            }
        }
        print("CORPUS PASSED  files=\(sources.count)  pages=\(pages)  images=\(extracted)  peakMiB=\(peakMiB())")
    }

    static func runStress() throws {
        let count = 2048
        let src = tmpOut.appendingPathComponent("stress-input.pdf")
        try autoreleasepool {
            var gray = [UInt8](repeating: 255, count: 768 * 1024)
            for y in 0..<1024 {
                for x in 0..<768 where y % 34 < 16 && x % 16 < 11 {
                    gray[y * 768 + x] = UInt8((x ^ y) % 85)
                }
            }
            let jpeg = ScanPipeline.encodeGrayToJPEG(gray: gray, width: 768, height: 1024, quality: 0.55)!
            let page = PDFOutputPage(pageWidthPt: 384, pageHeightPt: 512, image: .jpegGray(data: jpeg, width: 768, height: 1024))
            try NativePDFWriter.write(pages: Array(repeating: page, count: count), bookmarks: [], to: src)
        }
        let size = try src.resourceValues(forKeys: [.fileSizeKey]).fileSize!
        print("Stress input  pages=\(count)  bytes=\(size)")
        for pass in 1...3 {
            try autoreleasepool {
                let out = tmpOut.appendingPathComponent("stress-\(pass).pdf")
                let result = try ScanPipeline.quickCompressPDF(sourceURL: src, outputURL: out, options: CompressOptions(), bookmarks: [])
                assertTrue(result.pageCount == count && !result.wasPartial, "Stress export incomplete")
                let doc = CGPDFDocument(out as CFURL)!
                assertTrue(doc.numberOfPages == count, "Stress re-open failed")
                for n in 1...count { assertTrue(doc.page(at: n) != nil, "Missing stress page") }
                for n in [1, count/2, count] {
                    let (pixels,_,_) = renderPageGray(out, page: n, dpi: 36)!
                    assertTrue(pixels.contains(where: { $0 < 128 }), "Blank stress page")
                }
                print("Stress pass=\(pass)  ms=\(Int(result.elapsedMs))  peakMiB=\(peakMiB())")
            }
        }
    }
}
