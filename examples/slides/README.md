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
- Select an image and choose **Format → Image rendering** or **Image layer**. Try different rendering modes and layers in the same dialog. Each selection previews on the slide. **OK** keeps all changes as one edit. **Cancel** or **Esc** restores the original image. Both commands are also in the image's context menu.
- Right-click or Ctrl+click a shape or image and choose **Delete object**. Use **Edit → Undo** to restore it.
- Choose **Slide → Hide slide** to skip the selected slide in presentations and HTML exports. Hidden slides stay editable in the filmstrip. Choose **Slide → Show slide** to include the slide again.
- While the deck editor is active, Slides checks for changes to its Markdown file on disk and asks whether to reload. **Keep editing** preserves your current edits.
- Press **F5** for the audience view or **Ctrl-F5** for presenter view. Use **P** to switch views, **B** to blank the screen, and **Esc** to exit.
- Choose **File → Settings → Cube** to rotate between slides in audience view. Press **→** to turn to the next face and **←** to turn back.
- Choose **File → Export HTML** to share a single file with keyboard navigation and a landscape print layout.

## Format slide titles

Write a slide title as a level-one heading, such as `# Mixed Case`. Choose
**Format → Title font** to set the font for the current slide. The first two
slides in [Coastal Field Station](showcase.md) show Arcade and Pixel.

| Font | Height | Appearance | Markdown setting |
| --- | --- | --- | --- |
| Block | 3 rows | Default block letters | Omit the setting |
| Compact block | 3 rows | Narrow block letters | `compact` |
| Plain | 1 row | Bold text | `plain` |
| Pixel | 4 rows | Thin strokes and open curves | `pixel` |
| Arcade | 5 rows | Heavy strokes and angled corners | `arcade` |

Slides saves the choice with the deck. To set it by hand, put a comment such
as `<!-- vtk:title-font arcade -->` at the start of the slide, alongside any
background setting.

Titles keep their selected font size as you edit or resize the window.
Long titles wrap, so leave enough space for the extra rows. Letter case
and inline colors are preserved across lines.

To keep titles on one line, turn on **File → Settings → Auto-fit titles to
one line**. Slides then tries narrower letters, smaller fonts and finally
plain text. This preference is saved locally. ASCII mode and titles with
unsupported characters always use plain text.

## Set image options in Markdown

Click an image and choose **Edit text** to jump to its path. **Ctrl-E**
shows the raw Markdown for the entire slide. In either editor, place the
caret on an image line and choose **Format → Image rendering** to preview
changes on the slide. Closing the dialog returns you to the editor.

An image on its own Markdown line follows the surrounding text. Changing
its rendering mode keeps it there. Dragging, resizing with the diamond
handle, or changing the layer moves the link into a positioned `slide`
block. **Ctrl-Z** restores the original Markdown.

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
