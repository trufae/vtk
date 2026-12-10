module vtk_c

import vtk

#flag @VMODROOT/tests/shared/abi.c

fn C.vtk_test_abi_layout(count &uint) &uint
fn C.vtk_test_abi_values(count &uint) &i32

fn assert_abi_items[T](header &T, count uint, binding []T) {
	assert count == uint(binding.len)
	for i, value in binding {
		assert unsafe { header[i] } == value, 'C ABI item ${i}'
	}
}

fn test_record_layouts_match_c_header() {
	mut count := uint(0)
	layout := C.vtk_test_abi_layout(&count)
	assert_abi_items(layout, count, [
		uint(sizeof(CRect)),
		__offsetof(CRect, x), __offsetof(CRect, y),
		__offsetof(CRect, width), __offsetof(CRect, height),

		uint(sizeof(CEvent)),
		__offsetof(CEvent, kind), __offsetof(CEvent, key), __offsetof(CEvent, text),
		__offsetof(CEvent, ctrl), __offsetof(CEvent, alt), __offsetof(CEvent, shift),
		__offsetof(CEvent, x), __offsetof(CEvent, y), __offsetof(CEvent, button),
		__offsetof(CEvent, pressed), __offsetof(CEvent, motion),
		__offsetof(CEvent, width), __offsetof(CEvent, height),

		uint(sizeof(CKeyboardEvent)),
		__offsetof(CKeyboardEvent, event), __offsetof(CKeyboardEvent, action),
		__offsetof(CKeyboardEvent, key_id),

		uint(sizeof(CAppInfo)),
		__offsetof(CAppInfo, name), __offsetof(CAppInfo, version),
		__offsetof(CAppInfo, icon), __offsetof(CAppInfo, description),
		__offsetof(CAppInfo, category), __offsetof(CAppInfo, author),
		__offsetof(CAppInfo, copyright), __offsetof(CAppInfo, licenses),

		uint(sizeof(CImageDrawOptions)),
		__offsetof(CImageDrawOptions, mode), __offsetof(CImageDrawOptions, color_depth),
		__offsetof(CImageDrawOptions, fit), __offsetof(CImageDrawOptions, fg), __offsetof(CImageDrawOptions, bg),
	])
}

fn test_shared_enum_values_match_c_header() {
	mut count := uint(0)
	values := C.vtk_test_abi_values(&count)
	assert_abi_items(values, count, [
		i32(vtk.Preset.borland), i32(vtk.Preset.light_borland), i32(vtk.Preset.dark), i32(vtk.Preset.light),
		i32(vtk.Preset.teal), i32(vtk.Preset.modern), i32(vtk.Preset.serial), i32(vtk.Preset.wineight),
		i32(vtk.EventKind.key), i32(vtk.EventKind.mouse), i32(vtk.EventKind.paste), i32(vtk.EventKind.resize),
		i32(vtk.EventKind.focus_in), i32(vtk.EventKind.focus_out), i32(vtk.EventKind.pointer_shape),
		i32(vtk.Key.tab), i32(vtk.Key.enter), i32(vtk.Key.escape), i32(vtk.Key.space), i32(vtk.Key.backspace),
		i32(vtk.Key.up), i32(vtk.Key.down), i32(vtk.Key.left), i32(vtk.Key.right), i32(vtk.Key.home),
		i32(vtk.Key.end), i32(vtk.Key.page_up), i32(vtk.Key.page_down), i32(vtk.Key.insert), i32(vtk.Key.delete),
		i32(vtk.Key.f1), i32(vtk.Key.f2), i32(vtk.Key.f3), i32(vtk.Key.f4), i32(vtk.Key.f5), i32(vtk.Key.f6),
		i32(vtk.Key.f7), i32(vtk.Key.f8), i32(vtk.Key.f9), i32(vtk.Key.f10), i32(vtk.Key.f11), i32(vtk.Key.f12),
		i32(vtk.MouseButton.none), i32(vtk.MouseButton.left), i32(vtk.MouseButton.middle), i32(vtk.MouseButton.right),
		i32(vtk.MouseButton.wheel_up), i32(vtk.MouseButton.wheel_down), i32(vtk.MouseButton.wheel_left), i32(vtk.MouseButton.wheel_right),
		i32(vtk.bold), i32(vtk.underline), i32(vtk.italic), i32(vtk.reverse), i32(vtk.strikethrough),
		i32(vtk.KeyAction.press), i32(vtk.KeyAction.repeat), i32(vtk.KeyAction.release),
		i32(vtk.ImagePixelFormat.rgb8), i32(vtk.ImagePixelFormat.rgba8),
		i32(vtk.ImageMode.blocks), i32(vtk.ImageMode.blocks_gray), i32(vtk.ImageMode.braille),
		i32(vtk.ImageMode.braille_foreground), i32(vtk.ImageMode.braille_mono), i32(vtk.ImageMode.ascii),
		i32(vtk.ImageMode.ascii_color), i32(vtk.ImageMode.ascii_background),
		i32(vtk.ImageColorDepth.truecolor), i32(vtk.ImageColorDepth.ansi256),
		i32(vtk.ImageFit.contain), i32(vtk.ImageFit.stretch),
	])
}
