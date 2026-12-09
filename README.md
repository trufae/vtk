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

Run `make lib` to build a shared library for C and V programs. See the
[C API guide](doc/c-api.md).

## Run the desktop

```sh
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

[Documentation](doc/README.md) · [Contributing](doc/contributing.md) · [License](COPYING)
