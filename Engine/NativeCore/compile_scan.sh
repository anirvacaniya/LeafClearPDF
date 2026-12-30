# Sourced by the app and test builds. Only a static archive is linked.
MACOSX_DEPLOYMENT_TARGET="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$ROOT/App/Info.plist")"
export MACOSX_DEPLOYMENT_TARGET
LEAFCLEAR_TARGET="$(uname -m)-apple-macosx$MACOSX_DEPLOYMENT_TARGET"

# A Homebrew archive may target a newer OS than the application supports.
jpeg_supports_target() {
  otool -arch "$(uname -m)" -l "$1" | awk -v os="$MACOSX_DEPLOYMENT_TARGET" '
    BEGIN { split(os, wanted, /[.]/) }
    $1 == "minos" || $1 == "version" && legacy {
      split($2, binary, /[.]/)
      for (i = 1; i <= 3; i++) {
        if (binary[i]+0 > wanted[i]+0) newer = 1
        if (binary[i]+0 != wanted[i]+0) break
      }
      seen = 1
      legacy = 0
    }
    $2 == "LC_VERSION_MIN_MACOSX" { legacy = 1 }
    END { exit !seen || newer }
  '
}

compile_scan() {
  local output="$1"
  JPEG_ROOT="${LEAFCLEAR_JPEG_ROOT:-/opt/homebrew/opt/jpeg-turbo}"
  local archive="$JPEG_ROOT/lib/libturbojpeg.a"
  local source="$ROOT/Engine/NativeCore/scan_image.c"
  JPEG_ARCHIVE=""
  if [[ -f "$archive" && -f "$JPEG_ROOT/include/turbojpeg.h" &&
        -f "$JPEG_ROOT/LICENSE.md" && -f "$JPEG_ROOT/share/doc/libjpeg-turbo/README.ijg" ]] &&
     grep -q TJPARAM_OPTIMIZE "$JPEG_ROOT/include/turbojpeg.h" &&
     lipo -verify_arch "$(uname -m)" "$archive" 2>/dev/null &&
     jpeg_supports_target "$archive"; then
    clang -O3 -Wall -Wextra -DLC_TURBOJPEG -I"$JPEG_ROOT/include" -c "$source" -o "$output"
    JPEG_ARCHIVE="$archive"
  else
    echo "Using ImageIO for JPEG encoding (no compatible static libjpeg-turbo)."
    clang -O3 -Wall -Wextra -c "$source" -o "$output"
  fi
}
