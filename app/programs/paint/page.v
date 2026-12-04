module paint

import strconv
import vtk

@[heap]
struct PageForm {
	fields []&vtk.Ctl
mut:
	error_label &vtk.Ctl @[required]
	result ?Page
}

fn close_form(mut c vtk.Ctl, mut app vtk.App) {
	mut window := c.owner_window() or { return }
	app.close(mut window)
}

fn accept_form(mut c vtk.Ctl, mut app vtk.App) {
	mut window := c.owner_window() or { return }
	window.dialog_result = 1
	app.close(mut window)
}

fn form_buttons(mut body vtk.Ctl, callback vtk.Callback) &vtk.Ctl {
	mut buttons := vtk.button_bar()
	mut apply := vtk.button('Apply')
	mut cancel := vtk.button('Cancel')
	apply.changed = callback
	cancel.changed = close_form
	buttons.add(mut apply)
	buttons.add(mut cancel)
	body.add(mut buttons)
	return apply
}

fn apply_page_form(mut c vtk.Ctl, mut app vtk.App) {
	mut form := c.context[PageForm]() or { return }
	mut values := [6]int{}
	for i, field in form.fields {
		values[i] = strconv.atoi(field.get_text().trim_space()) or {
			form.error_label.set_text('Enter a whole number in every field.')
			app.set_focus(field)
			return
		}
	}
	page := Page{values[0], values[1], values[2], values[3], values[4], values[5]}
	page.validate() or {
		form.error_label.set_text(err.msg())
		return
	}
	form.result = page
	close_form(mut c, mut app)
}

fn page_settings(drawing &Drawing, mut app vtk.App) ?Page {
	page := drawing.page
	mut body := vtk.box(true)
	mut grid := vtk.grid()
	mut fields := []&vtk.Ctl{cap: 6}
	for i, label in ['Width', 'Height', 'Top margin', 'Right margin', 'Bottom margin', 'Left margin'] {
		mut caption := vtk.label(label)
		caption.row = i
		grid.add(mut caption)
		value := [page.width, page.height, page.top, page.right, page.bottom, page.left][i]
		mut field := vtk.entry(value.str(), 10)
		field.col = 1
		field.row = i
		grid.add(mut field)
		fields << field
	}
	body.add(mut grid)
	mut error_label := vtk.label('')
	error_label.min_w = 39
	body.add(mut error_label)
	mut apply := form_buttons(mut body, apply_page_form)
	form := &PageForm{fields: fields, error_label: error_label}
	apply.set_context(form)
	mut window := app.dialog('Page settings (cells)', mut body)
	app.set_default_button(mut window, apply)
	app.set_focus(fields[0])
	app.modal_for(mut window, drawing.window)
	app.destroy_ctl(mut window)
	return form.result
}
