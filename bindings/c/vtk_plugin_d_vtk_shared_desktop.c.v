@[has_globals]
module vtk_c

import dl
import os

type PluginOpen = fn (&CApp, i32, &&char, &char)

// Keep loaded code mapped while the desktop can hold its callbacks.
__global plugin_entries = map[string]PluginOpen{}

fn launch_plugin(handle &CApp, path string, args []string, directory string) ! {
	absolute := os.real_path(os.abs_path(path))
	open := plugin_entries[absolute] or {
		library := dl.open_opt(absolute, dl.rtld_now | dl.rtld_local) or {
			return error('Cannot load ${path}: ${err.msg()}')
		}
		symbol := dl.sym_opt(library, 'vtk_plugin_open_v1') or {
			dl.close(library)
			return error('${path} does not export vtk_plugin_open_v1')
		}
		entry := PluginOpen(symbol)
		plugin_entries[absolute] = entry
		entry
	}
	argv := args.map(&char(it.str))
	open(handle, i32(argv.len), &&char(argv.data), &char(directory.str))
}
