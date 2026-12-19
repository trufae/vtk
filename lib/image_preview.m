#include "image_preview.h"
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>

// Ask ImageIO to reduce during decoding. Never substitute an embedded thumbnail
// or apply EXIF orientation, so the preview matches a full-resolution load.
bool vtk_image_preview(const unsigned char *path, int length, int width, int height, unsigned char *rgba) {
	CFURLRef url = CFURLCreateFromFileSystemRepresentation(NULL, path, length, false);
	if (!url) return false;
	CGImageSourceRef source = CGImageSourceCreateWithURL(url, NULL);
	CFRelease(url);
	if (!source) return false;
	int limit = width > height ? width : height;
	CFNumberRef size = CFNumberCreate(NULL, kCFNumberIntType, &limit);
	const void *keys[] = { kCGImageSourceCreateThumbnailFromImageAlways, kCGImageSourceThumbnailMaxPixelSize };
	const void *values[] = { kCFBooleanTrue, size };
	CFDictionaryRef options = CFDictionaryCreate(NULL, keys, values, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
	CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, options);
	CFRelease(options);
	CFRelease(size);
	CFRelease(source);
	if (!image) return false;
	CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef ctx = CGBitmapContextCreate(rgba, width, height, 8, width * 4, space,
		kCGBitmapByteOrder32Big | kCGImageAlphaPremultipliedLast);
	CGColorSpaceRelease(space);
	if (ctx) {
		CGContextDrawImage(ctx, CGRectMake(0, 0, width, height), image);
		CGContextRelease(ctx);
	}
	CGImageRelease(image);
	return ctx != NULL;
}
