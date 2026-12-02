# Getting started

## Install V and VTK

Build V from its Git repository. On macOS and Linux, run these commands from
the directory where you want to keep the compiler. They require Git, Make, and
a C toolchain.

```sh
git clone https://github.com/vlang/v
cd v
make
export PATH="$PWD:$PATH"
```

The PATH setting applies to the current shell. Add the absolute path to the V
checkout to your shell's startup file to keep it across sessions. On Windows,
build with `makev.bat` and add the checkout directory to PATH. See the platform
notes in the [V installation guide](https://github.com/vlang/v#installing-v-from-source).

Install the toolkit through V's package manager.

```sh
v install https://github.com/trufae/vtk
```

VTK uses V's standard library and native OS bindings. It has no additional VPM
dependencies. If you manage modules by hand, place the entire checkout in a V
module search path as `vtk`. The root `v.mod` maps that module to `lib/`.

## Your first app

Save this as `main.v` in a directory for your app and run `v run main.v`.

```v
import vtk

fn pressed(mut _ vtk.Ctl, mut app vtk.App) {
	app.notify('Hello from V', 2000)
}

fn main() {
	mut app := vtk.new_app()
	mut window := app.window('Hello', 40, 12)
	mut body := vtk.box(true)
	mut help := vtk.label('Tab moves focus. Ctrl-C quits.')
	mut button := vtk.button('Press me')
	button.changed = pressed
	body.add(mut help)
	body.add(mut button)
	window.add(mut body)
	app.run() or { panic(err) }
}
```

`vtk.new_app()` creates the app and `app.window` registers a window sized in
terminal cells. The label and button share a vertical box. Click the button,
or focus it with Tab and press Enter, to show a notification. `app.run()`
runs the event loop and restores the terminal on exit. See
[Controls and layout](controls.md) and [App, windows and dialogs](application.md).

## Link to VTK as a shared library

Run `make lib` in the VTK checkout. It writes `build/libvtk.dylib` on macOS,
`build/libvtk.so` on Linux, or `build/vtk.dll` and `build/libvtk.dll.a` on
Windows with MinGW.

The shared library exposes the C API in [`include/vtk.h`](../include/vtk.h).
It covers the terminal loop, windows, boxes, labels, buttons, entries,
checkboxes, and change callbacks. V programs can link to the same API
through V's C interop.

Save this as `hello.c` and run it in a terminal. Focus the button and press
Enter to quit.

```c
#include "vtk.h"

static void quit(vtk_control *button, void *userdata) {
    (void)button;
    vtk_app_quit(userdata);
}

int main(void) {
    vtk_app *app = vtk_app_new();
    vtk_control *window = vtk_app_window(app, "Hello", 40, 12);
    vtk_control *body = vtk_box(window, true);
    vtk_label(body, "Press Enter to quit.");
    vtk_control *button = vtk_button(body, "Quit");
    vtk_control_on_change(button, quit, app);
    bool ran = vtk_app_run(app);
    vtk_app_free(app);
    return ran ? 0 : 1;
}
```

Set `VTK_DIR` to the absolute path of the checkout. On macOS and Linux,
link the program and set its runtime library search path with these flags.

```sh
cc -I"$VTK_DIR/include" hello.c -L"$VTK_DIR/build" -lvtk \
  -Wl,-rpath,"$VTK_DIR/build" -o hello
./hello
```

On Windows, use MinGW GCC with the same include and library directories and
`-lvtk`. Place `vtk.dll` next to the executable or on `PATH`.

For V, declare the C functions your program uses. This example creates a
window and reads its title through the shared library.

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

Call the API on the main thread. The app owns all its controls. Handles
expire when their window closes, the event loop returns, or the app is
freed. Release the app with `vtk_app_free` after the event loop returns.
Strings passed in are copied. The caller owns callback userdata and keeps
it valid while the callback is set.

## Run the included apps and examples

Run these from the repository root after cloning
`https://github.com/trufae/vtk`. V resolves the local toolkit, so a separate
package install is optional for these commands.

| Command | Try it for |
| --- | --- |
| `v run app/desktop.v` | The shared desktop with Word, Slides, Spread, Paint, Calc, Clock, and Files in **Start → Programs**. |
| `v run examples/widgets.v` | Widget setup, layout, and callbacks in one gallery. |
| `v run examples/htk.v` | A port of the original HTK demo. |
| `v run app/word.v README.md` | Markdown editing, preview, alignment, and Unicode font styles. |
| `v run examples/vim.v README.md` | A standalone editor with Vim motions and commands. |
| `v run app/paint.v` | Layered ASCII and ANSI art. |
| `make build/spreadsheet && ./build/spreadsheet --chart` | A spreadsheet with editable tables, formulas, and charts. |
| `v run app/files.v` | List, icon, and column views, multi-selection, and drag and drop between windows. |
| `v run examples/terminal.v` | A shell in a VTK window. |

Run `make` to build the apps, examples, VML compiler, and VML demos in
`build/`. Launch the desktop with `./build/desktop` or the spreadsheet with
`./build/spreadsheet`. See the [spreadsheet walkthrough](../app/spread/README.md).

For declarative layouts, run `make vml`. The compiler at `./build/vmlc`
turns a `.vml` file such as `dialog.vml` into a V file with a
`build_dialog(mut app)` function. Compile the generated file alongside the app.
Try `./build/vml-hello` or follow the [VML guide](../vml/README.md).

### Favorite folders

In Files, use **Favorites → Add Current Folder** to bookmark the folder
you are viewing. **Favorites → Manage Favorites** lets you add and remove
entries and edit their names and paths. Choose a favorite in the menu or
in the sidebar of an Open or Save dialog to go to that folder. In the
sidebar, you can also use the arrow keys and press Enter.

Favorites are shared through `~/.vtk-files.ini`. You can edit the file
directly. Entries appear in the order written, and `~/` points to your
home directory.

```ini
[favorites]
Home = ~
Root = /
Desktop = ~/Desktop
Pictures = ~/Pictures
Projects = ~/Work/Current Projects
```

With no `[favorites]` section, VTK shows Home, Root, Desktop, Documents,
Downloads, and Pictures. An empty section clears the list. Press F5 in
Files to reload manual edits. New file dialogs read the file when they open.

## Import and export art in Paint

Save editable layers, page settings, and palettes in a `.vtkdraw` project.
**File → New → Drawing** starts a blank window. **File → Open** opens a
project in a new window when the current window already holds a drawing.
**File → Import** places a plain-text or ANSI file on a new layer. Paint
uses the longest line in terminal columns and the number of lines to size
the import. An optional first line such as the following declares dimensions
and protected margins in cells.

```text
#!vtkdraw width=80 height=25 top=1 right=2 bottom=1 left=2
```

**File → Export** offers Canvas, Layer, and Selection. Canvas and Selection
combine visible layers. Selection crops the output to the selected rectangle.
Layer exports the active layer. ANSI import reads foreground and background
SGR colors. Text export can include ANSI RGB colors and the page header,
with either UTF-8 or ASCII characters. HTML export preserves colors. DOS
video-cell export writes raw CP437 character bytes followed by VGA color
attributes. The high nibble holds the background and the low nibble holds
the foreground, with blink disabled. Raw DOS files use the page dimensions
to determine row boundaries.

VTK is a standalone V port of the Borland-style HTK from
[AholyC](https://github.com/trufae/aholyc). The original HolyC library remains
in that project. VTK follows the repository's
[public-domain dedication](../COPYING).
