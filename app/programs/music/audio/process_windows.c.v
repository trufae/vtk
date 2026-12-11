module audio

import os

#include "@VMODROOT/app/programs/music/audio/audio_windows.h"

fn C.vtk_music_process_start(&u16, &u16, &voidptr, &voidptr) u32
fn C.vtk_music_process_read(voidptr, &u8, u32) u32
fn C.vtk_music_process_result(voidptr, &u32) bool
fn C.vtk_music_process_close(voidptr, voidptr)

struct AudioProcess {
	process voidptr
	output  voidptr
}

fn start_audio_process(executable string, args []string) !&AudioProcess {
	// ffplay's generated options and Windows file paths contain no quotes.
	if executable.contains('"') || args.any(it.contains('"')) {
		return error('Invalid audio file path.')
	}
	line := os.quoted_path(executable) + ' ' + args.map(os.quoted_path(it)).join(' ')
	mut process, mut output := voidptr(0), voidptr(0)
	code := C.vtk_music_process_start(executable.to_wide(), line.to_wide(), &process, &output)
	if code != 0 { return error('Windows process error ${code}.') }
	return &AudioProcess{ process: process, output: output }
}

fn (mut child AudioProcess) read() string {
	mut buffer := [4096]u8{}
	count := int(C.vtk_music_process_read(child.output, &buffer[0], u32(buffer.len)))
	return buffer[..count].bytestr()
}

fn (mut child AudioProcess) exit_code() ?int {
	mut code := u32(0)
	if !C.vtk_music_process_result(child.process, &code) { return none }
	return int(code)
}

fn (mut child AudioProcess) close() {
	C.vtk_music_process_close(child.process, child.output)
}
