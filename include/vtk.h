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
typedef struct vtk__Screen vtk_screen;
typedef void (*vtk_change_callback)(vtk_control *control, void *userdata);

typedef struct vtk_app_info {
    const char *name, *version, *icon, *description, *category;
    const char *author, *copyright, *licenses;
} vtk_app_info;

typedef struct vtk_rect {
    int32_t x, y, width, height;
} vtk_rect;

enum vtk_theme_preset {
    VTK_THEME_BORLAND,
    VTK_THEME_LIGHT_BORLAND,
    VTK_THEME_DARK,
    VTK_THEME_LIGHT,
    VTK_THEME_TEAL,
    VTK_THEME_MODERN,
    VTK_THEME_SERIAL,
    VTK_THEME_WINEIGHT,
    VTK_THEME_ANSI
};

enum vtk_event_kind {
    VTK_EVENT_KEY,
    VTK_EVENT_MOUSE,
    VTK_EVENT_PASTE,
    VTK_EVENT_RESIZE,
    VTK_EVENT_FOCUS_IN,
    VTK_EVENT_FOCUS_OUT,
    VTK_EVENT_POINTER_SHAPE
};

enum vtk_key {
    VTK_KEY_TAB = 9,
    VTK_KEY_ENTER = 10,
    VTK_KEY_ESCAPE = 27,
    VTK_KEY_SPACE = 32,
    VTK_KEY_BACKSPACE = 127,
    VTK_KEY_UP = 0x110000,
    VTK_KEY_DOWN,
    VTK_KEY_LEFT,
    VTK_KEY_RIGHT,
    VTK_KEY_HOME,
    VTK_KEY_END,
    VTK_KEY_PAGE_UP,
    VTK_KEY_PAGE_DOWN,
    VTK_KEY_INSERT,
    VTK_KEY_DELETE,
    VTK_KEY_F1,
    VTK_KEY_F2,
    VTK_KEY_F3,
    VTK_KEY_F4,
    VTK_KEY_F5,
    VTK_KEY_F6,
    VTK_KEY_F7,
    VTK_KEY_F8,
    VTK_KEY_F9,
    VTK_KEY_F10,
    VTK_KEY_F11,
    VTK_KEY_F12
};

enum vtk_mouse_button {
    VTK_MOUSE_NONE,
    VTK_MOUSE_LEFT,
    VTK_MOUSE_MIDDLE,
    VTK_MOUSE_RIGHT,
    VTK_MOUSE_WHEEL_UP,
    VTK_MOUSE_WHEEL_DOWN,
    VTK_MOUSE_WHEEL_LEFT,
    VTK_MOUSE_WHEEL_RIGHT
};

enum vtk_text_attribute {
    VTK_BOLD = 1,
    VTK_UNDERLINE = 2,
    VTK_ITALIC = 4,
    VTK_REVERSE = 8,
    VTK_STRIKETHROUGH = 16
};

enum vtk_image_pixel_format {
    VTK_IMAGE_RGB8,
    VTK_IMAGE_RGBA8
};

enum vtk_image_mode {
    VTK_IMAGE_BLOCKS,
    VTK_IMAGE_BLOCKS_GRAY,
    VTK_IMAGE_BRAILLE,
    VTK_IMAGE_BRAILLE_FOREGROUND,
    VTK_IMAGE_BRAILLE_MONO,
    VTK_IMAGE_ASCII,
    VTK_IMAGE_ASCII_COLOR,
    VTK_IMAGE_ASCII_BACKGROUND
};

enum vtk_image_color_depth {
    VTK_IMAGE_TRUECOLOR,
    VTK_IMAGE_ANSI256
};

enum vtk_image_fit {
    VTK_IMAGE_CONTAIN,
    VTK_IMAGE_STRETCH
};

typedef struct vtk_image_draw_options {
    int32_t mode, color_depth, fit;
    int32_t fg, bg;
} vtk_image_draw_options;

typedef struct vtk_event {
    int32_t kind, key;
    const char *text;
    bool ctrl, alt, shift;
    int32_t x, y, button;
    bool pressed, motion;
    int32_t width, height;
} vtk_event;

enum vtk_key_action {
    VTK_KEY_PRESS,
    VTK_KEY_REPEAT,
    VTK_KEY_RELEASE
};

typedef struct vtk_keyboard_event {
    vtk_event event;
    int32_t action, key_id;
} vtk_keyboard_event;

/* The screen and event (including its text) are borrowed for the callback. */
typedef void (*vtk_paint_callback)(vtk_control *control, vtk_screen *screen, void *userdata);
typedef bool (*vtk_input_callback)(vtk_control *control, const vtk_event *event, void *userdata);
typedef bool (*vtk_keyboard_callback)(vtk_control *control, const vtk_keyboard_event *event,
    void *userdata);
typedef bool (*vtk_close_callback)(vtk_control *window, void *userdata);
typedef void (*vtk_destroy_callback)(void *userdata);
typedef void (*vtk_timer_callback)(void *userdata);

typedef void (*vtk_bar_widget_click_callback)(vtk_app *app, const vtk_event *event, void *userdata);
typedef void (*vtk_bar_widget_configure_callback)(vtk_app *app, vtk_control *settings, void *userdata);

typedef struct vtk_bar_widget_options {
    const char *label;
    const char *text;
    bool default_disabled;
    vtk_bar_widget_click_callback on_click;
    vtk_bar_widget_configure_callback on_configure;
    void *userdata;
} vtk_bar_widget_options;

/* Export vtk_plugin_open_v1 with this signature for VTK Desktop.
 * The desktop owns app and drives the event loop. The app handle remains
 * valid until desktop shutdown. argv and directory are valid for this call.
 * Report application startup errors with vtk_app_notify. */
typedef void (*vtk_plugin_open_v1_fn)(vtk_app *app, int32_t argc,
    const char *const *argv, const char *directory);

/* Use VTK from the program's main thread. */
vtk_app *vtk_app_new(void);
/* Releases the app and its controls. Accepts NULL. Fails during run or a callback. */
bool vtk_app_free(vtk_app *app);
/* Runs the terminal loop once. Returns false if the loop could not be started. */
bool vtk_app_run(vtk_app *app);
void vtk_app_quit(vtk_app *app);
void vtk_app_notify(vtk_app *app, const char *text, int32_t timeout_ms);
/* Prints metadata and returns true for --app-info. Pass args after argv[0]. */
bool vtk_app_info_query(const vtk_app_info *info, int32_t argc, const char *const *argv);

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

/* Call init explicitly to select headless rendering or to use step. */
bool vtk_app_init(vtk_app *app, bool headless);
/* Select standalone or desktop layout before initializing an owned app. */
void vtk_app_set_desktop(vtk_app *app, bool enabled);
/* Returns false when stopped, before init, or during a callback. */
bool vtk_app_step(vtk_app *app, int32_t timeout_ms);
void vtk_app_dispatch(vtk_app *app, const vtk_event *event);
int32_t vtk_app_wheel_delta(const vtk_app *app, const vtk_event *event);
/* Copies the current screen using the same buffer convention as copy_text. */
size_t vtk_app_copy_snapshot(const vtk_app *app, char *buffer, size_t capacity);
bool vtk_app_set_theme(vtk_app *app, int32_t preset);
void vtk_app_set_mouse_motion(vtk_app *app, bool enabled);
void vtk_app_set_focus(vtk_app *app, const vtk_control *control);
/* Schedules a callback on the app thread. Returns 0 for invalid input.
 * Cancel the timer before releasing its userdata. */
int32_t vtk_app_every(vtk_app *app, int32_t interval_ms, vtk_timer_callback callback, void *userdata);
void vtk_app_cancel_timer(vtk_app *app, int32_t id);
/* Copies id, label and text. Keep userdata valid until unregistration or app
 * shutdown. The click event and Settings owner are borrowed for the callback. */
bool vtk_app_register_bar_widget(vtk_app *app, const char *id, const vtk_bar_widget_options *options);
bool vtk_app_unregister_bar_widget(vtk_app *app, const char *id);
/* An empty string or NULL temporarily hides the widget's display. */
bool vtk_app_set_bar_widget_text(vtk_app *app, const char *id, const char *text);
/* Returns false for an unknown ID. Pass NULL to check registration alone. */
bool vtk_app_bar_widget_enabled(const vtk_app *app, const char *id, bool *enabled);
bool vtk_app_set_bar_widget_enabled(vtk_app *app, const char *id, bool enabled);
/* Replaces the click callback and its userdata. NULL clears the callback. */
bool vtk_app_set_bar_widget_click(vtk_app *app, const char *id,
    vtk_bar_widget_click_callback callback, void *userdata);
void vtk_window_maximize(vtk_app *app, vtk_control *window);
bool vtk_window_set_fullscreen(vtk_app *app, vtk_control *window, bool enabled);
/* Return true to close the window. NULL clears the callback. */
void vtk_window_on_close(vtk_control *window, vtk_close_callback callback, void *userdata);
/* Called once after the window's children are disposed, including on app
 * shutdown. The window is no longer usable. NULL clears the callback. */
void vtk_window_on_destroy(vtk_control *window, vtk_destroy_callback callback, void *userdata);

vtk_control *vtk_canvas(vtk_control *parent, int32_t width, int32_t height,
    vtk_paint_callback callback, void *userdata);
vtk_control *vtk_add_menu(vtk_control *parent, const char *title);
/* Replaces the control's attached menu. Populate it with vtk_menu_item. */
vtk_control *vtk_control_add_context_menu(vtk_control *control);
/* Return true to open the attached menu on right-click or Ctrl+click. NULL clears the callback. */
void vtk_control_on_context_menu(vtk_control *control, vtk_input_callback callback, void *userdata);
/* shortcut is a display hint. Bind keys with vtk_control_on_key. */
vtk_control *vtk_menu_item(vtk_control *menu, const char *title, const char *shortcut,
    vtk_change_callback callback, void *userdata);
void vtk_menu_separator(vtk_control *menu);
vtk_rect vtk_control_content_rect(const vtk_control *control);
void vtk_control_invalidate_paint(const vtk_control *control);
void vtk_control_set_expand(vtk_control *control, bool expand);
void vtk_control_set_focusable(vtk_control *control, bool focusable);
void vtk_control_set_mouse_capture(vtk_control *control, bool enabled);
bool vtk_control_has_mouse_capture(const vtk_control *control);
/* Return true to consume an event. NULL clears the callback. */
void vtk_control_on_key(vtk_control *control, vtk_input_callback callback, void *userdata);
/* Receives key actions and focus events before default key handling. NULL clears it. */
void vtk_control_on_keyboard(vtk_control *control, vtk_keyboard_callback callback, void *userdata);
bool vtk_app_key_releases_available(const vtk_app *app);
void vtk_control_on_mouse(vtk_control *control, vtk_input_callback callback, void *userdata);

int32_t vtk_color_rgb(int32_t red, int32_t green, int32_t blue);
bool vtk_screen_ascii(const vtk_screen *screen);
vtk_rect vtk_screen_set_clip(vtk_screen *screen, vtk_rect rect);
void vtk_screen_restore_clip(vtk_screen *screen, vtk_rect previous);
void vtk_screen_put(vtk_screen *screen, int32_t x, int32_t y, uint32_t glyph,
    int32_t fg, int32_t bg, int32_t attr);
void vtk_screen_text(vtk_screen *screen, int32_t x, int32_t y, const char *text,
    int32_t fg, int32_t bg, int32_t attr);
void vtk_screen_fill(vtk_screen *screen, vtk_rect rect, uint32_t glyph, int32_t fg, int32_t bg);
/* Packed RGB8 or straight-alpha RGBA8 pixels are borrowed only during this call.
 * Rect uses cell coordinates, width and height use pixels. NULL options select
 * truecolor half blocks, centered aspect fit, white foreground and black background.
 * Returns false for invalid source dimensions, byte count or options. */
bool vtk_screen_draw_image(vtk_screen *screen, vtk_rect rect, const uint8_t *pixels,
    size_t length, int32_t width, int32_t height, int32_t format,
    const vtk_image_draw_options *options);

/* Dialogs use the supplied window as owner. Pass NULL for an app modal dialog.
 * Choice and color dialogs return -1 on cancellation.
 * Text and file dialogs return -1 on cancellation, otherwise the full UTF-8 byte
 * length. If the result is at least capacity, the buffer could not hold it. */
void vtk_dialog_message(vtk_app *app, vtk_control *owner, const char *title, const char *message);
void vtk_dialog_about(vtk_app *app, vtk_control *owner, const vtk_app_info *info);
bool vtk_dialog_confirm(vtk_app *app, vtk_control *owner, const char *title, const char *message);
int64_t vtk_dialog_prompt(vtk_app *app, vtk_control *owner, const char *title, const char *message,
    const char *initial, char *buffer, size_t capacity);
int32_t vtk_dialog_choice(vtk_app *app, vtk_control *owner, const char *title,
    const char *const *items, int32_t count, int32_t columns);
int32_t vtk_dialog_list_choice(vtk_app *app, vtk_control *owner, const char *title,
    const char *const *items, int32_t count, int32_t selected);
int32_t vtk_dialog_color(vtk_app *app, vtk_control *owner, const char *title, int32_t rgb);
int64_t vtk_dialog_open_file(vtk_app *app, vtk_control *owner, const char *directory,
    char *buffer, size_t capacity);
int64_t vtk_dialog_save_file(vtk_app *app, vtk_control *owner, const char *title, const char *initial,
    char *buffer, size_t capacity);

void vtk_app_set_clipboard_text(vtk_app *app, const char *text);
size_t vtk_app_copy_clipboard_text(const vtk_app *app, char *buffer, size_t capacity);
void vtk_app_set_copy_shortcut(vtk_app *app, bool enabled);

#ifdef __cplusplus
}
#endif

#endif
