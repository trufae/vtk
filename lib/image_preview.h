#include <stdbool.h>

__attribute__((visibility("hidden")))
bool vtk_image_preview(const unsigned char *path, int length, int width, int height, unsigned char *rgba);
