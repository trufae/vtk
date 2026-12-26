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

VTK uses [V Image Terminal](https://github.com/trufae/vit) for image rendering.
For local development, keep the `vtk` and `vit` checkouts side by side or put
both on the V module search path. VTK's `v.mod` maps `vtk` to `lib/`.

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

Download the C SDK from GitHub Actions or run `make lib` from the checkout.
For SDK downloads, linking commands, and handle ownership, see the
[C API guide](c-api.md).

## Run the included apps and examples

Run these from the repository root with `vit` installed or available in `../vit`.

| Command | Try it for |
| --- | --- |
| `v run app/desktop.v` | The desktop with Word, Slides, Spread, Paint, Calc, Clock, and Files grouped by category in **Start**. |
| `v run examples/widgets.v` | Widget setup, layout, and callbacks in one gallery. |
| `v run examples/htk.v` | A port of the original HTK demo. |
| `v run app/word.v README.md` | Markdown editing, preview, alignment, and Unicode font styles. |
| `v run examples/vim.v README.md` | A standalone editor with Vim motions and commands. |
| `v run app/paint.v` | Layered ASCII and ANSI art. |
| `v run app/pics.v vtk.jpg` | Browse JPEG and PNG files in Pictures. |
| `make build/spreadsheet && ./build/spreadsheet --chart` | A spreadsheet with editable tables, formulas, and charts. |
| `v run app/files.v` | List, icon, and column views, multi-selection, and drag and drop between windows. |
| `v run examples/terminal.v` | A shell in a VTK window. |

Run `make` to build the apps, examples, VML compiler, and VML demos in
`build/`. Launch the desktop with `./build/desktop` or the spreadsheet with
`./build/spreadsheet`. See the [spreadsheet walkthrough](../app/spread/README.md).

Run `make shared` to build the desktop launcher and its VTK shared library.
Run `./build/shared/vtk-desktop` with the library in the same directory.
The shared desktop discovers apps on PATH.

Run `make apps` to build this repository's app launchers, metadata, and desktop
plugins. To try them with the shared desktop, add their build directory to PATH.

```sh
make shared apps
PATH="$PWD/build/apps:$PATH" ./build/shared/vtk-desktop
```

On Windows, executables have an `.exe` extension.

Run `make install PREFIX="$HOME/.local"` to install the shared desktop,
library, and this repository's apps with their metadata and desktop plugins.
The installed desktop command is `vtk` (`vtk.exe` on Windows).
The install also provides `vtk.h` and a `vtk.pc` file for
[linking against VTK](c-api.md#link-with-pkg-config). `PREFIX` defaults to
`/usr/local` and `DESTDIR` can stage the installation.

With the desktop built by `make all`, run an included app from its Terminal
window to open the app on that desktop. File arguments are resolved from the
launching shell's working directory. Apps run from your regular shell start
as standalone apps.

Open **Start → Programs** to browse the **Office**, **Graphics**, **Utilities**,
**Network**, **Games**, and **Other** categories. Categories appear when they have entries.
Hover over an application to see its description in a tooltip. Terminal is under
**Start → Programs → Utilities**.
Choose **Start → Run...** to enter an executable and its arguments. Quote paths
or arguments with spaces. The shared desktop opens apps with companion plugins
in desktop windows. Terminal keeps the output from other commands visible
after they exit.

Open **Start → Programs → Network → VTK Fedi** or run `build/apps/vtk-fedi`
after `make build/apps/vtk-fedi`. Fedi uses `curl` from your PATH.
Choose **Add account** and enter the server name and a personal access token
from **Preferences → Development** on that Mastodon server. Grant the app
`read` and `write` scopes. Repeat for other accounts and use **Switch account**
to change the active timeline and posting identity.

Click **Reply**, **Boost**, the star or **Quote** under a post. Click the
star again to remove a like. Right-click a post or choose **More** to copy
its text or link, hide a revealed post or undo a boost. Click a content
warning to reveal the post. Quote requires native quote support on the server.

Click any picture or avatar to open it full-screen. Use **←** and **→** to
browse pictures in a post and **Esc** to return. Fedi shows the saved preview
if it can't load the original.

Press **Ctrl+N** anywhere in the main Fedi window to compose a post.
Use **Ctrl+R** or **F5** to refresh, **Ctrl+K** to switch accounts and
**Ctrl+1** through **Ctrl+5** to switch timelines in sidebar order.
**Older posts** pages through Home, Local and Federated. **F10** opens
the File menu, **F1** opens help and **Ctrl+Q** closes the window.

Press **Esc** to focus the timeline. Use **↑** and **↓** to select a post,
**Home** and **End** to jump to the first or last post, and **Page Up**
and **Page Down** to scroll. **M** opens the selected post's menu.
Press **Enter** to reply, **L** to like, **B** to boost, **Q** to quote,
**P** to view pictures or **S** to reveal or hide sensitive content.
**Ctrl+C** copies the post text and **Ctrl+L** copies its link.
**N** and **R** also work for composing and refreshing in the timeline.

In the composer, **Ctrl+O** opens the attachment picker. You can also drop
pictures into the editor in terminals that paste file paths. For a poll,
separate two to four options with `|` and choose a duration. Polls and
pictures cannot be combined. **Enter** inserts a new line. **Ctrl+Enter**
publishes when the terminal reports it as a distinct key. Otherwise use
the **Publish** button.

Fedi stores tokens in plain text in `vtk-fedi/accounts.json` under the user
configuration directory. The latest page of each section and viewed picture
previews are saved per account under `vtk-fedi` in the user cache directory.
You can read them offline. Publishing and reactions require a connection.
Signing out removes the saved token. Delete the cache directory to clear
local copies of posts and images.

Open **Start → Programs → Network → IRC** and enter a server and nickname.
Use `ircs://host[:port]` for TLS or `irc://host[:port]` for plain TCP. A bare
hostname uses TLS. Choose **Connect**, then type `/join #channel` in the
message field. Use `/msg nickname message` to send a private message and
`/help` to list chat commands. To connect from the shell, pass the server
and nickname to `build/irc` or `build/apps/vtk-irc`. TLS verifies the server
against the system CA bundle or the PEM bundle at `SSL_CERT_FILE`.

Open **Start → Programs → Network → Gemini** or run
`build/apps/vtk-gemini gemini://geminiprotocol.net/` from the shared build.
Pass multiple URLs to open them in separate tabs.
Press **Ctrl+L** for the address bar, **Ctrl+T** for a new tab, **Alt+W** to
close the active tab, or **F5** to reload. Click links in rendered Gemtext to
follow them. On the first visit, Gemini saves the server's certificate
fingerprint and expiry for its hostname and port in `vtk/gemini-certificates.json`
in the user configuration directory. A different certificate is rejected until
the saved one expires. Open **CA** to see the current site's fingerprint or
choose **Forget Site** after verifying a replacement certificate.

The **CA** modal also accepts a trusted PEM certificate or CA bundle for the
browser window. Choose **Automatic Trust** and apply to restore first-visit
trust. **Apply** reloads the active page when the trust setting changes. Set
`VTK_GEMINI_CA` to a PEM file to set the initial bundle when launching.

To supply your own **Start → Programs** list, add a `[programs]` section to
`~/.vtk-desktop.ini` and restart the desktop.

```ini
[programs]
Notes = vtk-word "/path/to/meeting notes.md"
Calculator = vtk-calc
Files = vtk-files --icons
System Monitor = /usr/bin/top
```

Entries appear in file order. Each value takes an executable followed by
optional arguments. Quote paths and arguments that contain spaces. Apps
with a companion plugin open desktop windows. Other commands in the shared
desktop run in Terminal windows.
An empty `[programs]` section leaves Terminal under **Programs → Utilities**.

Without a `[programs]` section, the shared desktop scans PATH for executable
names beginning with `vtk-` and refreshes `~/.vtk-menu.ini` when it starts.
The desktop from `make all` includes its bundled applications and also scans
PATH when there is no configuration file. `./build/start` prints that
desktop's catalog.

Bundled applications accept `--app-info` to print their metadata without
starting the interface. Each bundled app declares its own `vtk.AppInfo`
record for the launcher, Start menu, and About dialog. External applications
can provide the same UTF-8 format in a file beside their launcher, such as
`vtk-notes.vtk-app` or `vtk-notes.exe.vtk-app`. PATH discovery reads these
files without running the launchers.

```ini
format=1
name=Notes
version=1.0
icon=N
desc=Edit notes
category=office
author=Ana Example
copyright=© 2026 Ana Example
licenses=MIT OR Apache-2.0
```

V apps can also set `AppInfo.icon_art` to four rows of 8-column printable
ASCII art. `--app-info` writes the artwork as a Base64-encoded `icon8x4`
field in the sidecar. See [icon styles and packs](application.md#settings-and-themes)
for user overrides.

The recognized categories are `office`, `graphics`, `utilities`, and `games`.
Unrecognized category values and executables without metadata appear under **Other**.
Use one printable character or emoji for `icon`, or leave it empty.
Each field occupies one line. The `format` and `name` fields are required.

With the shared desktop, use `@plugin` followed by a trusted plugin library
path and optional arguments to open a third-party window on the desktop.

```ini
[programs]
3D = @plugin "/absolute/path/to/vtk3d-plugin.dylib" "/path/to/scene.vtk3d"
Calculator = vtk-calc
```

Use the library suffix for your platform, such as `.so` on Linux or `.dll`
on Windows. Plugins run in the desktop process. See the [C API](c-api.md#desktop-plugins)
for the entry point and handle lifetime.

For PATH discovery and **Run...**, place the plugin next to the executable
and append `.vtk-plugin.so` on Linux, `.vtk-plugin.dylib` on macOS, or
`.vtk-plugin.dll` on Windows to the full executable filename. For example,
`vtk-3d` pairs with `vtk-3d.vtk-plugin.dylib` on macOS, and `vtk-3d.exe`
pairs with `vtk-3d.exe.vtk-plugin.dll` on Windows. The desktop uses the
plugin when launching the command and passes it the command's arguments.

Windows discovery looks for `vtk-*.exe` launchers.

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

## Pictures

Open **Start → Programs → Graphics → Pictures** or double-click a JPEG or PNG
in Files or on the desktop. After `make apps`, try `build/apps/vtk-pics vtk.jpg`
or pass a folder to start at its first picture. Pictures browses files in
filename order and wraps at either end of the folder.
Folders with several pictures have a thumbnail sidebar. Click a thumbnail to
open it. Scroll the sidebar to see more pictures without changing the selection.
Choose **Render** to switch between VIT's blocks, grayscale, mosaic, Braille
and ASCII modes. An asterisk marks the selected mode.

Pictures starts with a preview of up to 256 pixels on the longest side and
loads more detail in the background when the zoom, window or rendering mode
needs it. The status bar shows the original dimensions in the current orientation.

| Action | Controls |
| --- | --- |
| Open a picture or reload the current one | **Ctrl+O** or **F5** |
| Previous or next picture | **Left** or **Right**, or **H** or **L** |
| Show or hide thumbnails | **F9** or **View → Thumbnails** |
| Zoom in or out | **+** or **-**, or scroll over a detail to zoom there |
| Pan | Drag the picture or use **Shift+arrows** |
| Fit to window | **0** resets zoom and pan. The status bar shows **100%** at fit. |
| Rotate a quarter turn left or right | `[` or `]` (`R` also rotates right) |
| Flip horizontally or vertically | **X** or **Y** |
| Cycle all nine rendering modes | **B** |
| Toggle full screen | **F11** by default |
| Rename | **F2** keeps the original extension if you omit it. |
| Move | **M**, select an existing folder, then press **Choose**. |
| Permanently delete | **Delete**, then confirm. The initial selection is **No**. |

Rotation, flips and zoom apply only to the current view. Rename and move keep the
original image data and reject an existing destination. After moving or
deleting a picture, the viewer stays in the source folder.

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
