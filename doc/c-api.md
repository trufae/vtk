# VTK C API

The C API covers windows, basic controls, menus, modal dialogs, custom canvases,
input events, and the terminal loop. See the [public header](../include/vtk.h) for
the complete list of C functions. V also exposes interfaces for tables, charts,
embedded terminals, and other controls.

## Download the C SDK

Download `vtk-sdk.zip` from a successful **C SDK** workflow run.
The archive contains `include/vtk.h` and these platform libraries.
[GitHub Actions](https://github.com/trufae/vtk/actions/workflows/sdk.yml)

| Target | SDK files |
| --- | --- |
| Linux x64 | `lib/linux-x64/libvtk.so` |
| Linux ARM64 | `lib/linux-arm64/libvtk.so` |
| macOS ARM64 | `lib/macos-arm64/libvtk.dylib` |
| Windows x64 | `lib/windows-x64/vtk.dll` and `lib/windows-x64/libvtk.dll.a` |

## Build the shared library from source

From the VTK checkout, run this with V, Make, and a C compiler on your PATH.
Use MinGW GCC on Windows.

```sh
make lib
```

| Platform | Build output |
| --- | --- |
| macOS | `build/libvtk.dylib` |
| Linux | `build/libvtk.so` |
| Windows | `build/vtk.dll` and the MinGW import library `build/libvtk.dll.a` |

The V compiler builds the shared library from the binding functions marked
`@[export]`. The Windows build generates its export list from the annotations
in `bindings/c/`.
When adding an entry point, update the V bindings and C header, then run
`make test-lib` to compare C record sizes, field offsets, and enum values with
the bindings and run the C and V clients.
See the [V bindings](../bindings/c/vtk_c.v) and [C header](../include/vtk.h).

Run `make shared` to build the desktop launcher and its library in
`build/shared`. It supports the same C API as `make lib`. Point
`VTK_LIB_DIR` at `build/shared` to use that build. Run `make test-shared`
to run the C and V link tests against it.

## Link with pkg-config

Run `make install-lib PREFIX="$HOME/.local"` to install just the library, header
and pkg-config file. Use `make install` for the full desktop and apps. Set
`PKG_CONFIG_PATH` for a non-system prefix.

```sh
export PKG_CONFIG_PATH="$HOME/.local/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
cc my-app.c $(pkg-config --cflags --libs vtk) -o my-app
```

With r2pm, `r2pm -r pkg-config --cflags --libs vtk` looks up the installed
package. In a V C binding, add `#pkgconfig vtk` and `#include <vtk.h>` to
consume the same flags and build the client as described under
[Link from V](#link-from-v). For Vala, use them when compiling and linking the C
generated from your Vala source and bindings. On Windows, keep the installed
`bin` directory on `PATH` so clients can load `vtk.dll`.

## Link your own C program from a checkout or SDK

Include `vtk.h` in your C source. Set `VTK_DIR` to the absolute path of the
unpacked SDK or the VTK checkout. Set `VTK_LIB_DIR` to the directory for your
target in the table above, or to `$VTK_DIR/build` for a source build.
On macOS and Linux, add that directory to the runtime library search path.

```sh
VTK_DIR=/absolute/path/to/sdk
VTK_LIB_DIR="$VTK_DIR/lib/linux-x64"
cc -std=c99 -I"$VTK_DIR/include" my-app.c -L"$VTK_LIB_DIR" -lvtk \
  -Wl,-rpath,"$VTK_LIB_DIR" -o my-app
./my-app
```

In a MinGW shell on Windows, link with the import library using `-lvtk`.
Place the executable next to `vtk.dll`, as shown here, or make the DLL
available on `PATH`.

```sh
VTK_LIB_DIR="$VTK_DIR/lib/windows-x64"
gcc -std=c99 -I"$VTK_DIR/include" my-app.c -L"$VTK_LIB_DIR" -lvtk \
  -o "$VTK_LIB_DIR/my-app.exe"
"$VTK_LIB_DIR/my-app.exe"
```

## Work with apps and controls

- Use `vtk_control_add_context_menu` to attach a menu to a control. Populate it
  with `vtk_menu_item` and `vtk_menu_separator`. VTK opens the menu on right-click
  or Ctrl+click. An optional `vtk_control_on_context_menu` callback receives the
  press coordinates before the menu opens. Return `true` to open the attached menu.
- On the main thread, create an app with `vtk_app_new` and add a window with
  `vtk_app_window`. Window dimensions are in terminal cells. Pass the
  window or a box as the parent when creating a child control. For
  `vtk_box`, pass `true` for vertical layout or `false` for horizontal layout.
- Use `vtk_control_on_change` to attach a callback to a button, entry, or
  checkbox. The callback receives the control and the `userdata` you passed
  when registering it. Keep `userdata` valid while the callback is set.
  Pass a `NULL` callback to clear it.
- Use `vtk_control_set_text` to update a control's text and
  `vtk_control_copy_text` to read it. VTK copies input strings and treats
  `NULL` as empty text. To size a buffer for reading, pass `NULL, 0` to
  `vtk_control_copy_text` and allocate the returned byte count plus one.
  A smaller buffer receives a truncated byte string with a NUL terminator if
  its capacity is positive.
- Read or set a checkbox with `vtk_control_checked` or
  `vtk_control_set_checked`. Setting a different value calls its change
  callback synchronously. An entry's limit is measured in bytes. Pass zero
  for an unlimited entry.
- Call `vtk_app_run` to start the event loop. Use `vtk_app_notify` to show a
  message with a timeout in milliseconds, `vtk_window_close` to close a
  window, or `vtk_app_quit` to stop the loop from a callback.
  `vtk_app_run` returns `false` if it cannot start.
- Release the app with `vtk_app_free` after the loop returns. The app owns
  each control. Control handles expire when their window closes, the loop
  returns, or the app is freed. `vtk_app_free` returns `false` during the
  loop or a callback.

Set the application details once in a `vtk_app_info` record. Call
`vtk_app_info_query(&info, argc - 1, argv + 1)` before opening the terminal,
and return success if it handles the query. Use `vtk_dialog_about` with
the same record for an About dialog. The optional `author`, `copyright`,
and `licenses` strings appear in both places. Set any omitted field to
`NULL`. Recompile C clients that use `vtk_app_info` with the updated header.

## Desktop plugins

A desktop plugin is a dynamic library linked against the same shared VTK
library as the desktop launcher. Export `vtk_plugin_open_v1` with the signature of
`vtk_plugin_open_v1_fn` in `vtk.h`. The desktop calls it on the main thread
with its app handle, the configured arguments, and the working directory.
The arguments and directory are UTF-8 strings borrowed for the call.

Create windows with the supplied app handle. The desktop owns the handle and
its event loop. Use `vtk_window_close` to close your window and
`vtk_window_on_destroy` to release callback state, including during desktop
shutdown. Report startup errors with `vtk_app_notify`.

Add the library with [an `@plugin` entry](getting-started.md#run-the-included-apps-and-examples)
in `~/.vtk-desktop.ini` or install it next to its executable with the desktop
plugin suffix for the platform. For animation, use `vtk_app_every` to schedule
callbacks on the app thread and cancel the timer with `vtk_app_cancel_timer`
when its owner is destroyed.

### Register a desktop bar widget

Register widgets with the desktop's supplied app handle. The ID should be
stable across launches and contain only ASCII letters, digits, dots, hyphens,
or underscores. The label appears in **Start → Settings → Bar widgets**.

```c
const vtk_bar_widget_options battery = {
    .label = "Battery",
    .text = "BAT 78%"
};
if (!vtk_app_register_bar_widget(app, "example.battery", &battery)) {
    vtk_app_notify(app, "Could not register the battery widget", 3000);
}
```

Update with `vtk_app_set_bar_widget_text` and remove with
`vtk_app_unregister_bar_widget`. Save in Settings to keep visibility preferences
across desktop sessions. Set `on_click` to receive mouse presses and
`on_configure` to add a **Configure...** button. Pass the Settings control
received by `on_configure` as the owner of any `vtk_dialog_*` calls. Keep
callback data valid while its callbacks are registered. Cancel program timers
before releasing the widget's userdata.

## Draw a canvas and handle input

Use `vtk_control_on_keyboard` for key actions and focus changes. Its
`vtk_keyboard_event` includes the usual event, the action, and a key ID that
stays stable across modifier changes. Return true to consume a key before
default handling. Use `vtk_app_key_releases_available` to check host support.

Add a canvas to a window with `vtk_canvas`. During the paint callback, use
`vtk_control_content_rect` to find its drawing area and the `vtk_screen_*`
functions to paint in terminal cells. Borrow the screen only for the callback.
Call `vtk_control_invalidate_paint` after changing the content to schedule a
repaint.

`vtk_screen_draw_image` draws packed RGB8 or straight-alpha RGBA8 pixels inside a
cell rectangle. The pixel buffer is borrowed for the call. Pass `NULL` options
for truecolor half blocks with centered aspect fit, or pass `vtk_image_draw_options`
to choose Braille, ASCII, color depth, scaling, and fallback colors. See
[Drawing images](terminal.md#drawing-images) for the mode behavior.

Attach commands with `vtk_add_menu` and `vtk_menu_item`. A key or mouse callback
returns true when it consumes an event. Make a canvas focusable to receive
keyboard input. Enable mouse capture to keep receiving a drag after it leaves
the canvas. Keep callback data alive until the callback is cleared or the
control is closed.

For a headless client, call `vtk_app_init(app, true)`, send events with
`vtk_app_dispatch`, and use `vtk_app_step(app, 0)` to advance the loop
without waiting. Use `vtk_app_copy_snapshot` to read the rendered frame.
The [C smoke test](../tests/shared/smoke.c) exercises this flow.

## Link from V

Declare the C functions your V program uses. This example creates a window
and reads its title through the shared library.

```v
#include "vtk.h"

fn C.vtk_app_new() voidptr
fn C.vtk_app_window(app voidptr, title &char, width i32, height i32) voidptr
fn C.vtk_control_copy_text(control voidptr, buffer &char, capacity uint) uint
fn C.vtk_app_free(app voidptr) bool

fn main() {
	app := C.vtk_app_new()
	window := C.vtk_app_window(app, c'Hello', 40, 12)
	mut title := [6]char{}
	if C.vtk_control_copy_text(window, &title[0], title.len) == 5 {
		println(unsafe { tos(&u8(&title[0]), 5) })
	}
	C.vtk_app_free(app)
}
```

Build V clients of the C SDK with `-gc none`. The shared library already has
a Boehm garbage collector. On Linux, a second collector in the client can
overwrite its thread suspension signal handlers when the library uses workers.
The client must release its own heap allocations. The shared library continues
to collect its allocations. A native V application can `import vtk` to use V's
default GC.

On macOS and Linux, save the example as `hello.v` and build it with the platform
C compiler.

```sh
v -cc cc -gc none -cflags "-I\"$VTK_DIR/include\"" \
  -ldflags "-L\"$VTK_LIB_DIR\" -lvtk -Wl,-rpath,\"$VTK_LIB_DIR\"" \
  -o hello-v hello.v
./hello-v
```
