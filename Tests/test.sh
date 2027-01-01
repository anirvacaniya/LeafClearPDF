#!/usr/bin/env bash
set -euo pipefail
# Set LEAFCLEAR_REQUIRE_HARDWARE=1 to reject Metal or Core ML fallback.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="$(mktemp -d /tmp/LeafClearPDF-tests.XXXXXX)"
export LEAFCLEAR_TEST_ROOT="$OUT_DIR"
echo "Test output: $OUT_DIR"
mkdir -p "$OUT_DIR"

echo "==> Compiling C native cores (k_mt.c + image_dsp.c + scan_image.c, -O3)..."
source "$ROOT/Engine/NativeCore/compile_scan.sh"
clang -O3 -Wall -Wextra -c "$ROOT/Engine/NativeCore/k_mt.c" -o "$OUT_DIR/k_mt.o"
clang -O3 -Wall -Wextra -c "$ROOT/Engine/NativeCore/image_dsp.c" -o "$OUT_DIR/image_dsp.o"
compile_scan "$OUT_DIR/scan_image.o"

echo "==> Compiling native engine test runner..."
swiftc -target "$LEAFCLEAR_TARGET" -O \
  -import-objc-header "$ROOT/Engine/NativeCore/LeafClearBridge.h" \
  "$ROOT/Engine/HardwareAccel.swift" \
  "$ROOT/Engine/ModelManager.swift" \
  "$ROOT/Engine/VisionIntelligence.swift" \
  "$ROOT/Engine/RegionDetector.swift" \
  "$ROOT/Engine/DocumentStore.swift" \
  "$ROOT/Engine/PDFRawJBIG2Reader.swift" \
  "$ROOT/Engine/PDFObjectEditor.swift" \
  "$ROOT/Engine/PDFWriter.swift" \
  "$ROOT/Engine/BookmarkEngine.swift" \
  "$ROOT/Engine/ImageExtractor.swift" \
  "$ROOT/Engine/ScanPipeline.swift" \
  "$ROOT/Engine/ScanPipeline+Compress.swift" \
  "$ROOT/Engine/ScanPipeline+Codecs.swift" \
  "$ROOT/Tests/full_corpus.swift" \
  "$ROOT/Tests/run_tests.swift" \
  "$OUT_DIR/k_mt.o" \
  "$OUT_DIR/image_dsp.o" \
  "$OUT_DIR/scan_image.o" ${JPEG_ARCHIVE:+"$JPEG_ARCHIVE"} \
  -framework Foundation \
  -framework CoreGraphics \
  -framework ImageIO \
  -framework PDFKit \
  -framework UniformTypeIdentifiers \
  -framework Metal \
  -framework Accelerate \
  -framework CoreML \
  -framework Vision \
  -o "$OUT_DIR/leafclear-tests"

if [[ "${1:-}" == "--corpus" || "${1:-}" == "--stress" || "${1:-}" == "--safety" ]]; then
  "$OUT_DIR/leafclear-tests" "$1"
  exit
fi

echo "==> Running native engine test suite (43 tests)..."
"$OUT_DIR/leafclear-tests"

if [[ "${1:-}" == "--gui" ]]; then
  echo "==> Compiling AppKit GUI test runner..."
  swiftc -target "$LEAFCLEAR_TARGET" -O \
    -import-objc-header "$ROOT/Engine/NativeCore/LeafClearBridge.h" \
    "$ROOT/Engine/HardwareAccel.swift" \
    "$ROOT/Engine/ModelManager.swift" \
    "$ROOT/Engine/VisionIntelligence.swift" \
    "$ROOT/Engine/RegionDetector.swift" \
    "$ROOT/Engine/DocumentStore.swift" \
    "$ROOT/Engine/PDFRawJBIG2Reader.swift" \
    "$ROOT/Engine/PDFObjectEditor.swift" \
    "$ROOT/Engine/PDFWriter.swift" \
    "$ROOT/Engine/BookmarkEngine.swift" \
    "$ROOT/Engine/ImageExtractor.swift" \
    "$ROOT/Engine/ScanPipeline.swift" \
    "$ROOT/Engine/ScanPipeline+Compress.swift" \
    "$ROOT/Engine/ScanPipeline+Codecs.swift" \
    "$ROOT/App/L10n.swift" \
    "$ROOT/App/Theme.swift" \
    "$ROOT/App/AppViewModel.swift" \
    "$ROOT/App/AppViewModel+Bookmarks.swift" \
    "$ROOT/App/AppViewModel+Tools.swift" \
    "$ROOT/App/StageCanvasView.swift" \
    "$ROOT/App/StudioView.swift" \
    "$ROOT/App/StudioSidebarView.swift" \
    "$ROOT/App/StudioInspectorView.swift" \
    "$ROOT/App/BookmarkEditorView.swift" \
    "$ROOT/App/ToolsViews.swift" \
    "$ROOT/App/ModelManagerWindowController.swift" \
    "$ROOT/App/RootContentView.swift" \
    "$ROOT/Tests/gui_test.swift" \
    "$OUT_DIR/k_mt.o" \
    "$OUT_DIR/image_dsp.o" \
    "$OUT_DIR/scan_image.o" ${JPEG_ARCHIVE:+"$JPEG_ARCHIVE"} \
    -framework AppKit \
    -framework Foundation \
    -framework CoreGraphics \
    -framework ImageIO \
    -framework PDFKit \
    -framework UniformTypeIdentifiers \
    -framework Metal \
    -framework Accelerate \
    -framework CoreML \
    -framework Vision \
    -o "$OUT_DIR/leafclear-native-gui-tests"

  echo "==> Running 100% pure AppKit GUI & visual snapshot tests..."
  "$OUT_DIR/leafclear-native-gui-tests"
fi
