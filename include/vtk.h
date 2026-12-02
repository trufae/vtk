#ifndef VTK_H
#define VTK_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct vtk_c__CApp vtk_app;
typedef struct vtk__Ctl vtk_control;
typedef void (*vtk_change_callback)(vtk_control *control, void *userdata);

/* Use VTK from the program's main thread. */
vtk_app *vtk_app_new(void);
/* Releases the app and its controls. Accepts NULL. Fails during run or a callback. */
bool vtk_app_free(vtk_app *app);
/* Runs the terminal loop once. Returns false if the loop could not be started. */
bool vtk_app_run(vtk_app *app);
void vtk_app_quit(vtk_app *app);
void vtk_app_notify(vtk_app *app, const char *text, int32_t timeout_ms);

/* Text inputs are copied. NULL text is treated as an empty string. */
/* Controls belong to their window. Handles expire when it closes or run ends. */
vtk_control *vtk_app_window(vtk_app *app, const char *title, int32_t width, int32_t height);
bool vtk_window_close(vtk_app *app, vtk_control *window);
vtk_control *vtk_box(vtk_control *parent, bool vertical);
vtk_control *vtk_label(vtk_control *parent, const char *text);
vtk_control *vtk_button(vtk_control *parent, const char *text);
vtk_control *vtk_entry(vtk_control *parent, const char *text, int32_t byte_limit);
vtk_control *vtk_checkbox(vtk_control *parent, const char *text, bool checked);

void vtk_control_set_text(vtk_control *control, const char *text);
/* Returns the UTF-8 byte length excluding NUL. Writes at most capacity - 1
 * bytes and a NUL when buffer is non-NULL and capacity is positive. */
size_t vtk_control_copy_text(const vtk_control *control, char *buffer, size_t capacity);
bool vtk_control_checked(const vtk_control *control);
/* Changing a checkbox value invokes its change callback synchronously. */
void vtk_control_set_checked(vtk_control *control, bool checked);
/* NULL clears the callback. Keep userdata valid while the callback is set. */
void vtk_control_on_change(vtk_control *control, vtk_change_callback callback, void *userdata);

#ifdef __cplusplus
}
#endif

#endif
