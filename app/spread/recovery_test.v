module spread

import io.util
import os
import vtk

fn test_checkpoint_restores_unsaved_cells_and_preserves_the_original_file() ! {
	dir := util.temp_dir(pattern: 'vtk-sheet-recovery-')!
	defer { os.rmdir_all(dir) or {} }
	file := os.join_path(dir, 'budget.vtksheet')
	mut book := demo_book()
	book.save(file)!
	mut app := vtk.new_app()
	app.desktop = false
	defer { app.fini() }
	mut view := create_view(mut app, book)
	view.recovery_path = os.join_path(dir, 'test.recovery')
	mut current := view.current() or { panic('missing sheet') }
	current.grid.table_apply([vtk.TableCellEdit{row: 1, column: 1, value: '10'}])!
	assert view.recovery_pending
	view.checkpoint()!
	assert !view.recovery_pending
	assert recovery_files(dir) == [view.recovery_path]
	checkpoint := read_recovery(view.recovery_path)!
	assert checkpoint.source == file
	mut restored := checkpoint.restore()!
	assert restored.path == '' && restored.dirty()
	mut sheet := restored.sheets[0]
	assert sheet.display(1, 3) == '35'
	original := load_book(file)!
	assert original.sheets[0].raw(1, 1) == '4'
	assert view.save(false, mut app)
	assert recovery_files(dir).len == 0
	saved := load_book(file)!
	assert saved.sheets[0].raw(1, 1) == '10'
}
