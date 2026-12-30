// swift Tests/verify_images.swift <corpus test root>
// Decode all exported files with ImageIO, outside the extractor process.
import Foundation
import ImageIO

let manager = FileManager.default
let root = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("outputs")
let directories = try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
    .filter { $0.lastPathComponent.hasPrefix("sample-") }
precondition(directories.count >= 13, "Incomplete corpus")
var checked = 0
for directory in directories {
    let files = try manager.contentsOfDirectory(at: directory.appendingPathComponent("images"),
                                                includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
    for file in files {
        autoreleasepool {
            let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
            guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
                  CGImageSourceGetCount(source) == 1,
                  let image = CGImageSourceCreateImageAtIndex(source, 0, options),
                  CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
                  file.deletingPathExtension().lastPathComponent.hasSuffix("_\(image.width)x\(image.height)") else {
                fatalError("Incomplete or incorrectly sized image at \(file)")
            }
        }
    }
    checked += files.count
    print("Decoded \(files.count) files in \(directory.lastPathComponent)")
}
precondition(checked >= 1887, "Missing images in corpus")
print("Verified \(checked) images.")
