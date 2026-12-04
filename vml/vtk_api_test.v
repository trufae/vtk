module main

import os

fn test_vtk_rules_use_constructor_and_attachment_signatures() {
	api := Api{
		module_name: 'vtk'
		contents:    [
			Declaration{
				name:       'Options'
				attributes: {
					'params': '@[params]'
				}
			},
			Declaration{
				name:     'Ctl'
				children: [
					Declaration{
						name:        'set_text'
						parent_name: 'Ctl'
						content:     'fn (mut c Ctl) set_text(text string)'
					},
					Declaration{
						name:        'set_value'
						parent_name: 'Ctl'
						content:     'fn (mut c Ctl) set_value(value int, options Options)'
					},
					Declaration{
						name:        'attach'
						parent_name: 'Ctl'
						content:     'fn (mut c Ctl) attach(mut pane Ctl, caption string) &Ctl'
					},
				]
			},
			Declaration{
				name:        'panel'
				return_type: '&Ctl'
				content:     'fn panel(on_pick fn (int, int), vertical bool, opts Options) &Ctl'
				comments:    [
					DocComment{'\x01 vml: {"tag":"Panel","add":"attach","fixed":{"vertical":"true"}}'},
				]
			},
			Declaration{
				name:        'internal'
				return_type: '&Ctl'
				content:     'fn internal() &Ctl'
			},
		]
	}
	generated := vtk_template(api) or { panic(err) }
	assert generated.widgets.keys() == ['Panel']
	panel := generated.widgets['Panel']
	assert panel.create == 'vtk.panel({{on_pick}}, true, {{opts}})'
	assert panel.add == '{{parent}}.attach(mut {{child}}, {{caption}})'
	assert panel.defaults == {
		'opts': 'vtk.Options{}'
	}
}

fn test_vtk_rules_follow_source_changes() {
	dir := os.join_path(os.temp_dir(), 'vml_vtk_api_${os.getpid()}')
	os.mkdir_all(dir) or { panic(err) }
	defer { os.rmdir_all(dir) or {} }
	path := os.join_path(dir, 'widgets.v')
	for width in [40, 42] {
		os.write_file(path, 'module vtk

pub struct Ctl {}

pub fn (mut c Ctl) set_text(text string) {}
pub fn (mut c Ctl) set_value(value int) {}

// vml: {"tag":"Panel","defaults":{"width":"${width}"}}
pub fn panel(width int) &Ctl {
	return &Ctl{}
}') or { panic(err) }
		template := read_vtk_api(dir) or { panic(err) }
		generated := generate('Panel;', 'panel.vml', 'build_panel', template) or { panic(err) }
		assert generated.contains('vtk.panel(${width})')
	}
}
