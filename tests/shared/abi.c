#include "../../include/vtk.h"

#define ARRAY_LEN(array) (sizeof(array) / sizeof((array)[0]))

/* Compare ABI fields by name, including same-sized fields that could swap. */
#define FIELD(record, field) offsetof(record, field)

const size_t *vtk_test_abi_layout(size_t *count)
{
    static const size_t layout[] = {
        sizeof(vtk_rect),
        FIELD(vtk_rect, x), FIELD(vtk_rect, y),
        FIELD(vtk_rect, width), FIELD(vtk_rect, height),

        sizeof(vtk_event),
        FIELD(vtk_event, kind), FIELD(vtk_event, key), FIELD(vtk_event, text),
        FIELD(vtk_event, ctrl), FIELD(vtk_event, alt), FIELD(vtk_event, shift),
        FIELD(vtk_event, x), FIELD(vtk_event, y), FIELD(vtk_event, button),
        FIELD(vtk_event, pressed), FIELD(vtk_event, motion),
        FIELD(vtk_event, width), FIELD(vtk_event, height),

        sizeof(vtk_keyboard_event),
        FIELD(vtk_keyboard_event, event), FIELD(vtk_keyboard_event, action),
        FIELD(vtk_keyboard_event, key_id),

        sizeof(vtk_app_info),
        FIELD(vtk_app_info, name), FIELD(vtk_app_info, version),
        FIELD(vtk_app_info, icon), FIELD(vtk_app_info, description),
        FIELD(vtk_app_info, category), FIELD(vtk_app_info, author),
        FIELD(vtk_app_info, copyright), FIELD(vtk_app_info, licenses),

        sizeof(vtk_image_draw_options),
        FIELD(vtk_image_draw_options, mode), FIELD(vtk_image_draw_options, color_depth),
        FIELD(vtk_image_draw_options, fit), FIELD(vtk_image_draw_options, fg),
        FIELD(vtk_image_draw_options, bg),
    };
    *count = ARRAY_LEN(layout);
    return layout;
}

const int32_t *vtk_test_abi_values(size_t *count)
{
    static const int32_t values[] = {
        VTK_THEME_BORLAND, VTK_THEME_LIGHT_BORLAND, VTK_THEME_DARK, VTK_THEME_LIGHT,
        VTK_THEME_TEAL, VTK_THEME_MODERN, VTK_THEME_SERIAL, VTK_THEME_WINEIGHT,
        VTK_EVENT_KEY, VTK_EVENT_MOUSE, VTK_EVENT_PASTE, VTK_EVENT_RESIZE,
        VTK_EVENT_FOCUS_IN, VTK_EVENT_FOCUS_OUT, VTK_EVENT_POINTER_SHAPE,
        VTK_KEY_TAB, VTK_KEY_ENTER, VTK_KEY_ESCAPE, VTK_KEY_SPACE, VTK_KEY_BACKSPACE,
        VTK_KEY_UP, VTK_KEY_DOWN, VTK_KEY_LEFT, VTK_KEY_RIGHT, VTK_KEY_HOME,
        VTK_KEY_END, VTK_KEY_PAGE_UP, VTK_KEY_PAGE_DOWN, VTK_KEY_INSERT, VTK_KEY_DELETE,
        VTK_KEY_F1, VTK_KEY_F2, VTK_KEY_F3, VTK_KEY_F4, VTK_KEY_F5, VTK_KEY_F6,
        VTK_KEY_F7, VTK_KEY_F8, VTK_KEY_F9, VTK_KEY_F10, VTK_KEY_F11, VTK_KEY_F12,
        VTK_MOUSE_NONE, VTK_MOUSE_LEFT, VTK_MOUSE_MIDDLE, VTK_MOUSE_RIGHT,
        VTK_MOUSE_WHEEL_UP, VTK_MOUSE_WHEEL_DOWN, VTK_MOUSE_WHEEL_LEFT, VTK_MOUSE_WHEEL_RIGHT,
        VTK_BOLD, VTK_UNDERLINE, VTK_ITALIC, VTK_REVERSE, VTK_STRIKETHROUGH,
        VTK_KEY_PRESS, VTK_KEY_REPEAT, VTK_KEY_RELEASE,
        VTK_IMAGE_RGB8, VTK_IMAGE_RGBA8,
        VTK_IMAGE_BLOCKS, VTK_IMAGE_BLOCKS_GRAY, VTK_IMAGE_BRAILLE,
        VTK_IMAGE_BRAILLE_FOREGROUND, VTK_IMAGE_BRAILLE_MONO, VTK_IMAGE_ASCII,
        VTK_IMAGE_ASCII_COLOR, VTK_IMAGE_ASCII_BACKGROUND,
        VTK_IMAGE_TRUECOLOR, VTK_IMAGE_ANSI256, VTK_IMAGE_CONTAIN, VTK_IMAGE_STRETCH,
    };
    *count = ARRAY_LEN(values);
    return values;
}
