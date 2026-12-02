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

int main(void) {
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
	return 0;
}
