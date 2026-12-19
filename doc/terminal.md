# Rendering, input and embedded terminals

## Terminal presenters

Set `app.rendering` before calling `init()` or `run()`.

```v
mut app := vtk.new_app()
app.rendering = vtk.RenderOptions{
    backend: .ansi
    slow_terminal: true
}
```

- `.ansi` is the default. It sends changed cells and uses VT scrolling when
  a full-width region consists of exact shifted rows.
- `.conservative` uses basic colors and avoids scroll-region operations and
  cursor shape requests. It still requires a VT-compatible terminal.
- `.memory` needs no terminal. Call `dispatch` and `step(0)` to drive the app,
  then read `snapshot()`. It uses the same layout and widget painting as ANSI.

For apps using the default options, set `VTK_RENDERER=conservative` or
`VTK_SLOW_TERMINAL=1` in the environment.

The slow terminal profile uses ASCII and basic colors, limits frames to about
12 per second, slows spinners, and suppresses passive mouse reports unless a
software cursor is enabled. On Unix, pending output is drained as the tty
becomes writable. The event loop can continue handling input and coalesce new
damage meanwhile. On shutdown, terminal cleanup takes priority over queued
frames and clears any input reports still buffered in the tty. On Unix,
`SIGTSTP` releases the terminal, and foreground resume reopens it
and redraws the screen. The Windows console uses its native synchronous output
and a bounded wait for size changes and embedded terminal output.

## Headless previews and tests

Compile an app with `-d vtk_snapshot` to render its first frame to stdout
and exit. If it opens a modal at startup, the preview shows that dialog.
Run these from a checkout of VTK.

```sh
v -d vtk_snapshot run app/calc.v
mkdir -p build
v -d vtk_snapshot -o build/spreadsheet-preview run app/spread.v --chart
```

Use the memory presenter in tests to drive input and assert screen contents.
`step(0)` processes pending work without waiting.

```v
import vtk

fn main() {
	mut app := vtk.new_app()
	app.rendering = vtk.RenderOptions{backend: .memory}
	mut window := app.window('Preview', 40, 10)
	mut field := vtk.entry('', 0)
	window.add(mut field)
	app.init() or { panic(err) }
	defer { app.fini() }
	app.layout()
	app.set_focus(field)
	app.dispatch(vtk.Event{kind: .paste, text: 'Headless input'})
	app.step(0)
	assert app.snapshot().contains('Headless input')
}
```

## Custom drawing

Use `ctl.invalidate_paint()` or `app.invalidate_area(rect)` when layout is
unchanged. VTK batches and recomposes the touched rows, including overlapping
windows and both cells of wide characters. Use `invalidate()` for geometry,
widget tree, or broad application changes. A custom mouse callback that returns
false can explicitly invalidate any changes it made.

Create a canvas with `vtk.canvas(width, height, paint)` and attach it to a
window or container. The painter receives the control and a clipped screen.
`Screen` offers text, fill, frame, and line primitives in absolute cell
coordinates. Use the canvas's `content_rect()` to offset local positions.

```v
fn paint_status(mut canvas vtk.Ctl, mut screen vtk.Screen) {
	area := canvas.content_rect()
	screen.text(area.x, area.y, 'Ready', vtk.bright_white, vtk.blue, vtk.bold)
}
```

Use `screen.set_cursor(x, y, shape)` to place a caret within the clip rectangle.

For a non-expanding canvas in a scroll pane's vertical box, set
`canvas.fit_width = true`. Its constructor dimensions set the aspect ratio in
terminal cells. The canvas uses the available width and its fitted height
contributes to the scroll range.

For a canvas that draws a range of rows, set `canvas.canvas_rows` to a callback
that returns the total and visible row counts. Use `content_rect()` to calculate
the counts and `canvas.top` as the first row to draw. With `canvas.scrollbar = true`,
VTK reserves the last column when the rows overflow and handles pointer input
there. Use `canvas_viewport()` when hit testing the canvas separately.

`app.overlay` is an optional `fn (mut vtk.App, mut vtk.Screen)` painter that runs
after windows, notices and popups. Use it for floating feedback such as drag
previews. It follows partial repaint clipping, so invalidate the old and new
areas when an overlay moves. `app.redraw()` and `app.snapshot()` can also render
and inspect a frame in memory without opening a terminal.

Use `screen.html_rows()` to export the current frame to a styled HTML fragment
for a monospace container. It preserves terminal colors and text attributes.
Each column occupies `1ch` and each row occupies `2ch`.

### Drawing images

VTK uses [V Image Terminal](https://github.com/trufae/vit) to convert pixels
to glyphs and colors. Load a PNG or JPEG once, then draw it into a canvas
rectangle in cell coordinates.

```v
image := vtk.load_image('photo.jpg', max_dimension: 240)!
screen.draw_image(canvas.content_rect(), &image, mode: .braille, color_depth: .ansi256)
```

`raster_image(bytes, width, height, .rgb8)` also accepts a packed framebuffer.
Use `.rgba8` for straight alpha. This constructor shares the source buffer, so a
caller can update its pixels in place before the next draw. Draws sample the
source directly and respect the screen clip.

For pixel transformations such as rotation, `vtk.load_nrgba(path)!` uses V's
`image.jpeg` and `image.png` decoders and returns a tightly packed
`image.NRGBA`. Wrap the resulting pixels with
`vtk.raster_image(pixels.pix, pixels.rect.dx(), pixels.rect.dy(), .rgba8)!`
when ready to draw. Both loaders accept the same `max_dimension` option.
Use `pixels, width, height := vtk.load_nrgba_with_size(path, max_dimension: 256)!`
when you also need the original dimensions. On macOS, reduced JPEGs use
ImageIO where possible. For background previews, `low_memory: true` also
requests ImageIO for reduced PNGs on macOS. This can take longer and saves
peak memory on large files. The portable loader downsamples after decoding.

- **Half blocks** use a top and bottom sample per cell. Use `.blocks` for color or `.blocks_gray` for grayscale.
- **Mosaic** (`.mosaic`) fits two colors and a block shape to a 2 × 4 sample grid.
- **Braille** uses a 2 × 4 sample grid. Use `.braille` for foreground and background colors, `.braille_foreground` for foreground color, or `.braille_mono` for one foreground color.
- **ASCII** uses a brightness ramp. Use `.ascii`, `.ascii_color`, or `.ascii_background` for monochrome, foreground color, or foreground and background colors.

The defaults are color half blocks, truecolor, and centered aspect fit. Set
`fit: .stretch` to fill the rectangle. ASCII-only screens use ASCII glyphs
automatically. `fg` sets the monochrome foreground. `bg` supplies the background
for foreground-only modes and the alpha matte for modes that draw background
colors. Cells with fully transparent samples leave the existing screen contents
in place.

VTK measures terminal widths per Unicode grapheme, including emoji with
presentation selectors, skin tones, flags, and ZWJ sequences. Drawing,
alignment, wrapping, and hit testing use the same widths. The terminal parser
also joins sequences delivered across separate PTY reads. To regenerate
[`lib/emoji_data.v`](../lib/emoji_data.v), use
[`tools/unicode-width.swift`](../tools/unicode-width.swift).

## Mouse cursor and hover

VTK requests xterm any-event mouse tracking (1003) with SGR coordinates (1006),
so compatible terminals report movement even when no button is held. Hover
tracking is enabled by default. An optional software cursor follows the mouse
independently of the keyboard caret.

```v
app.set_mouse_cursor(vtk.MouseCursor{
    enabled: true
    glyph: `█`
    fg: vtk.bright_white
    bg: vtk.black
})
button.mouse_enter = on_hover
button.mouse_leave = on_hover
```

Both callbacks have the usual `fn (mut vtk.Ctl, mut vtk.App)` signature.
`control.is_hovered()` is already updated when they run. Enter and leave fire once
per transition on the deepest eligible control, without bubbling to parents
or changing keyboard focus. Built-in buttons and other interactive surfaces
shade their background on hover. Popup menus use the theme's selection
colors for the current mouse or keyboard choice. Menu titles and Start also
show when their popup is open.

Set a control's hover text with `control.set_tooltip('Open a document')` or pass
`description:` to `menu.menu_item`. The tooltip appears beside the pointer with
a triangle pointing back toward it. It keeps its text on one line and clips it
to the available cells. Pass an empty string to `set_tooltip` to clear it.

A custom canvas can use the same shading in its paint callback, even when it
has no enter or leave handler.

```v
fn paint_tile(mut c vtk.Ctl, mut screen vtk.Screen) {
    bg := vtk.hover_background(vtk.blue, vtk.bright_white, c.is_hovered())
    screen.fill(c.content_rect(), ` `, vtk.bright_white, bg)
}
```

For movement without a button held, `mousefn`
receives `motion == true`, `button == .none`, and `pressed == false`.
`app.hovered_ctl()` returns the hovered control or `none`. `app.mouse_position()`
returns zero-based terminal cells, or `(-1, -1)` when the position is unknown.

Set `control.mouse_capture = true` on controls that draw their own drags.
After its `mousefn` consumes a left press, the control keeps receiving motion
and the release until the button goes up, even outside its rectangle. Focused
controls also receive bracketed paste through `keyfn` as an `Event` with
`kind == .paste`. Return true to consume the text.

The cursor supports a single-cell glyph, foreground and background colors,
and `attr`. `set_mouse_cursor` returns false for a wide, combining, or control glyph.
ASCII themes translate its glyph using the normal fallback. Disable it with
`app.set_mouse_cursor(vtk.MouseCursor{})`. `app.set_mouse_motion(false)` restores
button/drag-only reporting when the software cursor is disabled. Manage Pointer
mode requests motion reports while active so the physical mouse can move the
software cursor. These settings
can change while the app runs. In Settings, **Block mouse cursor** controls
visibility. **Transparent block mouse cursor** keeps the character under the
pointer visible and uses the cursor colors for a contrasting highlight. Set
`MouseCursor.transparent` in code or `mouse_cursor_transparent = 1` in the INI
file for the same behavior.
**Apply** previews the settings, **Save** persists them, and **Reset** turns both
options off.
The widgets demo shows the block cursor and hover feedback in its status bar.

`MouseCursor.hide_pointer` defaults to true. VTK asks the terminal whether
OSC 22 supports a `none` pointer shape. After an affirmative reply, it hides
the desktop pointer while the block cursor is visible. Disabling the block
cursor, losing terminal focus, moving outside the viewport or exiting VTK
restores the previous pointer shape with OSC 22 push/pop. Set
`hide_pointer: false` to keep the desktop pointer. Use
`app.mouse_pointer_supported()` to check the detected capability. Detection
runs asynchronously.

Hover respects clipping, window stacking, modality and overlays, and is
rechecked after layout changes. Closing, minimizing or destroying a hovered
control clears its hover state. Terminal focus loss clears hover and hides
the pointer until the next mouse report. Coordinates are limited to cells
inside the terminal. Idle movement and hover require terminal motion reports.
Leaving the terminal while it retains focus can leave the last pointer
position visible because the protocol has no portable pointer-exit event.

## Key presses, repeats, and releases

Set `control.keyboardfn` to receive keyboard input before VTK handles shortcuts
or widget behavior. Inspect `event.key_action` for `.press`, `.repeat`, or
`.release`. Return true to consume an event, for example to suppress OS repeats
while a game handles movement on its own timer. Track held keys with
`event.key_id()`, which stays stable when modifiers change. Clear the held
keys on `.focus_out`. A window can handle these events when focus is on a
regular control without its own keyboard handler.

`app.key_releases_available()` reports whether the host terminal confirmed
that it can send releases for all keys. Legacy terminals still deliver
ordinary presses, with repeats encoded like presses.

## Embedded terminals

The terminal control uses a Unix PTY or Windows ConPTY. Its xterm subset
supports cursor movement, erasing, insert/delete, scroll regions, SGR,
16/256/RGB colors, UTF-8, the alternate screen, and bracketed paste. VTK polls
output in bounded batches and releases the child process and PTY when its pane
closes.

Programs in an embedded terminal can request Kitty keyboard reports. VTK
forwards presses, repeats, and releases according to the host terminal's
capabilities and the program's requested mode. Each pane keeps its own
keyboard modes and releases forwarded keys on focus loss. Programs can also
enable focus reports with DEC mode 1004.

Applications can request X10, normal, button-motion or any-motion mouse
tracking (modes 9, 1000, 1002 and 1003), with legacy or SGR (1006) reports.
Clicks, drags and wheel events use coordinates relative to the terminal grid.
The right scrollbar sits outside that grid. Each pane keeps up to 2,000 lines
of scrollback by default. Change the limit with `scrollback` or set it to zero
to disable history and hide the scrollbar. Scroll with the wheel, drag the
scrollbar, or use Shift-PgUp, Shift-PgDn, Shift-Home, and Shift-End. Shift-wheel
scrolls through history when a program has enabled mouse reporting on the
primary screen. Typing or pasting returns to live output. The alternate screen
has no scrollback.

Terminal scrollback uses the shared VTK mouse wheel step. Programs with
mouse reporting enabled receive wheel reports directly. [Wheel settings](application.md#settings-and-themes)

Use `app.terminal_window()` for a window with tabs and split panes. Each pane
has an independent shell and scrollback. A single tab fills the client area.
With two or more tabs, click a tab to switch to it or drag it to reorder it.
Drag a split divider to resize its panes. Ctrl-W is passed to the shell like
any other control key. Choose **View → Hide Bottom Border** to give the
terminal one more row in windowed mode. **View → Show Bottom Border** restores
the border. **View → Hide Scrollbar** frees the bar's column in every pane of
the window, and **View → Show Scrollbar** brings it back. **Help → About**
shows the Terminal and VTK versions. The terminal window supports these
shortcuts.

| Shortcut | Action |
|---|---|
| Ctrl-T | New tab |
| Ctrl-N | New terminal window |
| Ctrl-PgUp / Ctrl-PgDn | Previous / next tab |
| Alt-V / Alt-H | Split side by side / stack panes |
| Alt-Left / Alt-Right | Previous / next pane |
| Ctrl-Q | Close the focused pane |
| Alt-W | Close the current tab |
| F10 | Open the menu bar |
| F11 | Toggle fullscreen |
| Ctrl+0 | Leave fullscreen |

Run `build/terminal --fullscreen [directory [title]]` to start the standalone
terminal in fullscreen. Tabs and splits remain available in fullscreen.

To embed a single shell, create a
control with `vtk.terminal(cols, rows, options)` and attach it to a layout.
Both constructors return errors on startup failure. Pass a directory and
title when opening a shell for a specific workspace.

```v
mut window := app.terminal_window(
	directory: '/path/to/worktree'
	title: 'Shell: feature-worktree'
)!
window.set_text('Shell: renamed')
```

`app.terminal_window()` inherits the application's current directory at startup
and uses `Terminal` as the title. New tabs, panes, and windows opened from that
window use the same starting directory. The directory is applied to the child
process without changing the application's working directory. Relative
paths resolve against the application's current directory. VTK passes paths
directly to the OS, so spaces and quotes need no shell escaping. Directory and
shell startup failures return an error before creating a window. Embedded
controls can also set the directory with `vtk.terminal(72, 18, directory: worktree)!`.

Pass `command: ['program', 'first argument']` to run a specific executable.
VTK looks up a bare executable name on `PATH` and passes each argument as
provided. New tabs and panes in that window use the same command.

When a shell exits, its pane closes and the remaining panes fill the available
space. When the last shell exits, the window adds `[exited]` to its title and
requests a normal window close. Set `keep_open: true` to retain the pane and its
final output. A window's `closing` callback can also veto the window close.
Embedded terminals leave their containing window open.

Both constructors accept an `on_exit` callback with the signature
`fn (mut Ctl, mut App)`. The event loop calls it once after detecting child exit,
reading available output and releasing the PTY. The callback runs before the
automatic window close. Get the terminal state with `control.terminal_state()`
and check `has_exited()` on that state. Explicit terminal and window cleanup
skip the callback.

Try `v run examples/terminal.v /path/to/worktree 'Shell: feature-worktree'`.
