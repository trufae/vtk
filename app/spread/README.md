# VTK Sheets

A spreadsheet example built on the callback-backed table API. Run it from the
VTK checkout:

```sh
make build/spreadsheet
./build/spreadsheet
./build/spreadsheet budget.vtksheet
./build/spreadsheet --chart
v -d vtk_snapshot -o build/spreadsheet-preview run app/spread.v --chart
```

The app opens a blank workbook. Choose Help → Open example workbook for Budget
and Notes sheets with working formulas. New sheets start at 40 rows × 12 columns.
CSV imports grow to fit, up to 1000 rows
and 100 columns. The formula bar shows the active cell's original text; the grid
shows its calculated value. Enter an address such as `B2` or `A1:D4` in the
address box to navigate. F2, Enter, or double-click edits the cell in place, and typing replaces
its content. Enter and Tab commit and move. Escape cancels. Use **[+]** beside
the sheet tabs to add a sheet.

Use the View menu to change selection mode. Drag or Shift-click / Shift-arrows to extend a selection;
Ctrl-A selects all. Ctrl-arrow jumps across a run of populated or empty cells.
Tab / Shift-Tab moves between cells; F6 leaves the grid for
the toolbar. Ctrl-C copies values as TSV for other apps. Within VTK Sheets,
Ctrl-V preserves formulas and adjusts relative references. Ctrl-Shift-V pastes
values. Ctrl-D and Ctrl-R fill down and right. Paste applies one validated edit
batch and grows the sheet as needed. Delete clears the selection. Ctrl-F finds
and replaces case-sensitive raw cell text and formulas. The Insert menu adds a
row above or a column to the left of the active cell and updates references.
The Format menu applies backgrounds, currency, percentages or dates to a range.
Date format displays numeric dates using spreadsheet serial days and ISO dates.
Ctrl-Z / Ctrl-Y undo and redo edits, formatting, and insertions across the workbook.
Use Data → Add cell dropdown to limit a selection to a list of choices. Click
the cell's arrow or press Alt-Down to select a value. Format → Conditional format
applies a background when a value meets a numeric, text, or blank-cell condition.

Select a cell range and click **Chart** (also in the Data menu) to plot it as
grouped columns, horizontal bars or connected lines. For a block with several
columns, the first selected column supplies category labels and the remaining
columns supply series. A single column uses cell addresses as categories. A
first row of text headings supplies series names. For example,
select A1:D4 in Budget to chart Quantity, Unit cost and calculated Total by item.
Blank, text and error cells become gaps rather than zero values. Charts follow
the current row/column view order and keep the formulas' full numeric precision.

The chart dialog lets you change its type, chart title, X/Y axis titles, value
minimum/maximum and each series' RGB color. Press Apply (or Enter in a field) to
update titles and bounds. Blank bounds use automatic scaling, including zero;
switching to bars swaps the category and value axes. Escape closes the chart.
Charts use the selected cells as a live source range and update as their values
change. Change the range in the chart settings. On a wide terminal the editor
opens next to the grid. On a narrow terminal it opens in a focused chart view.
Use Data → Open chart to return to a chart saved in the workbook. `--chart`
opens a chart of the first four rows and columns on startup. Build with
`-d vtk_snapshot` for a headless chart preview.

Ctrl-click a column header cycles ascending, descending and source order. The
Data menu sorts the active column within a selected range or across the sheet
and filters by text in the active column. The first row is treated as a heading
by default. Use View to change that setting, freeze rows or save a named view.
Drag headers to reorder columns; drag their
right boundaries to resize, or double-click a boundary to fit its contents.
Alt-drag a row number to reorder rows. Drag sheet tabs to reorder the workbook.
In Columns mode, ordinary header dragging selects columns; Alt-drag still moves
them. Row numbers and the formula bar always identify the original source cell.

Formulas support arithmetic (`+ - * /`), parentheses, unary signs, decimal and
exponential numbers, A1 references, and `SUM`, `AVERAGE` (also `AVG`), `MIN`,
`MAX`, and `COUNT` with
comma-separated expressions or ranges, for example `=SUM(D2:D8)*1.2`.
Ranges ignore blank and text cells. Errors such as division by zero, invalid
references and cycles appear in the grid. Calculations keep full floating-point
precision; the grid displays six decimal places. Use `Notes!A1` or
`'January budget'!A1` to reference another sheet. Prefix a column or row with
`$` to keep it fixed when pasting or filling a formula. While typing a function
in the formula bar, F4 inserts the first suggested function.

Sorting, filtering, and manual row and column movement change the **view**.
Cell addresses and formula references remain tied to the source data. Column
widths, sort and filter settings, frozen rows, and named views are saved in the
`.vtksheet` workbook along with tab order, cell values, formulas, and formatting.
Manual row and column moves apply to the current session.
The File menu imports CSV as a new sheet and exports the current sheet's raw
values/formulas in source order. Ctrl-S saves, Ctrl-Shift-S saves as, Ctrl-O opens,
Ctrl-N creates a workbook, Ctrl-Shift-N adds a sheet, F3 finds commands,
and Ctrl-Q quits with an unsaved-change check.

Unsaved edits are periodically checkpointed locally. After an interrupted
session, File → Recover workbook opens a checkpoint as a new, unsaved workbook.
Use Save to keep the restored work and File → Remove recovery copy to remove
older checkpoints.

The model, formulas and UI are separate files. The UI uses `table.edit` for atomic
batches, `table.edit_value` for raw text, `table.compare` for precise numeric
sorting, `table.cell_style` for calculated/header/custom colors, and the public
selection and view/source coordinate methods. It does not access private widget
fields. See the [table API](../../doc/tables.md) and [chart API](../../doc/charts.md).
