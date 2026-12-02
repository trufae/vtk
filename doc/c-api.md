# VTK C API

The C API covers a subset of the V toolkit. It includes the terminal loop,
windows, boxes, labels, buttons, entries, checkboxes, notifications, and
change callbacks. The V toolkit also has controls such as tables, charts,
menus, and embedded terminals.

## Build the shared library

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
`@[export]`. The public declarations are checked into the repository.
When adding an entry point, update the V bindings, C header, and Windows
export list together, then run `make test-lib` to build and run C and V clients.
See the [V bindings](../bindings/c/vtk_c.v), [C header](../include/vtk.h), and
[Windows export list](../bindings/c/vtk.def).

## Build and run the C example

```sh
make -C examples/c run
```

Type a name and activate **Greet** by clicking it or pressing Enter while it
has focus. The example reads the entry from a C callback and updates a label.
Check **Show notification** to display the greeting as a notification too.
Use **Quit** or Ctrl-C to exit. See the [C source](../examples/c/hello.c) and
[Makefile](../examples/c/Makefile).

To build without running, use `make -C examples/c`. The Makefile builds the
library and puts the executable in `build/vtk-c-hello` or
`build/vtk-c-hello.exe`.

## Link your own C program

Include `vtk.h` in your C source and set `VTK_DIR` to the absolute path of
the VTK checkout. With the library built, compile and run on macOS or Linux
using the following commands. The runtime search path lets the loader find
VTK in the checkout's build directory.

```sh
VTK_DIR=/absolute/path/to/vtk
cc -std=c99 -I"$VTK_DIR/include" my-app.c -L"$VTK_DIR/build" -lvtk \
  -Wl,-rpath,"$VTK_DIR/build" -o my-app
./my-app
```

In a MinGW shell on Windows, link with the import library using `-lvtk`.
Place the executable next to `vtk.dll`, as shown here, or make the DLL
available on `PATH`.

```sh
gcc -std=c99 -I"$VTK_DIR/include" my-app.c -L"$VTK_DIR/build" -lvtk \
  -o "$VTK_DIR/build/my-app.exe"
"$VTK_DIR/build/my-app.exe"
```

## Work with apps and controls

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
	C.vtk_control_copy_text(window, &title[0], title.len)
	println(unsafe { cstring_to_vstring(&title[0]) })
	C.vtk_app_free(app)
}
```

On macOS and Linux, save it as `hello.v` and build it with the platform C compiler.

```sh
v -cc cc -cflags "-I\"$VTK_DIR/include\"" \
  -ldflags "-L\"$VTK_DIR/build\" -lvtk -Wl,-rpath,\"$VTK_DIR/build\"" \
  -o hello-v hello.v
./hello-v
```
