#include "vtk.h"

#ifdef _WIN32
#define VTK_PLUGIN_EXPORT __declspec(dllexport)
#else
#define VTK_PLUGIN_EXPORT __attribute__((visibility("default")))
#endif

/* The shared desktop owns the V runtime and the app handle. */
void vtk_bundled_app_open(vtk_app *app, const char *program, int32_t argc,
    const char *const *argv, const char *directory);

VTK_PLUGIN_EXPORT void vtk_plugin_open_v1(vtk_app *app, int32_t argc,
    const char *const *argv, const char *directory) {
    vtk_bundled_app_open(app, VTK_PROGRAM, argc, argv, directory);
}
