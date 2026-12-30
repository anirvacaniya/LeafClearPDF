#ifndef LEAFCLEAR_SCAN_IMAGE_H
#define LEAFCLEAR_SCAN_IMAGE_H
#include <CoreGraphics/CoreGraphics.h>

// A non-NULL result is an upright, pixel-aligned crop in image coordinates.
// The caller applies the page rotation when drawing.
CGImageRef lc_copy_page_scan(CGPDFPageRef page) CF_RETURNS_RETAINED;
CFDataRef lc_copy_jpeg(const uint8_t *rgba, int width, int height, int quality) CF_RETURNS_RETAINED;
bool lc_draw_resampled_scan(CGImageRef image, CGContextRef ctx, int rotation);
#endif
