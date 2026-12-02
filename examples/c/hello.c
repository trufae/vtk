#include "vtk.h"

#include <stdio.h>

enum { name_byte_limit = 40 };

struct hello_window {
	vtk_app *app;
	vtk_control *name;
	vtk_control *greeting;
	vtk_control *show_notification;
};

static void greet(vtk_control *button, void *userdata) {
	(void)button;
	struct hello_window *hello = userdata;
	char name[name_byte_limit + 1];
	char greeting[name_byte_limit + sizeof("Hello, !")];
	vtk_control_copy_text(hello->name, name, sizeof(name));
	snprintf(greeting, sizeof(greeting), "Hello, %s!", name[0] ? name : "world");
	vtk_control_set_text(hello->greeting, greeting);
	if (vtk_control_checked(hello->show_notification)) {
		vtk_app_notify(hello->app, greeting, 2000);
	}
}

static void quit(vtk_control *button, void *userdata) {
	(void)button;
	vtk_app_quit(userdata);
}

int main(void) {
	vtk_app *app = vtk_app_new();
	vtk_control *window = vtk_app_window(app, "Hello from C", 48, 12);
	vtk_control *body = vtk_box(window, true);
	vtk_label(body, "Type your name, then Tab to Greet.");
	struct hello_window hello = {
		.app = app,
		.name = vtk_entry(body, "", name_byte_limit),
		.greeting = vtk_label(body, "Hello, world!"),
		.show_notification = vtk_checkbox(body, "Show notification", false),
	};
	vtk_control *greet_button = vtk_button(body, "Greet");
	vtk_control *quit_button = vtk_button(body, "Quit");
	vtk_control_on_change(greet_button, greet, &hello);
	vtk_control_on_change(quit_button, quit, app);

	bool ran = vtk_app_run(app);
	vtk_app_free(app);
	if (!ran) {
		fputs("Could not start VTK. Run this example in a terminal.\n", stderr);
		return 1;
	}
	return 0;
}
