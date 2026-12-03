module vtk

import v.vmod

pub const version = project_version()

fn project_version() string {
	manifest := vmod.decode(@VMOD_FILE) or { return 'unknown' }
	return manifest.version
}

pub struct AppInfo {
pub:
	name        string
	version     string
	icon        string
	description string
	category    string
}

// run_program handles the metadata query before calling the application's entry point.
pub fn run_program(args []string, info AppInfo, run fn ([]string)) {
	if !info.print_query(args) {
		run(args)
	}
}

// print_query prints metadata for an explicit --app-info invocation.
pub fn (info AppInfo) print_query(args []string) bool {
	if args.len != 1 || args[0] != '--app-info' { return false }
	print(info.encode())
	return true
}

pub fn (info AppInfo) encode() string {
	return 'format=1\nname=${info.name}\nversion=${info.version}\nicon=${app_icon(info.icon)}\ndesc=${info.description}\ncategory=${info.category}\n'
}

fn app_icon(value string) string {
	icon := value.trim_space()
	return if icon.graphemes().len == 1 && grapheme_width(icon) > 0 { icon } else { '' }
}

pub fn parse_app_info(text string) !AppInfo {
	mut fields := map[string]string{}
	for line in text.split_into_lines() {
		if line.trim_space() == '' { continue }
		parts := line.split_nth('=', 2)
		if parts.len != 2 || parts[0] in fields || parts[1].bytes().any(it < 32 || it == 127) {
			return error('Invalid VTK app metadata')
		}
		fields[parts[0]] = parts[1].trim_space()
	}
	if fields['format'] != '1' || fields['name'] == '' {
		return error('Expected VTK app metadata format 1 and a name')
	}
	return AppInfo{
		name:        fields['name']
		version:     fields['version']
		icon:        app_icon(fields['icon'])
		description: fields['desc']
		category:    fields['category']
	}
}

pub fn (info AppInfo) category_label() string {
	return match info.category {
		'office' { 'Office' }
		'graphics' { 'Graphics' }
		'utilities' { 'Utilities' }
		else { 'Other' }
	}
}
