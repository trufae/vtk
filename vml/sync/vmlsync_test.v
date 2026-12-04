module main

fn test_sync_uses_constructor_and_attachment_signatures() {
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
						content:     'fn (mut c Ctl) set_value(value int)'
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
	generated := descriptor(api) or { panic(err) }
	assert generated.widgets.keys() == ['Panel']
	panel := generated.widgets['Panel']
	assert panel.create == 'vtk.panel({{on_pick}}, true, {{opts}})'
	assert panel.add == '{{parent}}.attach(mut {{child}}, {{caption}})'
	assert panel.defaults == {
		'opts': 'vtk.Options{}'
	}
}
