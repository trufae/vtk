module audio

import os

struct AudioProcess {
mut:
	process &os.Process @[required]
}

fn start_audio_process(executable string, args []string) !&AudioProcess {
	mut process := os.new_process(executable)
	process.set_args(args)
	process.set_stdin_path('/dev/null')
	process.set_redirect_stdio_merged()
	process.run()
	if process.pid <= 0 {
		process.close()
		return error('Could not launch audio process.')
	}
	return &AudioProcess{ process: process }
}

fn (mut child AudioProcess) read() string {
	return child.process.stdout_read()
}

fn (mut child AudioProcess) exit_code() ?int {
	if child.process.is_alive() { return none }
	return child.process.code
}

fn (mut child AudioProcess) close() {
	child.process.signal_kill()
	child.process.wait()
	child.process.close()
}
