# V idioms in VTK

## Use fields for stored data

Use direct field access when callers can use the stored value as-is. `pub:`
works for immutable fields such as `ctl.kind`. `pub mut:` works for values
callers can freely change, such as the coordinates in a `Rect`. Use a method
when a write needs validation, redraw, or callback delivery.
[V structs][v-structs] · [VTK types](lib/core.v)

V2 introduced `pub module_mut:` for fields that everyone can read and only the
declaring module can write. The installed compiler (`0.5.2 bd8add2`) accepted
an external assignment in a two-module check. VTK uses private fields and
accessors. Before adopting the syntax, verify that an external module can
read the field and that a direct write fails on supported compilers, including
the compiler used for the C SDK. [Upstream implementation][v-module-mut]

## Use methods when access has behavior

Use noun methods for reads that select or derive a value. `Ctl.text()` reads a
label's caption or an editor's shared buffer. `Edit.text()` reads the buffer
directly. Both see text edits from another view immediately.
[Control text](lib/core.v) · [Editor buffer](lib/editor.v)

Keep `set_text()` for loading text. It resets editor undo history and schedules
a redraw when needed. Use `replace_range()` or `replace_selection()` for
undoable edits. [Editor operations](doc/editors.md)

Use `markdown_mode()` to read the current presentation and
`set_markdown_mode(mode)` to change it. `is_readonly()` accounts for both the
presentation and the caller's independent `readonly` lock.
[Markdown modes](doc/editors.md#markdown-modes-and-layout)

## Keep the C boundary small

Keep app, control, and screen handles opaque in C. Plain value types such as
`vtk_rect` expose fields directly. Use typed callbacks with `void *userdata`
and caller-provided buffers for text reads. The bindings translate those
contracts to V callbacks and strings. [C header](include/vtk.h) ·
[C text binding](bindings/c/vtk_c.v)

`@[export]` names a C symbol. The public header specifies its signature,
ownership, and lifetime. Keep exported entry points in `bindings/c/`, which
the Windows build scans to generate its export list. Run `make test-sdk-api`
to verify external V field visibility and compare C record layouts and enum
values with the bindings. `make test-lib` also runs the C and V clients.
[Windows exports](Makefile) · [V exports][v-exports]

[v-structs]: https://docs.vlang.io/structs.html#access-modifiers
[v-module-mut]: https://github.com/vlang/v/pull/27268
[v-exports]: https://docs.vlang.io/v-and-c.html#export-to-shared-library
