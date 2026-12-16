# Slides showcase

## Write a deck

[VTK Slides by example](agents.vtkslides) is a working format guide for agents
and authors. Read the file as plain Markdown to copy the examples. Open it in
Slides to see the result. The speaker notes explain the syntax and the last
slide is a hidden template you can reuse.

```sh
make build/slides
./build/slides examples/slides/agents.vtkslides
```

Both `.vtkslides` and `.md` use the same format. When copying the deck to a
different directory, update the relative paths to `../../vtk.jpg`.

## Explore a sample presentation

Open [Coastal Field Station](showcase.md) in VTK Slides.

```sh
make build/slides
./build/slides examples/slides/showcase.md
```

- **New slide** opens the layout gallery. **File → New deck from template** previews complete decks.
- Turn on **Notes** to read the speaker cues. **Ctrl-E** shows the editable Markdown and **Esc** returns to the slide.
- On **Recording the data** or **Markers and callouts**, click an object and drag it. Drag the diamond handle or use **Shift** with the arrow keys to resize. **Ctrl-Z** undoes the edit.
- On a chart slide, choose **Insert → Chart → Edit chart data** to change cells or add a series.
- Choose **Edit text**, select a phrase, and use **Format → Text color**. In source mode, try `<span style="color: #59adff">blue text</span>`. Colors carry through to the presentation and HTML export.
- Use **Slide → Background color** and **Format → Shape fill** to try new colors on the design slides.
- Right-click or Ctrl+click a shape or positioned image and choose **Delete object**. Use **Edit → Undo** to restore it.
- Choose **Slide → Hide slide** to skip the selected slide in presentations and HTML exports. Hidden slides stay editable in the filmstrip. Choose **Slide → Show slide** to include the slide again.
- While the deck editor is active, Slides checks for changes to its Markdown file on disk and asks whether to reload. **Keep editing** preserves your current edits.
- Press **F5** for the audience view or **Ctrl-F5** for presenter view. Use **P** to switch views, **B** to blank the screen, and **Esc** to exit.
- Choose **File → Export HTML** to share a single file with keyboard navigation and a landscape print layout.
