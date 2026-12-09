module slides

import vtk

struct DeckTemplate {
	name string
	slides []Slide
}

fn layout_templates() []DeckTemplate {
	return [
		DeckTemplate{'Title', [Slide{body: '# Presentation title\n\nA short subtitle\n\nYour name · Date'}]},
		DeckTemplate{'Title + bullets', [Slide{body: '# Topic\n\n- First point\n- Second point\n- Third point'}]},
		DeckTemplate{'Two columns', [Slide{body: '# Compare two ideas\n\n```columns\n## First idea\n- Key point\n---\n## Second idea\n- Key point\n```'}]},
		DeckTemplate{'Section', [Slide{body: '# Section\n\nIntroduce what comes next.'}]},
		DeckTemplate{'Quote', [Slide{body: '# A different perspective\n\n> Add a memorable quote here.\n\n— Author'}]},
		DeckTemplate{'Image', [Slide{body: '# Image\n\n![Add an image](image.png)'}]},
		DeckTemplate{'Chart', [Slide{body: '# Quarterly results\n\n```chart columns|Results\n|Q1|Q2|Q3|Q4\nActual|12|18|15|24\nPlan|10|14|18|20\n```'}]},
		DeckTemplate{'Blank', [Slide{}]},
	]
}

fn template_slide(body string, color int) Slide {
	return Slide{body: with_background(body, color)}
}

fn deck_templates() []DeckTemplate {
	paper := vtk.color_rgb(248, 245, 237)
	ocean := vtk.color_rgb(16, 44, 60)
	plum := vtk.color_rgb(50, 31, 56)
	return [
		DeckTemplate{'Project brief', [
			template_slide('# Project brief\n\nProject name · Team\n\nWhat are we trying to change?', ocean),
			template_slide('# Goals and scope\n\n```columns\n## Goals\n- Outcome\n- Measure\n---\n## Scope\n- Deliverable\n- Deadline\n```', paper),
			template_slide('# Next steps\n\n1. Confirm the scope\n2. Assign owners\n3. Set a review date', ocean),
		]},
		DeckTemplate{'Quarterly review', [
			template_slide('# Quarterly review\n\nWhat changed and what we learned', plum),
			template_slide('# Results\n\n```chart bars|Actual vs plan\n|Apr|May|Jun\nActual|12|19|24\nPlan|10|15|20\n```', paper),
			template_slide('# Decisions\n\n- What to continue\n- What to change\n- What to measure next', plum),
		]},
		DeckTemplate{'Technical talk', [
			template_slide('# Technical talk\n\nOne problem, one idea', ocean),
			template_slide('# Example\n\n```text\ninput → transform → result\n```\n\nWalk the audience through a concrete case.', ocean),
			template_slide('# Takeaways\n\n- Summarize the idea\n- Discuss the trade-offs\n- Share a way to try it', paper),
		]},
	]
}

@[heap]
struct TemplateGallery {
	options []DeckTemplate
mut:
	picked int
	page   int
	cache  ImageCache
}

fn template_gallery(owner &vtk.Ctl, title string, options []DeckTemplate, mut app vtk.App) ?DeckTemplate {
	if options.len == 0 { return none }
	gallery := &TemplateGallery{options: options}
	mut body := vtk.box(true)
	mut panes := vtk.box(false)
	mut choices := vtk.radio()
	for option in options { choices.add_item(option.name) }
	choices.set_value(0)
	choices.set_context(gallery)
	choices.changed = gallery_changed
	panes.add(mut choices)
	mut preview := vtk.canvas(40, 11, paint_template_preview)
	preview.set_context(gallery)
	panes.add(mut preview)
	body.add(mut panes)
	mut row := vtk.button_bar()
	if options.any(it.slides.len > 1) {
		for delta in [-1, 1] {
			mut button := vtk.button(if delta < 0 { 'Previous slide' } else { 'Next slide' })
			button.data = delta
			button.set_context(gallery)
			button.changed = gallery_page
			row.add(mut button)
		}
	}
	mut use := vtk.button('Use template')
	use.changed = gallery_accept
	row.add(mut use)
	mut cancel := vtk.button('Cancel')
	cancel.changed = gallery_cancel
	row.add(mut cancel)
	body.add(mut row)
	mut window := app.dialog(title, mut body)
	app.set_default_button(mut window, use)
	app.set_focus(choices)
	result := app.modal_for(mut window, owner)
	app.destroy_ctl(mut window)
	if result != 1 { return none }
	return options[gallery.picked]
}

fn gallery_changed(mut c vtk.Ctl, mut app vtk.App) {
	mut gallery := c.context[TemplateGallery]() or { return }
	gallery.picked = vtk.clamp(c.get_value(), 0, gallery.options.len - 1)
	gallery.page = 0
	app.invalidate()
}

fn gallery_page(mut c vtk.Ctl, mut app vtk.App) {
	mut gallery := c.context[TemplateGallery]() or { return }
	gallery.page = vtk.clamp(gallery.page + int(c.data), 0, gallery.options[gallery.picked].slides.len - 1)
	app.invalidate()
}

fn gallery_accept(mut c vtk.Ctl, mut app vtk.App) {
	mut window := c.owner_window() or { return }
	window.dialog_result = 1
	app.close(mut window)
}

fn gallery_cancel(mut c vtk.Ctl, mut app vtk.App) {
	mut window := c.owner_window() or { return }
	app.close(mut window)
}

fn paint_template_preview(mut c vtk.Ctl, mut screen vtk.Screen) {
	gallery := c.context[TemplateGallery]() or { return }
	template := gallery.options[gallery.picked]
	slide := template.slides[gallery.page]
	draw_slide(mut screen, fit_slide(c.content_rect()), slide.body, SlidePaint{
		presentation: true
		cache: &gallery.cache
		page: gallery.page + 1
		pages: template.slides.len
	})
}

fn (mut deck Deck) new_slide_dialog(mut app vtk.App) {
	template := template_gallery(deck.window, 'New slide layout', layout_templates(), mut app) or { return }
	deck.insert_slide(template.slides[0].body, '', deck.current + 1, mut app)
}

fn (mut deck Deck) new_template_deck(mut app vtk.App) {
	template := template_gallery(deck.window, 'New deck from template', deck_templates(), mut app) or { return }
	open_deck_window(mut app, '', template.slides)
}
