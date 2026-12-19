# VTK — Vorland TermKit

**Retro desktop apps, right in your terminal.**

Build windowed terminal apps in V with Borland-style widgets, mouse and keyboard
input, and a built-in desktop. Open an editor, chart spreadsheet data, or run
a shell alongside your own tools.

![VTK desktop with overlapping terminal windows and widgets](vtk.jpg)

## Install

We recommend [building V from Git](https://github.com/vlang/v#installing-v-from-source).
With `v` on your PATH and a C toolchain installed, add VTK to your project.

```sh
v install https://github.com/trufae/vtk
```

Use `import vtk` and follow the [first-app guide](doc/getting-started.md#your-first-app).

Run `make lib` to build the shared library, `make test-lib` to test it and
`make install-lib PREFIX="$HOME/.local"` to install just the [C API](doc/c-api.md).
The build uses VIT from `vit/`, `../vit/` or the V module path. If missing, Make
clones it into `build/deps/vit`. Set `VIT_DIR=/path/to/vit` for an offline build.
The resulting library needs no separate VIT installation.

## Run the desktop

```sh
git clone https://github.com/trufae/vit
git clone https://github.com/trufae/vtk
cd vtk
v run app/desktop.v
```

Open **Start → Programs** to browse the bundled apps by category or open Terminal.
Choose **Start → Run...** to enter a command. For a tour of the toolkit, run
`v run examples/widgets.v`.

Open **Start → Programs → Utilities → Manpages** to browse the installed manual
pages. You can also launch it directly with `v run app/manpages.v 'ls(1)'`.
Search by page name, optionally filter by manual section, and select a result.
Use **On this page** to jump to a heading.

Open **Start → Programs → Graphics → Pictures** or double-click a JPEG or PNG
in Files or on the desktop. Run `v run app/pics.v vtk.jpg` to try it from this
checkout. The installed command is `vtk-pics` and accepts a file or folder.
Click a thumbnail or use **H/L** to browse the folder. Use **+** and **−** to
zoom, **[** and **]** to rotate, and **Render** to choose a VIT mode.
See the [Pictures shortcuts](doc/getting-started.md#pictures)
for panning, rendering modes, and file operations.

Open **Start → Programs → Multimedia → Music** to play local audio files, or
run `v run app/music.v /path/to/track.flac`. Pass several files or a local M3U
or M3U8 playlist to queue tracks. Music uses `ffplay` from your PATH.
Double-click a supported audio file or playlist in Files or on the VTK desktop
to open it in Music and start playback.
Choose **File → Open…** or press **Ctrl+O** to add and play a file. Use
**File type** to browse audio files, playlists, or all files. The
**Playlist** panel lets you add, remove, play, and save tracks. Turn on
**Shuffle** to play the queue in random order. The **EQ** panel has ten
frequency bands, an enable toggle, and a flat reset. **Ctrl+Left/Right** skips
tracks. Use **Space** or **Enter** on a focused transport button.
Playback resumes from the current position when you change volume or EQ,
which can cause a brief gap.

[Documentation](doc/README.md) · [Contributing](doc/contributing.md) · [License](COPYING)
