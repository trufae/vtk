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
- Select a positioned image and use **Format → Image rendering** to choose color half-blocks, grayscale, Braille, or ASCII. Use **Format → Image layer** to place it behind slide content, in source order, or in front. Both commands are also in the image's context menu.
- Right-click or Ctrl+click a shape or positioned image and choose **Delete object**. Use **Edit → Undo** to restore it.
- Choose **Slide → Hide slide** to skip the selected slide in presentations and HTML exports. Hidden slides stay editable in the filmstrip. Choose **Slide → Show slide** to include the slide again.
- While the deck editor is active, Slides checks for changes to its Markdown file on disk and asks whether to reload. **Keep editing** preserves your current edits.
- Press **F5** for the audience view or **Ctrl-F5** for presenter view. Use **P** to switch views, **B** to blank the screen, and **Esc** to exit.
- Choose **File → Export HTML** to share a single file with keyboard navigation and a landscape print layout.

## Format slide titles

Write a slide title as a level-one heading, such as `# Mixed Case`. Slides uses
a built-in block font for titles by default. Choose **Format → Title font** to
set the current slide to **Block**, **Compact block**, or **Plain**. The font
preserves letter case and inline text colors. Block titles use the compact
glyphs in narrower views and fall back to regular text when space or character
coverage requires it.

The choice is saved in the deck. To set it in Markdown, add
`<!-- vtk:title-font compact -->` or `<!-- vtk:title-font plain -->` at the
start of the slide, alongside any background setting.

## Set image options in Markdown

````markdown
![Caption](photo.png) {mode=braille}

```slide
image 52 21 46 70 ![Caption](photo.png) {mode=braille layer=front}
```
````

The coordinates and size are percentages of the slide. Positioned images fit
within those bounds while preserving their aspect ratio.

The default mode is `blocks` (color half-blocks). Other modes are `blocks_gray`,
`braille`, `braille_foreground`, `braille_mono`, `ascii`, `ascii_color`, and
`ascii_background`. Positioned images can use `layer=back` to go behind text
and shapes, `layer=front` to go above them, or the default `layer=normal` to
follow source order. Images on the same layer follow source order.
