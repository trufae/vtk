# App, windows and dialogs

`vtk.App` manages windows, focus, the desktop, the clipboard and the event
loop. Use `app.run()!` for a standalone app. For a loop you control, call
`app.init()!` once, `app.step(timeout_ms)` to process events and paint, and
`app.fini()` for cleanup. Use `app.dispatch(event)` to feed a VTK event
directly. See the [headless example](terminal.md#headless-previews-and-tests).

## Window management

Create a window with `app.window(title, width, height)`. Window dimensions
and positions are measured in terminal cells. Use `app.raise(mut window)`
to bring one forward, `app.move(mut window, x, y)` to reposition it, and
`app.set_size_limits(mut window, min_w, min_h, max_w, max_h)` to constrain
resizing. It returns false for targets other than open windows owned by the app.
`app.minimize`, `app.maximize`, `app.restore`, and `app.always_on_top` act
on individual windows. `app.tile()` and `app.cascade()` arrange the workspace.

Call `app.set_fullscreen(mut window, true)` to fill the host terminal with the
window's client area. The title, frame, window menus, and app bar are hidden.
Pass `false` to restore the previous window geometry and maximized state. The
method returns `false` if the window is unavailable or blocked by a modal dialog.

On a shared VTK desktop, give each program an `application_id` and use it
when creating each of its windows, for example
`app.window('Document', 78, 24, application_id: 'my.editor')`. Windows with
the same ID are grouped within that `vtk.App`. Windows created without an
ID share the default group, which is sufficient for standalone apps.

Windows drag by their title, resize from the frame and support minimize,
maximize, restore, tile, cascade, size limits and always-on-top ordering.
Double-click a title to maximize the window. Double-click again to restore it.
Drag a maximized window's frame edge or corner to resize it from its current bounds.
The minimum window size is 16 columns by 3 rows, including the frame.
New and arranged windows fit inside the workspace when their size limits allow.
Move a window past the left, right, or bottom edge to leave part of it off-screen.
The title stays inside the workspace, clear of the app bar. The hamburger menu
and the first five title columns stay visible when space permits, so you can drag
the title or use the menu to move or resize.
Terminal resizing preserves screen-edge attachments and touching window borders,
including manually arranged tiles. Shared borders follow the workspace proportions.
Windows attached along only one edge retain their size where space permits.
Unattached axes preserve the proportional gaps to opposite workspace edges without
resizing the window, so centered windows stay centered. Window size limits take
precedence, and windows are clamped to fit when space is limited. Windows moved
partially off-screen keep their placement as far as the visible title allows.
Repeated resizes retain the original layout without rounding drift, even
after a terminal temporarily becomes too small to contain the minimum sizes.
Set `window.controls` to a bitmask of `vtk.window_menu`, `vtk.window_minimize`,
`vtk.window_maximize`, and `vtk.window_close` to choose the title buttons.
On the app bar's `[= AppName]` button, click `=` for the window actions menu
or click its name to raise and restore the window. Right-click or Ctrl+click
anywhere on the button or the window frame for window actions. A minimized
window's menu includes **Restore window**.
Buttons keep their creation order when windows are raised, minimized or pinned.

## Keyboard shortcuts

Tab and Shift-Tab cycle focus. F7 and F8 cycle windows forward and backward in
creation order on the active desktop. Ctrl-Tab and Ctrl-Shift-Tab are aliases.
F11 toggles fullscreen. Ctrl+0 also leaves fullscreen and toggles it in a
standalone app that disables the desktop. Cycling away from a fullscreen
window restores its placement before switching.

Set `next_window_key`, `previous_window_key`, `fullscreen_key`, and
`leave_fullscreen_key` in the `[vtk]` settings section or call
`app.set_window_keys(...)`. Use comma-separated aliases or `None` to clear an
action. Each supplied setting replaces that action's defaults. Conflicting
bindings reject the shortcut update. These keys are reserved for the window
manager even when an embedded terminal or custom keyboard callback has focus.

F12 or Ctrl+G opens **Manage**. Set `manage_key` to change those aliases.
Inside Manage, press Enter to browse commands or use the following keys.
Escape backs out one layer. Press the Manage shortcut again to return directly
to the application.

| Key | Action |
|---|---|
| n / p / f | Next window, previous window, or fullscreen. |
| w | Pick a window, including minimized windows. |
| m / r | Move or resize with arrows or h/j/k/l. Enter commits. Escape cancels. |
| v | Browse widgets with j/k, arrows, or Tab. Enter activates a button or hands input to the selected control. |
| c | Move the software cursor with the mouse, arrows, or h/j/k/l. Enter clicks, R right-clicks, and Space starts or ends a left-button drag. |
| t | Open Tiling mode. |

After opening a context menu in Pointer mode, move the cursor onto a command
and press Enter or click it. Press Escape to dismiss the menu.
Pointer mode also accepts b for middle click, x for double click, u/d for
vertical scrolling, and bracket keys for horizontal scrolling. Press ? to
browse pointer commands. Pointer mode works with the normal cursor setting
off and releases a held button when you leave the mode.

Ctrl+1 through Ctrl+9 select tabs in their current order. The shortcut uses
the tab strip containing focus, or the first visible strip in the active window.
F10 opens the window menubar. Ctrl-W goes to the focused terminal as shell
input; in other windows it opens the active window's hamburger menu. Use the
arrow keys and Enter to choose Move, Resize, or another window action. Ctrl-Q
closes the focused pane in a [terminal window](terminal.md#embedded-terminals),
and the window when it is the last pane.
Ctrl-S opens Start when the active app leaves it available. Apps can use
Ctrl-S for Save, and a focused terminal receives it as shell input.
Ctrl+Esc toggles Start on the desktop and opens it over a fullscreen window.
If your terminal sends Ctrl+Esc as plain Escape, use Ctrl-F10 to open Start.
Ctrl-number shortcuts require a terminal that reports modified digits.
Ctrl-O also opens Start when unused by the active app or when a terminal has focus.
Menus also accept h/j/k/l. Escape closes dismissable windows.
In text fields, Ctrl-Backspace deletes the previous word when the terminal
reports that chord.
Ctrl-F7 and Ctrl-F8 start keyboard Move and Resize. Arrow keys move one cell
and Shift-arrows move five cells. Enter accepts the new rectangle, and
Escape restores the original.
`parse_binding` and `app.set_keys` configure Move and Resize atomically.
The legacy Alt shortcuts still work.

## Desktop launchers and notifications

`app.register(name, callback)` adds a launcher to **Start** and keeps the
event loop running after the last window closes. The callback has signature
`fn (mut vtk.App)` and can capture launcher state. Pass `category:` to group
launchers under a named submenu in **Start → Programs**, `icon:` for a printable
character or emoji, and `description:` for the hover tooltip. Set
`app.start_programs = true` to also place uncategorized launchers under
**Programs**. `app.notify(text, timeout_ms)` posts
a dismissible notification. A zero timeout keeps it visible until closed.
`app.after(ms, callback)` and `app.every(ms, callback)` run one-shot and
repeating callbacks on the event-loop thread. Save the returned ID for
`app.cancel_hook(id)`.

Declare your app's details once in a `vtk.AppInfo` record. Pass it to
`vtk.run_program(args, info, launch)` to support `--app-info`, and to
`app.about_app_for(owner, info)` to show the same name, version, and
description in Help → About. Set the optional `author`, `copyright`, and
`licenses` fields to include credits and licensing in both places. The
`licenses` field accepts a single-line expression such as `MIT OR Apache-2.0`.

## Dialogs

Built-in dialogs run a nested event loop until dismissed. With a window as
`owner` they block that window. With `none` they block the entire VTK screen,
including Start.

| Call on `app` | Result |
| --- | --- |
| `msgbox_for(owner, title, text)` | Message with an OK button. |
| `confirm_for(owner, title, text)` | `true` on confirmation. |
| `prompt_for(owner, title, text, initial)` | Entered text as `?string`. |
| `choice_for(owner, title, items, columns)` | Zero-based index, or `-1` on cancellation. |
| `list_choice_for(owner, title, items, selected)` | Zero-based index, or `-1` on cancellation. |
| `file_pick_for(owner, directory)` | Selected path as `?string`, with a favorites sidebar. |
| `file_save_for(owner, title, initial)` | Destination path as `?string`, with a favorites sidebar and an initial filename or path. |
| `color_pick(owner, title, rgb)`, `emoji_pick(owner)` | Optional color or emoji. |
| `date_pick(owner, title, initial)` | Selected date as `?time.Time`. |
| `history_for(owner, mut editor)` | An editor's undo history dialog. |

In a `list_choice_for` dialog, press `/` to focus the filter. Every word must
appear in an item's label, in any order and regardless of case. Use the arrow
keys to choose a match and Enter to confirm.
Set `focus_filter: true` to open the dialog with its filter already focused.

Pass `prompt: 'Are you sure?'` to `choice_for` to show a question above the
choices and dock the choices at the bottom of the dialog.

```v
fn ask_name(mut button vtk.Ctl, mut app vtk.App) {
	if name := app.prompt_for(button.owner_window(), 'Profile', 'Your name', '') {
		app.notify('Hello, ${name}!', 2000)
	}
}
```

Pass `app.top_window()` as the owner to target the current top window.
The confirmation from `app.confirm_quit()` is screen-modal.

Both file dialogs leave the working directory unchanged. The save dialog
returns a path for the caller to write and leaves overwrite confirmation to
the caller. Both use the same favorites as the Files app.

Pass `filters` to `file_pick_for` to add a **File type** dropdown. The dialog
starts with the first filter and adds **All files**. Extensions match
case-insensitively with or without a leading dot. Directories stay visible, and
you can still type a path directly.

```v
path := app.file_pick_for(owner, directory, filters: [
	vtk.FileFilter{label: 'Audio', extensions: ['mp3', 'flac', 'wav']},
	vtk.FileFilter{label: 'Playlists', extensions: ['m3u', 'm3u8']},
])
```

Use `app.file_pick_for(owner, directory, folders_only: true)` to choose an
existing directory. The list shows folders only. Enter on a list item browses
that folder. **Choose** or Enter in the path field accepts the displayed path.

Use `file_menu.add_recent_files(scope, open_callback)` to add **Open Recent**.
Call `app.remember_recent_file(scope, path)` after a successful open. Each
editor keeps five paths in `vtk.ini`, and Files shows the combined list.
**Clear Recent Files** clears the list shown in that submenu.

For a custom dialog, build a control subtree and pass it to
`app.dialog(title, mut body)`. Register a default button with
`app.set_default_button(mut dialog, button)`. The target must be a button or
toolbutton in the dialog. Enter activates it only while visible and enabled.
A button callback can set
`dialog.dialog_result` and close the dialog. `app.modal_for` returns that
result when the dialog closes.

| Scope | Input blocked while the dialog is open |
| --- | --- |
| `app.modal_for(mut dialog, owner, scope: .window)` | The owner window. |
| `app.modal_for(mut dialog, owner, scope: .application)` | All windows with the owner's application ID, across virtual desktops. Other applications and desktop controls remain usable. |
| `app.modal_for(mut dialog, none, scope: .desktop)` | All windows and desktop controls, including virtual desktop switching. The Start button and its shortcuts remain usable. |
| `app.modal_for(mut dialog, none, scope: .screen)` | All windows and desktop controls, including the Start button and its shortcuts. |

Omit `scope` to use `.window` with an owner or `.screen` without one.
For an ownerless application-modal dialog, set its `application_id` when
calling `app.window` or `app.dialog`. Desktop and screen modals can also take
an owner so closing the owner closes the dialog.

## Settings and themes

**Start → Settings** opens a window you can leave open while using other apps
and switching desktops. Choosing Settings again brings the existing window forward.

Settings use **`~/vtk.ini`**, with a `[vtk]` section. Call
`app.settings_file(path)` before initialization to override the location.
Physical terminal initialization loads the settings when `app.desktop` is
enabled. Use `app.settings_load()!`, `app.settings_save()!`, or
`app.settings_reset()!` to manage them explicitly.

By default, the `[Start]` bar uses the bottom line. **Window bar at top**,
`app.bar_top`, or `bar_top = 1` in the INI file places it on the first line
and opens its menus downward.
Under **Desktop**, choose a solid color, a vertical gradient with two colors,
or a PNG or JPEG picture. The picture keeps its proportions and uses the
desktop color around the edges. Settings take effect immediately, **Save**
keeps them for future sessions, and **Reset** restores the defaults.
Under **Appearance**, **Window borders** offers **Double line**, **Single line**,
**No border**, **Thin Braille**, and **Side borders only**. Side borders only
keeps the title bar and vertical borders and gives the window one more row for
content. Set `window_border = sides` in the INI file to select it. With No border,
the window background fills the hidden edges. In ASCII mode, Thin Braille uses a
single ASCII line. **Gradient window titles** uses separate gradient colors for
active and inactive titles.
**macOS window buttons** places Close, the window menu (`[=]`), and Minimize
on the left, in that order. Set `app.macos_buttons` or
`macos_buttons = 1` in the INI file for the same layout.

Under **Icons**, choose **Compact**, **Outline**, or an installed icon pack.
Folders use the open-folder icon while they are open in Files. The
8×4 styles show artwork in **Files → View → Icons** and app About dialogs.
Start and the Files list and column views use one-character icons. Clear
**Fill icon backgrounds** to let the surface underneath show through the
artwork.

Two optional settings change large file icons in Files and on the desktop.
**Show picture thumbnails** loads JPEG and PNG previews in the background.
**Show extensions in file icons** puts an uppercase extension such as PNG
or XYZ inside a paper icon. Extensions must fit six printable ASCII columns.
If both are enabled, a loaded preview takes priority. Files without a usable
preview or extension keep their themed icons. **Save** keeps these choices.

To add a style, create a directory such as `~/.vtk/icons/my-style`. If you
use a custom settings path, put `.vtk/icons` next to that settings file.
Add `.vtkicon` files to the directory and reopen Settings to choose the style.
The directory name can contain lowercase ASCII letters, digits, hyphens,
and underscores. Missing files use the Outline file icons or the app's own
artwork.

| Example filename | Where it appears |
| --- | --- |
| `folder.8x4.vtkicon` | Folders in the Files icon view |
| `open_folder.8x4.vtkicon` | Folders already open in a Files window |
| `text.1x1.vtkicon` | Text files in Files list and column views |
| `app-calc.1x1.vtkicon` | Calc in Start |
| `app-calc.8x4.vtkicon` | Calc in its About dialog |

Files recognizes `folder`, `open_folder`, `file`, `text`, `image`, `audio`, `video`,
`archive`, `binary`, and `pdf`. App overrides use the executable name
without `vtk-` or `.exe`. Open a `.vtkicon` in Paint to edit it, or use
**File → New → ASCII icon (8x4)**. Use **Page Settings** for a 1×1 icon.
An icon file contains a single printable ASCII character or four rows of
ASCII art, with up to eight columns per row. Paint saves the visible glyphs
and applies changes to the active pack on the same desktop when you save.

### Files on the desktop

VTK shows the contents of `~/Desktop` behind its windows, using the same
icons as Files. To use a different directory, add this to `~/.vtk-desktop.ini`.

```ini
[desktop]
folder = ~/VTK Desktop
```

Drag items between the desktop and a Files window. Drop onto a folder to
move the item there, or hold Ctrl to copy it. Use **Copy to Desktop** from a
file's context menu to copy it to the desktop. Dropping an executable onto
the desktop or using **Add program link…** creates a symbolic link to the
binary. Double-click an icon to open it. A folder already shown in Files uses
the open-folder icon, and double-clicking it brings its window forward.
**Open Desktop Folder** opens the desktop directory in Files for renaming,
organizing, and removing files or links. On Windows, creating symbolic links
requires Developer Mode or the corresponding system privilege.

**Mouse wheel step** defaults to one row, or one column for horizontal
scrolling. VTK groups identical reports that arrive within 10 ms into a
single step. Change the step in **Start > Settings**, with `app.wheel_lines`
in code, or with `wheel_lines` in the `[vtk]` section of `~/vtk.ini`.

Settings persist theme colors, the desktop background, the bar position and clock,
shadows, inactive dimming, mouse cursor options, Vim mode, and move/resize
bindings. **ANSI** is the default theme and follows the terminal palette.
Choose **Borland** for the DOS Turbo Vision colors in fixed VGA RGB, including
the gray desktop and menus, blue windows, and green buttons.
[Borland Turbo Vision palette](https://github.com/keskival/turbo-pascal-experiments/blob/master/SOURCE/APP.PAS)
[IBM VGA color set](https://ardent-tool.com/video/IBM_VGA_XGA_Technical_Reference_Manual_May92.pdf#page=35)

Other presets include Light Borland, Dark, Light, Teal, Modern, Serial and
`wineight`. Selecting `wineight` enables title gradients and uses a
Windows 98-style RGB palette with a teal desktop, silver controls, white
fields, navy selections, and blue active titles. Inactive titles fade from
gray to silver.
`app.theme` can be edited directly. Window titlebars use `title`, `title_bg` and
`title_bg_end`. Dimmed inactive titles use `inactive_title`, `inactive_title_bg`
and `inactive_title_bg_end`. Gradients span the title and its window buttons.
Focused controls use the `focus_fg` and `focus_bg` pair. Borland, Dark and Modern
use RGB palettes for consistent colors across truecolor terminals.
`color_rgb` and `color_256` provide extended colors.
Serial uses basic ANSI colors and ASCII fallbacks when gradients are off.

## Virtual desktops

The appbar starts with **Start** and a slot for each configured virtual desktop.
The active slot shows its one-based desktop number, as in
`[Start] [1][_][_][_]`. Click a slot to switch. New windows open on the active
desktop. Each desktop has its own visible windows, input, window cycling,
window buttons, and remembered focus.

In **Start > Settings**, **Virtual desktops** has **-** and **+** buttons around a
block-style progress bar and a numeric count. It allows 1 through 4 desktops.
The count changes immediately. **Save** keeps it in `vtk.ini`, and **Reset**
returns to one. Reducing the count moves windows from removed desktops to the
last remaining desktop.

The window's `[=]` menu, also available from its appbar button, has a **Move to
desktop** submenu when multiple desktops exist. Moving a window leaves the
current desktop active. Raising an existing window on another desktop switches
to it. Owned modal dialogs follow their owner when the owner moves. Activating
a blocked window brings its modal dialog forward, switching to the dialog's
desktop if necessary. Desktop and screen modals prevent switching until dismissed.
Tiling, cascading and shared-edge resizing keep desktops independent.

### Split tiling

Open Manage, press **t** for Tiling mode, then **t** again to enable the
split layout on this desktop. New windows split the focused tile when there
is room. To open a window floating, pass `floating: true` to `app.window`.
Dialogs and pinned windows float. Tile layouts last for the current session.

| Key in Tiling mode | Action |
|---|---|
| h/j/k/l or arrows | Focus a neighbor. |
| s, then a direction | Split the tile and pick a window to put in the new slot. |
| x, then a direction | Swap with a neighbor. |
| r, then a direction | Select a shared divider. Arrows move it, Enter commits, and Escape restores it. |
| u | Float the active tile at its previous floating position. |
| t | Toggle tiling on this desktop. |

You can also drag a tiled window's shared frame edge. Minimize and fullscreen
retain the tile's slot, and closing a window fills its gap. If the terminal
gets too small for the layout, VTK shows one tile at a time. Cycle with F7/F8
or the Manage commands. The split layout returns when there is enough room.
The existing one-shot Tile and Cascade commands switch the desktop back to
floating windows. In code, use `app.set_tiling(true)` to enable split tiling.

```v
app.set_desktop_count(4)
app.switch_desktop(2)
app.move_window_to_desktop(mut window, 3)
```

`app.get_desktop_count()`, `app.get_active_desktop()` and `window.get_desktop_id()` expose the
current state. Use the methods above to change it so focus, menus and capture
are updated together. Desktop numbers are one-based. Invalid switch and move
requests return false. The default count is one.

## Desktop bar widgets

Register a widget on the App that owns the desktop. Use an ID made of ASCII
letters, digits, dots, hyphens, or underscores. A namespaced ID such as
`example.battery` keeps registrations distinct and makes the user's visibility
preference apply across sessions.

```v
app.register_bar_widget('example.battery', label: 'Battery', text: 'BAT 78%')!
app.set_bar_widget_text('example.battery', 'BAT 77%')
```

Widgets occupy the right side of the desktop bar in registration order,
starting at the right. If space is tight, the rightmost item can clip in ASCII
and items that cannot fit are skipped. Use an empty string to hide the display temporarily while keeping the registration and
its settings. Existing timers created with `app.every` can update the text.
Cancel any program-owned timers when unregistering a widget.

An optional `on_click` callback receives left, middle, and right mouse presses
with zero-based screen coordinates. It runs on the app's event loop when the
widget is visible and modal input allows it. Use `event.is_context_click()`
to open a menu on right-click or Ctrl+click. The desktop clock uses these
gestures for its calendar and clock format. The same gestures open launch and
settings commands on the desktop background and desktop-switching actions on
the numbered buttons.

`bar_widget_enabled(id)` returns
an optional boolean, and `set_bar_widget_enabled(id, enabled)` changes the
preference for a registered widget. `settings_save()` persists preferences
even when the widget is later unregistered. `app.fini()` clears registrations.

Open **Start → Settings → Bar widgets** to change which widgets are enabled.
Changes take effect immediately. **Save** keeps the choices across sessions,
and **Reset** restores each widget's default. Use `default_disabled: true` to opt in to a
widget. A widget with an `on_configure` callback also gets a **Configure...**
button, including while disabled. The callback receives the Settings window
as its dialog owner. Widget code manages its own configuration and saves any
widget-specific data.

```v
app.register_bar_widget('example.status',
    label: 'Status'
    on_configure: fn (owner &vtk.Ctl, mut app vtk.App) {
        if text := app.prompt_for(owner, 'Status', 'Bar text', 'Ready') {
            app.set_bar_widget_text('example.status', text)
        }
    }
)!
```

### Clock

`vtk.new_app()` registers the built-in clock as `vtk.clock`. Its Settings row
lets you enable it and choose 12- or 24-hour time. Save in Settings to keep
the format across sessions. Existing `bar_clock` preferences are migrated
when you load Settings.

Use `app.set_bar_widget_click('vtk.clock', handler)` to change what happens
when the clock is clicked. The desktop launcher opens the Clock app on a
left click. The widgets demo uses the same API to show a calendar.

## Window lifecycle

| Operation | Lifecycle contract |
|---|---|
| `app.close(mut window)` | Checks close vetoes for the window and owned modal dialogs, then releases their terminal processes and input capture. Retains the tree until the next event-loop step, which disposes closed windows automatically. |
| `app.destroy_ctl(mut control)` | Honors close vetoes for registered windows, then disposes children and context menus, calls each `destroy` callback once, and detaches the control. |
| `app.quit()` | Checks every window's veto before closing anything, including windows opened by close callbacks. Stops the event loop only when all approve. |
| `app.fini()` | Forces final disposal of registered windows without calling `closing`, cancels pending hooks and input, and restores the physical terminal. A recursive call during final disposal returns immediately. |

Use `window.on_closed` for work that belongs to a successful close. It runs
after all windows in the close operation have approved and their input has been
released. Forced disposal through `app.fini()` uses the `destroy` callback.

A veto prevents toolkit cleanup. Side effects performed by callbacks remain.
Destroy callbacks run after their children have been disposed. Disposed controls
cannot be reattached or raised. Use `destroy_ctl` to dispose of detached
controls directly. `run()`
always calls `fini()` after its loop. In a custom loop, a false result from
`step()` releases the physical terminal. Call `fini()` to dispose of the app.

`app.close(mut window)` accepts owned windows and returns false for invalid
targets or vetoed requests. Closing an already closed window owned by the app
succeeds. A recursive close returns false while the window's close callback is
running. A callback that transfers a window to another app aborts the old app's
close request.

The child tree determines resource lifetime. Disposal clears `link`, typed
callback context, and callbacks after `destroy` runs. Shared editor buffers
and V-managed widget handles remain safe to hold. `fini` also releases queued
callbacks, input, notifications and render storage. Window actions require
window handles. Modal requests reject invalid owners and ownership cycles.
