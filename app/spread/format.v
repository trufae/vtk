module spread

import math
import time
import vtk

enum CellFormat {
	general
	currency
	percent
	date
}

fn background_style(color int, base vtk.TableCellStyle) vtk.TableCellStyle {
	brightness := (((color >> 16) & 255) * 299 + ((color >> 8) & 255) * 587 + (color & 255) * 114) / 1000
	return vtk.TableCellStyle{...base, bg: color, fg: if brightness > 140 { vtk.black } else { vtk.white }}
}

fn (mut sheet Sheet) formatted(row int, column int) string {
	format := sheet.data.formats[address(row, column)]
	if format == .general || sheet.raw(row, column).trim_space() == '' { return sheet.display(row, column) }
	mut visiting := map[string]bool{}
	value := sheet.number(row, column, mut visiting) or { return sheet.display(row, column) }
	if math.is_nan(value) || math.is_inf(value, 0) { return sheet.display(row, column) }
	return match format {
		.currency {
			if value < 0 { '-$${math.abs(value):.2f}' } else { '$${value:.2f}' }
		}
		.percent { '${value * 100:.2f}%' }
		.date { if value >= 1 && value <= 2958465 { time.unix((i64(value) - 25569) * 86400).custom_format('YYYY-MM-DD') } else { sheet.display(row, column) } }
		.general { sheet.display(row, column) }
	}
}

fn (mut current SheetView) set_number_format(format CellFormat) {
	range := current.grid.table_selection()
	if range.x < 0 { return }
	mut changes := []Change{}
	for y in range.y .. range.y2 + 1 {
		row := current.grid.table_row_at(y)
		for x in range.x .. range.x2 + 1 {
			column := current.grid.table_column_at(x)
			before := current.sheet.data.formats[address(row, column)]
			if before == format { continue }
			changes << Change{row: row, column: column, format: format, before_format: before}
		}
	}
	current.sheet.record(changes)
	current.grid.invalidate()
}
