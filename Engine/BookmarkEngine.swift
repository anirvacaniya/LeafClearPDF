import Foundation
import PDFKit

enum BookmarkEngine {
    /// Losslessly writes updated bookmarks back to a PDF file using object-level editing without re-encoding page content.
    static func saveBookmarks(
        sourceURL: URL,
        destinationURL: URL,
        bookmarks: [BookmarkItem],
        preserveCreationDate: Date? = nil
    ) throws {
        _ = try PDFObjectEditor.edit(source: sourceURL, destination: destinationURL,
                                     bookmarks: bookmarks, creation: preserveCreationDate)
    }

    struct ParseResult {
        let items: [BookmarkItem]
        let warnings: [String]
    }

    struct JSONPayload: Codable {
        struct Entry: Codable {
            let title: String
            let page: Int
            let level: Int
        }
        let source: String
        let exportedAt: String
        let bookmarks: [Entry]
    }

    /// Returns the inclusive range covering `index` and all of its nested descendants.
    static func subtreeRange(in items: [BookmarkItem], startingAt index: Int) -> ClosedRange<Int> {
        guard items.indices.contains(index) else { return index...index }
        let baseLevel = items[index].level
        var end = index
        while end + 1 < items.count && items[end + 1].level > baseLevel {
            end += 1
        }
        return index...end
    }

    /// Parses Tab-indented outline text into BookmarkItems with per-line diagnostics
    /// matching the original PDF书签编辑器 rules (first item level=0, level <= prevLevel+1).
    static func parseTextDetailed(_ text: String, maxPage: Int) -> ParseResult {
        var result: [BookmarkItem] = []
        var warnings: [String] = []
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var prevLevel = -1

        for (lineIdx, rawLine) in lines.enumerated() {
            if rawLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            let lineNo = lineIdx + 1

            var rawLevel = 0
            var idx = rawLine.startIndex
            while idx < rawLine.endIndex && rawLine[idx] == "\t" {
                rawLevel += 1
                idx = rawLine.index(after: idx)
            }

            let rest = String(rawLine[idx...])
            var title = rest.trimmingCharacters(in: CharacterSet(charactersIn: " \t\u{3000}"))
            var pageStr = ""

            if let tabRange = rest.range(of: "\t", options: .backwards) {
                title = String(rest[..<tabRange.lowerBound]).trimmingCharacters(in: CharacterSet(charactersIn: " \t\u{3000}"))
                pageStr = String(rest[tabRange.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: " \t\u{3000}"))
            } else {
                let trimmed = rest.trimmingCharacters(in: CharacterSet(charactersIn: " \u{3000}"))
                let parts = trimmed.split(whereSeparator: { $0 == " " || $0 == "\u{3000}" })
                if parts.count >= 2, let lastPart = parts.last, !lastPart.isEmpty,
                   lastPart.allSatisfy({ $0.isASCII && $0.isNumber }) {
                    let dropLen = lastPart.count
                    title = String(trimmed.dropLast(dropLen)).trimmingCharacters(in: CharacterSet(charactersIn: " \u{3000}"))
                    pageStr = String(lastPart)
                }
            }

            if title.isEmpty {
                warnings.append("第 \(lineNo) 行：标题为空，已忽略")
                continue
            }

            var page = Int(pageStr) ?? -1
            if pageStr.isEmpty || page < 1 {
                warnings.append("第 \(lineNo) 行：页码「\(pageStr.isEmpty ? "空" : pageStr)」无效，按 1 处理")
                page = 1
            } else if maxPage > 0 && page > maxPage {
                warnings.append("第 \(lineNo) 行：页码 \(page) 超出总页数 \(maxPage)，已夹取")
                page = maxPage
            }

            let level: Int
            if result.isEmpty {
                level = 0
            } else {
                level = max(0, min(rawLevel, prevLevel + 1))
            }
            prevLevel = level

            result.append(BookmarkItem(id: "bm_txt_\(UUID().uuidString)", title: title, page: page, level: level))
        }
        return ParseResult(items: result, warnings: warnings)
    }

    static func parseText(_ text: String, maxPage: Int) -> [BookmarkItem] {
        parseTextDetailed(text, maxPage: maxPage).items
    }

    static func encodeJSON(_ bookmarks: [BookmarkItem], source: String) throws -> Data {
        let iso = ISO8601DateFormatter().string(from: Date())
        let payload = JSONPayload(
            source: source,
            exportedAt: iso,
            bookmarks: bookmarks.map { JSONPayload.Entry(title: $0.title, page: $0.page, level: $0.level) }
        )
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(payload)
    }

    static func decodeJSON(_ data: Data, maxPage: Int) throws -> [BookmarkItem] {
        let dec = JSONDecoder()
        if let payload = try? dec.decode(JSONPayload.self, from: data) {
            return payload.bookmarks.enumerated().map { idx, e in
                BookmarkItem(
                    id: "bm_json_\(idx + 1)_\(UUID().uuidString.prefix(4))",
                    title: e.title.isEmpty ? "(未命名)" : e.title,
                    page: max(1, min(max(1, maxPage), e.page)),
                    level: max(0, min(6, e.level))
                )
            }
        }
        let arr = try dec.decode([BookmarkItem].self, from: data)
        return arr.enumerated().map { idx, e in
            BookmarkItem(
                id: "bm_json_\(idx + 1)_\(UUID().uuidString.prefix(4))",
                title: e.title.isEmpty ? "(未命名)" : e.title,
                page: max(1, min(max(1, maxPage), e.page)),
                level: max(0, min(6, e.level))
            )
        }
    }

    static func formatText(_ bookmarks: [BookmarkItem]) -> String {
        bookmarks.map { item in
            let indent = String(repeating: "\t", count: max(0, item.level))
            return "\(indent)\(item.title)\t\(item.page)"
        }.joined(separator: "\n")
    }
}
