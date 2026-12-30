import Foundation
import JavaScriptCore
import PDFKit

/// Edits the original object graph instead of drawing pages into a new document.
/// Each export owns its context. No PDF-supplied code is evaluated.
enum PDFObjectEditor {
    private static func error(_ message: String) -> NSError {
        NSError(domain: "LeafClearPDF", code: 32, userInfo: [NSLocalizedDescriptionKey: message])
    }

    private static func script(_ path: String) throws -> String {
        let url: URL
        if Bundle.main.bundleURL.pathExtension == "app" {
            guard let resource = Bundle.main.resourceURL else { throw error("找不到 PDF 编辑组件") }
            url = resource.appendingPathComponent((path as NSString).lastPathComponent)
        } else {
            url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(path)
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    private static func bytes(_ data: Data, in context: JSContext) -> JSValue? {
        guard let object = JSObjectMakeTypedArray(context.jsGlobalContextRef, kJSTypedArrayTypeUint8Array, data.count, nil),
              let dst = JSObjectGetTypedArrayBytesPtr(context.jsGlobalContextRef, object, nil) else { return nil }
        data.copyBytes(to: dst.assumingMemoryBound(to: UInt8.self), count: data.count)
        return JSValue(jsValueRef: object, in: context)
    }

    private static func data(_ value: JSValue) -> Data? {
        guard let context = value.context, value.isObject,
              let object = JSValueToObject(context.jsGlobalContextRef, value.jsValueRef, nil) else { return nil }
        let count = JSObjectGetTypedArrayByteLength(context.jsGlobalContextRef, object, nil)
        let offset = JSObjectGetTypedArrayByteOffset(context.jsGlobalContextRef, object, nil)
        guard count > 0, let ptr = JSObjectGetTypedArrayBytesPtr(context.jsGlobalContextRef, object, nil) else { return nil }
        return Data(bytes: ptr.advanced(by: offset), count: count)
    }

    static func edit(source: URL, destination: URL, bookmarks: [BookmarkItem], creation: Date?,
                     options: CompressOptions? = nil, token: TaskCancelToken? = nil, partial: Bool = false,
                     progress: ((Int, Int, String) -> Void)? = nil) throws -> (URL, Int, Bool) {
        guard let pdf = CGPDFDocument(source as CFURL),
              let context = JSContext() else { throw error("无法加载 PDF") }
        try DocumentStore.checkExport(pdf)
        guard pdf.numberOfPages > 0 else { throw DocumentStore.OpenError.empty }
        let count = pdf.numberOfPages
        var failure: String?
        context.exceptionHandler = { _, e in failure = e?.toString() ?? "PDF 编辑失败" }
        context.evaluateScript(try script("Vendor/pdf-lib/dist/pdf-lib.min.js"))
        context.evaluateScript(try script("Engine/PDFEdit.js"))
        var images: CGPDFDocument?
        var done = options == nil ? count : 0
        let open: @convention(block) (JSValue) -> Void = { value in
            if let bytes = data(value), let provider = CGDataProvider(data: bytes as CFData) {
                images = CGPDFDocument(provider)
            }
            if images == nil { failure = "无法读取单色图像流" }
        }
        let encode: @convention(block) (Int) -> JSValue? = { index in
            guard let page = images?.page(at: 1), let options, let js = JSContext.current() else { return nil }
            do {
                guard let result = try ScanPipeline.recodeImage(page, index: index, options: options) else { return nil }
                return bytes(result, in: js)
            } catch { failure = error.localizedDescription; return nil }
        }
        let stop: @convention(block) () -> Bool = { token?.isCancelled == true || failure != nil }
        let report: @convention(block) (Int) -> Void = { page in
            done = page
            if let p = pdf.page(at: page) {
                progress?(page, count, "第 \(page) 页：" + ScanPipeline.structureNote(p, codec: options?.codec ?? ""))
            }
        }
        for (key, block) in ["openImages":open as AnyObject, "encodeImage":encode as AnyObject,
                             "stopped":stop as AnyObject, "reportPage":report as AnyObject] {
            context.setObject(block, forKeyedSubscript: key as NSString)
        }
        let original = DocumentStore.extractBookmarks(from: PDFDocument(url: source))
        let origins = Dictionary(uniqueKeysWithValues: original.enumerated().map { ($0.element.id, $0.offset) })
        let unchanged = options?.keepBookmarks == true && original.elementsEqual(bookmarks) {
            $0.title == $1.title && $0.level == $1.level && $0.page == $1.page
        }
        let config: [String: Any] = [
            "items": bookmarks.map { item -> [String:Any] in
                var info: [String:Any] = ["title": item.title, "level": max(0, item.level), "page": min(count, max(1, item.page))]
                if let index = origins[item.sourceOutlineID ?? item.id] {
                    info["origin"] = index
                    info["originalPage"] = original[index].page
                }
                return info
            },
            "count": count, "uniform": options?.uniformWidth ?? false,
            "codec": options?.codec ?? "", "keepOriginal": unchanged
        ]
        let size = try autoreleasepool {
            let originalData = try Data(contentsOf: source, options: .mappedIfSafe)
            guard let input = bytes(originalData, in: context) else { throw error("无法读取源文件") }
            context.setObject(input, forKeyedSubscript: "input" as NSString)
            return originalData.count
        }
        context.setObject(config, forKeyedSubscript: "config" as NSString)
        context.evaluateScript("edit(input,config).catch(e=>globalThis.problem=String(e))")
        images = nil
        if size >= 16 * 1024 * 1024 {
            // Release the source and transient PDF objects before allocating the
            // verified output buffer. The context still owns globalThis.output.
            context.evaluateScript("delete globalThis.input")
            JSGarbageCollect(context.jsGlobalContextRef)
        }
        if let message = failure { throw error(message) }
        if let problem = context.objectForKeyedSubscript("problem"), !problem.isUndefined { throw error(problem.toString()) }
        let cancelled = token?.isCancelled == true
        if cancelled && (!partial || done == 0) {
            throw NSError(domain: "LeafClearPDF", code: 999, userInfo: [NSLocalizedDescriptionKey: "导出已取消"])
        }
        guard let output = context.objectForKeyedSubscript("output"), let result = data(output),
              let provider = CGDataProvider(data: result as CFData), let check = CGPDFDocument(provider),
              check.numberOfPages == done, done > 0 else { throw error("PDF 导出校验失败") }
        if !cancelled, let before = pdf.catalog, let after = check.catalog {
            for key in ["AcroForm", "Names", "PageLabels", "StructTreeRoot", "Metadata", "OutputIntents"] {
                var object: CGPDFObjectRef?
                if CGPDFDictionaryGetObject(before, key, &object), !CGPDFDictionaryGetObject(after, key, &object) {
                    throw error("PDF 导出缺少 /\(key)，已停止写入")
                }
            }
        }
        let url = try ScanPipeline.writeExport(to: destination, partial: cancelled) { target in
            try result.write(to: target, options: .atomic)
            if let creation { try? FileManager.default.setAttributes([.creationDate: creation], ofItemAtPath: target.path) }
        }
        return (url,done,cancelled)
    }
}
