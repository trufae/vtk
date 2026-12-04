module files

import os
import vtk

fn go_to_favorite(mut item vtk.Ctl, mut app vtk.App) {
	mut pane := pane_from(item) or { return }
	favorite := pane.shared.favorites[item.data]
	if pane.navigate(favorite.expanded_path(), true) { app.set_focus(pane.canvas) }
}

fn (mut shared Shared) show_favorites(favorites []vtk.FileFavorite, mut app vtk.App) {
	shared.favorites = favorites
	for pane in shared.panes {
		mut menu := pane.favorites_menu or { continue }
		for mut item in menu.children() { app.destroy_ctl(mut item) }
		menu_item(mut menu, pane, 'Add Current Folder...', .add_favorite)
		menu_item(mut menu, pane, 'Manage Favorites...', .manage_favorites)
		if favorites.len > 0 { menu.menu_separator() }
		for i, favorite in favorites {
			mut item := menu.menu_item(favorite.name, go_to_favorite)
			item.set_context(pane)
			item.data = i64(i)
		}
	}
}

fn (mut shared Shared) reload_favorites(mut app vtk.App) {
	favorites := vtk.load_file_favorites(shared.favorites_path) or {
		app.notify(err.msg(), 3500)
		shared.favorites
	}
	shared.show_favorites(favorites, mut app)
}

fn (mut shared Shared) save_favorites(original []vtk.FileFavorite, favorites []vtk.FileFavorite, mut app vtk.App) ! {
	current := vtk.load_file_favorites(shared.favorites_path)!
	if current != original {
		shared.show_favorites(current, mut app)
		return error('Favorites changed on disk. Reopen the favorites menu and try again.')
	}
	vtk.save_file_favorites(shared.favorites_path, favorites)!
	shared.show_favorites(favorites, mut app)
}

fn (mut pane Pane) add_favorite(mut app vtk.App) {
	original := vtk.load_file_favorites(pane.shared.favorites_path) or {
		app.notify(err.msg(), 3500)
		return
	}
	path := pane.path
	if original.any(os.real_path(it.expanded_path()) == path) {
		app.notify('This folder is already in Favorites.', 2500)
		return
	}
	base := os.base(path).replace('=', '-').trim_space()
	suggested := if base == os.path_separator || base == '' {
		'Folder'
	} else if base[0] in [`[`, `#`, `;`] {
		'Folder ' + base
	} else {
		base
	}
	name := app.prompt_for(pane.win, 'Add Current Folder', path, suggested) or { return }
	mut favorites := original.clone()
	favorites << vtk.FileFavorite{name: name.trim_space(), path: path}
	pane.shared.save_favorites(original, favorites, mut app) or { app.notify(err.msg(), 3500) }
}

@[heap]
struct FavoritesForm {
	shared   &Shared @[required]
	original []vtk.FileFavorite
mut:
	favorites []vtk.FileFavorite
	list      &vtk.Ctl @[required]
	name      &vtk.Ctl @[required]
	path      &vtk.Ctl @[required]
}

fn favorite_label(favorite vtk.FileFavorite) string {
	return if favorite.name == '' { '(New favorite)' } else { favorite.name }
}

fn (mut form FavoritesForm) select(node ?&vtk.Ctl) {
	favorite := if item := node { form.favorites[item.data] } else { vtk.FileFavorite{} }
	form.name.disabled = node == none
	form.path.disabled = node == none
	form.name.set_text(favorite.name)
	form.path.set_text(favorite.path)
	form.name.cursor = form.name.get_text().len
	form.path.cursor = form.path.get_text().len
}

fn (mut form FavoritesForm) fill(selected int) {
	form.list.clear()
	form.list.top = 0
	mut selection := ?&vtk.Ctl(none)
	for i, favorite in form.favorites {
		mut node := form.list.tree_add(none, favorite_label(favorite)) or { continue }
		node.data = i64(i)
		if i == selected { selection = node }
	}
	form.list.tree_select(selection)
	form.select(selection)
}

fn favorite_selected(mut c vtk.Ctl, mut _ vtk.App) {
	mut form := c.context[FavoritesForm]() or { return }
	form.select(c.tree_selection())
}

fn favorite_edited(mut c vtk.Ctl, mut _ vtk.App) {
	mut form := c.context[FavoritesForm]() or { return }
	mut node := form.list.tree_selection() or { return }
	favorite := vtk.FileFavorite{name: form.name.get_text().trim_space(), path: form.path.get_text()}
	form.favorites[node.data] = favorite
	node.set_text(favorite_label(favorite))
}

fn favorite_add(mut c vtk.Ctl, mut app vtk.App) {
	mut form := c.context[FavoritesForm]() or { return }
	form.favorites << vtk.FileFavorite{}
	form.fill(form.favorites.len - 1)
	app.set_focus(form.name)
}

fn favorite_remove(mut c vtk.Ctl, mut app vtk.App) {
	mut form := c.context[FavoritesForm]() or { return }
	node := form.list.tree_selection() or { return }
	at := int(node.data)
	form.favorites.delete(at)
	form.fill(vtk.clamp(at, 0, form.favorites.len - 1))
	app.set_focus(form.list)
}

fn favorites_save(mut c vtk.Ctl, mut app vtk.App) {
	mut form := c.context[FavoritesForm]() or { return }
	form.shared.save_favorites(form.original, form.favorites, mut app) or {
		app.notify(err.msg(), 3500)
		return
	}
	favorites_cancel(mut c, mut app)
}

fn favorites_cancel(mut c vtk.Ctl, mut app vtk.App) {
	mut window := c.owner_window() or { return }
	app.close(mut window)
}

fn (mut pane Pane) manage_favorites(mut app vtk.App) {
	original := vtk.load_file_favorites(pane.shared.favorites_path) or {
		app.notify(err.msg(), 3500)
		return
	}
	mut form := &FavoritesForm{
		shared: pane.shared
		original: original
		favorites: original.clone()
		list: vtk.tree()
		name: vtk.entry('', 0)
		path: vtk.entry('', 0)
	}
	mut body := vtk.box(true)
	form.list.min_w = 48
	form.list.min_h = 8
	form.list.set_context(form)
	form.list.changed = favorite_selected
	body.add(mut form.list)
	mut fields := [form.name, form.path]
	for i, mut field in fields {
		mut row := vtk.toolbar()
		mut label := vtk.label(['Name', 'Path'][i])
		field.set_context(form)
		field.changed = favorite_edited
		row.add(mut label)
		row.add(mut field)
		body.add(mut row)
	}
	mut actions := vtk.button_bar()
	mut add := vtk.button('Add')
	add.set_context(form)
	add.changed = favorite_add
	mut remove := vtk.button('Remove')
	remove.set_context(form)
	remove.changed = favorite_remove
	mut save := vtk.button('Save')
	save.set_context(form)
	save.changed = favorites_save
	mut cancel := vtk.button('Cancel')
	cancel.changed = favorites_cancel
	actions.add(mut add)
	actions.add(mut remove)
	actions.add(mut save)
	actions.add(mut cancel)
	body.add(mut actions)
	form.fill(0)
	mut dialog := app.dialog('Manage Favorites', mut body)
	app.set_default_button(mut dialog, save)
	app.set_focus(form.list)
	app.modal_for(mut dialog, pane.win)
	app.destroy_ctl(mut dialog)
}
