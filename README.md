# <img src="App/readme_icon.png" width="36" align="absmiddle" alt="LeafClear PDF"> LeafClear PDF

English | [中文](README_ZH.md)

[Release notes](CHANGELOG.md) · [Detailed v1.0.3 fixes and verification (中文)](docs/BUGFIXES-v1.0.3.zh-CN.md)

**LeafClear PDF** is a native macOS desktop app for processing scanned books and archival PDFs. It requires no separate runtime installation and handles scan enhancement, JBIG2/CCITT compression, lossless bookmark editing, structure optimization, and raw image extraction.

## Features

### 1. Scan Enhancement
An all-in-one studio for scanned books with multi-document switching, real-time native-resolution preview, instant original comparison, and 40-step undo/redo.

- **Page Adjustment**: Auto levels / contrast / brightness correction, auto deskew, black-border removal, interactive page cropping, and 4-vertex draggable illustration protection regions (built-in heuristic detector by default, with optional `PP-DocLayoutV4` CoreML ANE model).
- **Parameters**: Mono / Gray / Color modes (Page 1 defaults to Color, body pages to Mono), Smart Preset, Otsu / Fixed / Adaptive thresholding, upscaling, multi-scale detail enhancement, sharpening, smoothing, and denoising.
- **IA Mask Mode**: Designed for Internet Archive MRC multi-layer scanned books. Automatically detected on open (or toggle anytime with `⌘I`), it extracts the embedded 1-bit text mask directly via lossless JBIG2 pass-through—skipping full-page re-rendering and secondary binarization for razor-sharp text and blazing-fast export on 500+ page books—while preserving invert, crop, and independent color-page scaling/smoothing.
- **Batch Apply & Export**: Apply Page Adjust, Parameters, or All Settings across page ranges or sidebar selections. Export with Lossless/Lossy JBIG2, CCITT G4, adjustable JPEG quality, uniform page width, bookmarks, and Vision ANE CJK/English OCR (embedded searchable text layer or `.txt` export).
- Adjust multiple pages or move the selection to the end. Scan settings round-trip with v35. Press Return to commit a crop or Escape to discard it.

### 2. Bookmark Editor
A dedicated PDF outline editor that writes bookmarks back losslessly without re-compressing pages.

- **Direct Manipulation**: Single and multi-select drag-and-drop reordering (automatically moves subtrees), `Shift`/`⌘` multi-select, `Tab`/`⇧Tab` indent/outdent, zero-shift in-place title & page editing, batch page offset, and cut/copy/paste.
- Paste replaces selected subtrees. Clear the selection to append instead.
- **Text Bookmark Editor**: Side-by-side plain-text editor with live tree preview, supporting `Tab` indentation, `.txt` drag-and-drop, append/replace import, and JSON export.

### 3. Structure Optimize
Optimize scanned PDFs in the background and check the output size and page logs before saving.

- Pass-through mode preserves the PDF object graph and recodes eligible monochrome images. Optional denoising applies to lossy JBIG2 only.
- Uniform width uses the most frequent page width and scales content, boxes and annotations. Check the result size before saving.
- The native scan writer adds `/OneColumn` and `/FitH` viewer hints. Stopped PDF and text exports keep existing files and number new partial results when necessary.

### 4. Image Extract
Losslessly extracts embedded images (JPG / JP2 / PNG / 1-bit monochrome) by recursively walking pages, Form XObjects, annotation appearances, and masks.

- Filter out tiny icons by minimum pixel dimension, browse results by format chips with viewport lazy loading, and save individual images, export to a folder, or package selected images into a ZIP archive.

## Exports and protected documents

- Saving leaves Finder in the background. Choose **File → Show Last Export in Finder** to reveal the output.
- Each document retains its own bookmark offset. A selection limits the adjustment to those bookmarks. The editor accepts offsets beyond the last page and bounds destinations when writing the PDF. Renaming or moving an outline retains its original position, zoom and external link.
- Password-protected documents support preview with an authorized password held for that session. Use an authorized unencrypted copy for export.
- Populated signature fields and certification signatures block PDF rewriting to protect the original signature. This check detects the presence of signatures. It does not authenticate signers.

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `⌘1` – `⌘4` | Switch Scan / Bookmarks / Optimize / Extract |
| `⌘⌥←` / `⌘⌥→`, `⌘⇧[` / `⌘⇧]` | Previous / Next open document |
| `⌘O` / `⌘E` | Open PDF / Export current workspace |
| `⌘Z` / `⌘⇧Z` | Undo / Redo |
| Hold `Space` | Compare original on Scan canvas |
| `←` `→` / `⌘+` `⌘-` `⌘0` | Step pages / Zoom canvas & reset |
| `Tab` / `⇧Tab` | Indent / Outdent bookmarks (with subtree) |
| `⌘X` / `⌘C` / `⌘V` / `Delete` | Cut / Copy / Paste / Delete bookmarks |

## Build from Source

Requires macOS and Xcode Command Line Tools (`swiftc` and `clang`). The Apple silicon release targets macOS 13.

A fresh checkout supports `--safety` and `--stress`. The default, GUI and corpus tests also need the local `测试用例/` directory. Web comparisons additionally require `Legacy/`, Node.js and Chrome. Neither directory is distributed in this repository.

```bash
bash build.sh            # Build and sign build/LeafClear PDF.app
bash App/pack_icon.sh    # (Optional) Regenerate AppIcon.icns
bash Tests/test.sh       # Run 39 native engine tests
bash Tests/test.sh --gui # Run all engine tests + 33 pure AppKit GUI tests
bash Tests/test.sh --safety # Run the protected-file, annotation and cancellation checks
bash Tests/test.sh --corpus # Process all sample PDFs with all four tools and re-render every output page
python3 Tests/verify_corpus.py "$CORPUS_DIR" # Independent PDF page and JBIG2 checks with pypdf
swift Tests/verify_images.swift "$CORPUS_DIR" # Decode extracted files and check dimensions using the --corpus output directory
bash Tests/test.sh --stress # Optimize a generated 2048-page PDF three times and log peak RSS
bash Tests/run_web_parity.sh  # Run all four original tools in Chrome and compare every output page
```

With pypdf and OpenSSL installed, run `python3 Tests/verify_fixtures.py <test-output-directory>` using the first line of the default or `--safety` test run. This checks the signed fixture and a modified copy, form values, links and annotation geometry. It leaves the system trust store unchanged. The stress test writes about 1 GB to its temporary directory.

The build links libjpeg-turbo 3.x statically when it supports the target architecture and deployment version. Set `LEAFCLEAR_JPEG_ROOT` to select its installation. The ImageIO fallback can produce different JPEG sizes and pixels.

GUI tests render hidden views offscreen, use a private pasteboard and check window visibility and focus. Snapshots and test outputs go into the temporary directory printed by the script.

## Layout Detection Model

Mixed-layout detection uses the built-in heuristic algorithm by default. An optional **PP-DocLayoutV4** CoreML FP16 model (`Models/PPDocLayoutV4-mlmodelc.zip`) is hosted in this repository for Apple Neural Engine acceleration. Open **Model Manager…** from the sidebar **Rescan** menu (or **LeafClear PDF → Model Manager… (`⌘,`)**) to download, import (`.mlmodelc` / `.mlpackage` / `.zip`), reveal, or remove it (stored under `~/Library/Application Support/LeafClear PDF/Models/`), and switch engines anytime from the same menu.

## License & Third-Party Notices

- This software is based in part on the work of the Independent JPEG Group.
- Licensed under the [GNU General Public License v3.0](LICENSE).
- Bookmark and structure editing use bundled [pdf-lib 1.17.1](Vendor/pdf-lib/LICENSE.md) (MIT) offline through system JavaScriptCore.
- Optional layout detection model is a CoreML FP16 conversion of PaddlePaddle's **PP-DocLayoutV4** (**Apache License 2.0**).

## Support

If you find this project helpful, feel free to support development on [Buy Me a Coffee](https://buymeacoffee.com/akira304moto).
