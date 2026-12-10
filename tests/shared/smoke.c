#include "vtk.h"

#include <assert.h>
#include <string.h>

struct callback_state {
	vtk_app *app;
	vtk_control *checkbox;
	int calls;
};

static void changed(vtk_control *control, void *userdata) {
	struct callback_state *state = userdata;
	assert(control == state->checkbox);
	assert(vtk_control_checked(control));
	assert(!vtk_app_free(state->app));
	state->calls++;
}

struct canvas_state {
	vtk_app *app;
	vtk_control *window;
	vtk_control *canvas;
	int paints;
	int keys;
	int commands;
	int closes;
	int destroys;
	int keyboard_presses;
	int contexts;
};

static void paint(vtk_control *canvas, vtk_screen *screen, void *userdata) {
	struct canvas_state *state = userdata;
	assert(canvas == state->canvas);
	assert(!vtk_app_free(state->app));
	vtk_rect area = vtk_control_content_rect(canvas);
	assert(area.width >= 8 && area.height >= 1);
	vtk_rect line = {area.x, area.y, 8, 1};
	vtk_rect previous = vtk_screen_set_clip(screen, line);
	vtk_screen_fill(screen, line, '.', 15, 0);
	vtk_screen_text(screen, area.x, area.y, "C canvas", vtk_color_rgb(50, 80, 120), 0, VTK_BOLD);
	vtk_screen_put(screen, area.x + 8, area.y, '!', 15, 0, 0);
	vtk_screen_restore_clip(screen, previous);
	const uint8_t rgb[] = {255, 0, 0, 0, 0, 255};
	vtk_rect image = {area.x + 9, area.y, 1, 1};
	assert(!vtk_screen_draw_image(screen, image, rgb, sizeof(rgb) - 1, 1, 2, VTK_IMAGE_RGB8, NULL));
	assert(vtk_screen_draw_image(screen, image, rgb, sizeof(rgb), 1, 2, VTK_IMAGE_RGB8, NULL));
	state->paints++;
}

static bool key(vtk_control *canvas, const vtk_event *event, void *userdata) {
	struct canvas_state *state = userdata;
	assert(canvas == state->canvas);
	assert(event->kind == VTK_EVENT_KEY);
	assert(event->key == VTK_KEY_F6);
	assert(event->alt);
	state->keys++;
	return true;
}

static bool keyboard(vtk_control *canvas, const vtk_keyboard_event *event, void *userdata) {
	struct canvas_state *state = userdata;
	assert(canvas == state->canvas);
	if (event->event.kind != VTK_EVENT_KEY) {
		return false;
	}
	assert(event->action == VTK_KEY_PRESS);
	assert(event->key_id == 'w');
	state->keyboard_presses++;
	return true;
}

static void command(vtk_control *item, void *userdata) {
	struct canvas_state *state = userdata;
	assert(item != NULL);
	state->commands++;
}

static bool prepare_context(vtk_control *canvas, const vtk_event *event, void *userdata) {
	struct canvas_state *state = userdata;
	assert(canvas == state->canvas);
	assert(event->kind == VTK_EVENT_MOUSE && event->pressed && !event->motion);
	assert(event->button == VTK_MOUSE_LEFT && event->ctrl);
	state->contexts++;
	return true;
}

static bool close_window(vtk_control *window, void *userdata) {
	struct canvas_state *state = userdata;
	assert(window == state->window);
	return ++state->closes == 2;
}

static void destroy_window(void *userdata) {
	struct canvas_state *state = userdata;
	assert(!vtk_app_free(state->app));
	state->destroys++;
}

static void test_canvas(void) {
	struct canvas_state state = {0};
	state.app = vtk_app_new();
	assert(vtk_app_set_theme(state.app, VTK_THEME_DARK));
	assert(vtk_app_init(state.app, true));
	state.window = vtk_app_window(state.app, "External UI", 40, 12);
	vtk_control *menu = vtk_add_menu(state.window, "File");
	assert(vtk_menu_item(menu, "Command", "Ctrl+J", command, &state));
	vtk_menu_separator(menu);
	state.canvas = vtk_canvas(state.window, 8, 1, paint, &state);
	vtk_control_set_expand(state.canvas, true);
	vtk_control_set_focusable(state.canvas, true);
	vtk_app_set_focus(state.app, state.canvas);

	assert(vtk_app_step(state.app, 0));
	assert(state.paints > 0);
	char snapshot[8192];
	assert(vtk_app_copy_snapshot(state.app, snapshot, sizeof(snapshot)) < sizeof(snapshot));
	assert(strstr(snapshot, "C canvas") != NULL);
	assert(strstr(snapshot, "C canvas!") == NULL);
	assert(strstr(snapshot, "\xe2\x96\x80") != NULL);

	int painted = state.paints;
	vtk_control_invalidate_paint(state.canvas);
	assert(vtk_app_step(state.app, 0));
	assert(state.paints > painted);

	vtk_event event = {.kind = VTK_EVENT_KEY, .key = VTK_KEY_F6, .alt = true};
	vtk_control_on_key(state.canvas, key, &state);
	vtk_app_dispatch(state.app, &event);
	assert(state.keys == 1);
	assert(!vtk_app_key_releases_available(state.app));
	vtk_control_on_keyboard(state.canvas, keyboard, &state);
	vtk_event press = {.kind = VTK_EVENT_KEY, .key = 'w'};
	vtk_app_dispatch(state.app, &press);
	assert(state.keyboard_presses == 1 && state.keys == 1);
	vtk_control_on_keyboard(state.canvas, NULL, NULL);
	vtk_control_on_key(state.canvas, NULL, NULL);
	vtk_app_dispatch(state.app, &event);
	assert(state.keys == 1);

	event = (vtk_event){.kind = VTK_EVENT_KEY, .key = VTK_KEY_F10};
	vtk_app_dispatch(state.app, &event);
	event.key = VTK_KEY_ENTER;
	vtk_app_dispatch(state.app, &event);
	assert(state.commands == 1);

	vtk_control *context = vtk_control_add_context_menu(state.canvas);
	assert(context != NULL);
	vtk_menu_item(context, "Context command", NULL, command, &state);
	vtk_control_on_context_menu(state.canvas, prepare_context, &state);
	vtk_rect area = vtk_control_content_rect(state.canvas);
	event = (vtk_event){.kind = VTK_EVENT_MOUSE, .button = VTK_MOUSE_LEFT,
		.pressed = true, .ctrl = true, .x = area.x + 1, .y = area.y};
	vtk_app_dispatch(state.app, &event);
	assert(state.contexts == 1 && state.commands == 1);
	event = (vtk_event){.kind = VTK_EVENT_KEY, .key = VTK_KEY_ENTER};
	vtk_app_dispatch(state.app, &event);
	assert(state.commands == 2);

	vtk_app_set_clipboard_text(state.app, "VTK");
	char text[4];
	assert(vtk_app_copy_clipboard_text(state.app, text, sizeof(text)) == 3);
	assert(strcmp(text, "VTK") == 0);

	vtk_window_on_close(state.window, close_window, &state);
	vtk_window_on_destroy(state.window, destroy_window, &state);
	assert(!vtk_window_close(state.app, state.window));
	assert(state.destroys == 0);
	assert(vtk_window_close(state.app, state.window));
	assert(state.closes == 2);
	assert(vtk_app_step(state.app, 0) == false);
	assert(state.destroys == 1);
	state.window = vtk_app_window(state.app, "Still open at shutdown", 40, 12);
	vtk_window_on_destroy(state.window, destroy_window, &state);
	assert(vtk_app_free(state.app));
	assert(state.destroys == 2);
}

static void bar_click(vtk_app *app, const vtk_event *event, void *userdata) {
	int *calls = userdata;
	assert(event->kind == VTK_EVENT_MOUSE && event->pressed);
	assert(event->button == VTK_MOUSE_RIGHT && event->x == 73 && event->y == 23);
	assert(!vtk_app_free(app));
	assert(vtk_app_set_bar_widget_text(app, "example.status", "Updated"));
	++*calls;
}

static void test_bar_widget(void) {
	vtk_app *app = vtk_app_new();
	int clicks = 0;
	char text[] = "Ready";
	const vtk_bar_widget_options widget = {
		.label = "Status",
		.text = text,
		.default_disabled = true,
		.on_click = bar_click,
		.userdata = &clicks,
	};
	assert(vtk_app_register_bar_widget(app, "example.status", &widget));
	assert(!vtk_app_register_bar_widget(app, "example.status", &widget));
	assert(!vtk_app_register_bar_widget(app, "missing-options", NULL));
	text[0] = 'X';
	bool enabled = true;
	assert(vtk_app_bar_widget_enabled(app, "example.status", &enabled) && !enabled);
	assert(vtk_app_set_bar_widget_enabled(app, "example.status", true));
	assert(vtk_app_bar_widget_enabled(app, "example.status", &enabled) && enabled);
	assert(vtk_app_init(app, true));
	assert(vtk_app_window(app, "Widget SDK smoke test", 40, 8));
	assert(vtk_app_step(app, 0));
	char snapshot[8192];
	assert(vtk_app_copy_snapshot(app, snapshot, sizeof(snapshot)) < sizeof(snapshot));
	assert(strstr(snapshot, "Ready") != NULL);

	const vtk_event press = {.kind = VTK_EVENT_MOUSE, .button = VTK_MOUSE_RIGHT,
		.x = 73, .y = 23, .pressed = true};
	vtk_app_dispatch(app, &press);
	assert(clicks == 1);
	assert(vtk_app_set_bar_widget_click(app, "example.status", NULL, NULL));
	vtk_app_dispatch(app, &press);
	assert(clicks == 1);
	assert(vtk_app_unregister_bar_widget(app, "example.status"));
	assert(!vtk_app_bar_widget_enabled(app, "example.status", NULL));
	assert(!vtk_app_set_bar_widget_text(app, "example.status", "Removed"));
	assert(vtk_app_free(app));
}

int main(void) {
	test_bar_widget();
	vtk_app *app = vtk_app_new();
	vtk_app *other = vtk_app_new();
	char title[] = "VTK";
	vtk_control *window = vtk_app_window(app, title, 40, 12);
	title[0] = 'X';
	char text[4];
	assert(vtk_control_copy_text(window, text, sizeof(text)) == 3);
	assert(strcmp(text, "VTK") == 0);
	assert(!vtk_window_close(other, window));
	assert(vtk_app_free(other));

	vtk_control *box = vtk_box(window, true);
	vtk_control *label = vtk_label(box, "Hello");
	assert(vtk_control_copy_text(label, NULL, 0) == 5);
	assert(vtk_control_copy_text(label, text, sizeof(text)) == 5);
	assert(strcmp(text, "Hel") == 0);
	vtk_control_set_text(label, NULL);
	assert(vtk_control_copy_text(label, text, sizeof(text)) == 0);
	assert(text[0] == '\0');
	assert(vtk_button(box, "OK"));
	assert(vtk_entry(box, "", 80));

	vtk_control *checkbox = vtk_checkbox(box, "Enabled", false);
	struct callback_state state = {app, checkbox, 0};
	vtk_control_on_change(checkbox, changed, &state);
	vtk_control_set_checked(checkbox, true);
	vtk_control_set_checked(checkbox, true);
	assert(state.calls == 1);
	vtk_control_on_change(checkbox, NULL, NULL);
	vtk_control_set_checked(checkbox, false);
	assert(!vtk_control_checked(checkbox));
	assert(state.calls == 1);
	assert(vtk_window_close(app, window));
	assert(vtk_app_free(app));
	test_canvas();
	return 0;
}
