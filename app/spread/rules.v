module spread

import math
import strconv
import vtk

struct CellRegion {
	rows []int
	columns []int
}

fn (region &CellRegion) contains(row int, column int) bool {
	return row in region.rows && column in region.columns
}

fn (region CellRegion) shifted(index int, column bool) CellRegion {
	return if column {
		CellRegion{...region, columns: region.columns.map(it + int(it >= index))}
	} else {
		CellRegion{...region, rows: region.rows.map(it + int(it >= index))}
	}
}

struct DropdownRule {
	region CellRegion
	choices []string
}

enum RuleCondition {
	clear
	greater
	less
	contains
	equals
	blank
}

struct ConditionalRule {
	region CellRegion
	condition RuleCondition
	number f64
	text string
	color int
}

struct CellRules {
	dropdowns []DropdownRule
	conditions []ConditionalRule
}

fn (current &SheetView) selected_region() !CellRegion {
	grid := current.grid
	range := grid.table_selection()
	if range.x < 0 { return error('Select a cell or range first') }
	return CellRegion{
		rows: []int{len: range.y2 - range.y + 1, init: grid.table_row_at(range.y + index)}
		columns: []int{len: range.x2 - range.x + 1, init: grid.table_column_at(range.x + index)}
	}
}

fn (sheet &Sheet) dropdown(row int, column int) []string {
	for i := sheet.data.rules.dropdowns.len - 1; i >= 0; i-- {
		rule := sheet.data.rules.dropdowns[i]
		if rule.region.contains(row, column) { return rule.choices }
	}
	return []string{}
}

fn (sheet &Sheet) validate_choices(edits []vtk.TableCellEdit) ! {
	if sheet.data.rules.dropdowns.len == 0 { return }
	for edit in edits {
		if edit.value == '' || sheet.raw(edit.row, edit.column) == edit.value { continue }
		choices := sheet.dropdown(edit.row, edit.column)
		if choices.len > 0 && edit.value !in choices {
			return error('${address(edit.row, edit.column)} requires a dropdown value')
		}
	}
}

fn (mut sheet Sheet) conditional_color(row int, column int) ?int {
	for i := sheet.data.rules.conditions.len - 1; i >= 0; i-- {
		rule := sheet.data.rules.conditions[i]
		if !rule.region.contains(row, column) { continue }
		raw := sheet.raw(row, column)
		match rule.condition {
			.clear { return none }
			.blank { if raw.trim_space() == '' { return rule.color } }
			.contains { if sheet.display(row, column).to_lower().contains(rule.text) { return rule.color } }
			.equals { if sheet.display(row, column).to_lower() == rule.text { return rule.color } }
			.greater, .less {
				if raw.trim_space() == '' { continue }
				mut visiting := map[string]bool{}
				value := sheet.number(row, column, mut visiting) or { continue }
				if (rule.condition == .greater && value > rule.number)
					|| (rule.condition == .less && value < rule.number) { return rule.color }
			}
		}
	}
	return none
}

fn (mut current SheetView) choose_cell_value(mut app vtk.App) ! {
	row, column := current.grid.get_value(), current.grid.table_selected_column()
	if row < 0 || column < 0 { return error('Select a cell first') }
	choices := current.sheet.dropdown(row, column)
	if choices.len == 0 { return error('The active cell has no dropdown') }
	selected := app.list_choice_for(current.view.window, address(row, column), choices,
		vtk.clamp(choices.index(current.sheet.raw(row, column)), 0, choices.len - 1))
	if selected < 0 || selected >= choices.len { return }
	current.grid.table_apply([vtk.TableCellEdit{row: row, column: column, value: choices[selected]}])!
}

fn choose_dropdown_at_cell(mut c vtk.Ctl, mut app vtk.App) {
	mut current := c.context[SheetView]() or { return }
	current.choose_cell_value(mut app) or { app.notify(err.msg(), 3000) }
}

fn (mut current SheetView) set_dropdown(region CellRegion, choices []string) {
	before := current.sheet.data.rules
	mut dropdowns := before.dropdowns.clone()
	dropdowns << DropdownRule{region: region, choices: choices}
	current.sheet.record_rules(CellRules{...before, dropdowns: dropdowns})
}

fn (mut current SheetView) edit_dropdown(action SheetAction, mut app vtk.App) ! {
	region := current.selected_region()!
	if action == .clear_dropdown {
		current.set_dropdown(region, [])
		return
	}
	text := app.prompt_for(current.view.window, 'Cell dropdown', 'Choices separated by commas', '') or { return }
	rows := vtk.parse_table_data(text, `,`)!
	if rows.len != 1 { return error('Enter choices on one line') }
	mut choices := []string{}
	for item in rows[0] {
		choice := item.trim_space()
		if choice != '' && choice !in choices { choices << choice }
	}
	if choices.len == 0 { return error('Enter at least one choice') }
	current.set_dropdown(region, choices)
}

fn (mut current SheetView) edit_conditional(action SheetAction, mut app vtk.App) ! {
	region := current.selected_region()!
	mut rule := ConditionalRule{region: region}
	if action != .clear_conditions {
		items := ['Greater than', 'Less than', 'Text contains', 'Text equals', 'Is blank']
		choice := app.list_choice_for(current.view.window, 'Conditional format', items, 0)
		if choice < 0 { return }
		condition := RuleCondition.from(choice + 1)!
		mut number := f64(0)
		mut text := ''
		if condition != .blank {
			text = app.prompt_for(current.view.window, items[choice], 'Compare with', '') or { return }
			if condition in [.greater, .less] {
				number = strconv.atof64(text.trim_space()) or { return error('Enter a number') }
				if math.is_nan(number) || math.is_inf(number, 0) { return error('Enter a finite number') }
			}
		}
		color := app.color_pick(current.view.window, 'Matching cell background', 0x376a52) or { return }
		rule = ConditionalRule{region: region, condition: condition, number: number, text: text.to_lower(), color: 0x1000000 | color}
	}
	before := current.sheet.data.rules
	mut conditions := before.conditions.clone()
	conditions << rule
	current.sheet.record_rules(CellRules{...before, conditions: conditions})
}

fn (mut sheet Sheet) record_rules(rules CellRules) {
	sheet.record_batch(EditBatch{sheet: &sheet, rules: RulesHistory{before: sheet.data.rules, after: rules}})
}
