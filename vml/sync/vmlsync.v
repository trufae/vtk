module main

import json2
import os

struct Api {
	module_name string
	contents    []Declaration
}

struct Declaration {
	name        string
	parent_name string
	return_type string
	content     string
	attributes  map[string]string
	comments    []DocComment
	children    []Declaration
}

struct DocComment {
	text string
}

struct WidgetSpec {
	tag      string
	add      string
	defaults map[string]string
	fixed    map[string]string
}

struct WidgetRule {
	create   string
	add      string            @[omitempty]
	defaults map[string]string @[omitempty]
}

struct Descriptor {
	generated_by string = 'make sync'
	module_name  string = 'main'
	imports      []string
	params       string
	result       string
	property     string = '{{id}}.{{name}} = {{value}}'
	properties   map[string]string
	widgets      map[string]WidgetRule
}

struct Parameter {
	name   string
	typ    string
	prefix string
}

// V's API JSON contains normalized signatures. Split only the outer parameter list
// so inline callback types and generic type arguments keep their internal commas.
fn (decl Declaration) parameters() ![]Parameter {
	signature := if decl.parent_name == '' {
		decl.content
	} else {
		decl.content.all_after(') ')
	}
	start := signature.index('(') or { return error('missing parameter list in `${decl.content}`') }
	tail := signature[start + 1..]
	mut params := []Parameter{}
	mut from := 0
	mut depth := 0
	for i, ch in tail {
		if depth == 0 && ch in [`,`, `)`] {
			arg := tail[from..i].trim_space()
			if arg != '' {
				prefix := if arg.starts_with('mut ') { 'mut ' } else { '' }
				words := arg[prefix.len..]
				name := words.all_before(' ')
				typ := words.all_after(' ')
				if name == words || typ.starts_with('...') || name == 'shared' {
					return error('unsupported parameter `${arg}` in `${decl.content}`')
				}
				params << Parameter{name, typ, prefix}
			}
			if ch == `)` {
				return params
			}
			from = i + 1
		} else if ch in [`(`, `[`] {
			depth++
		} else if ch in [`)`, `]`] {
			depth--
		}
	}
	return error('unclosed parameter list in `${decl.content}`')
}

fn (param Parameter) placeholder() !string {
	if param.name in ['id', 'parent', 'child'] {
		return error('`${param.name}` is reserved in VML')
	}
	return param.prefix + '{{' + param.name + '}}'
}

fn attachment(method Declaration) !string {
	mut args := []string{}
	mut children := 0
	for param in method.parameters()! {
		if param.typ in ['Ctl', '&Ctl'] {
			args << param.prefix + '{{child}}'
			children++
		} else {
			args << param.placeholder()!
		}
	}
	if children != 1 {
		return error('`${method.name}` must take exactly one Ctl child')
	}
	return '{{parent}}.' + method.name + '(' + args.join(', ') + ')'
}

fn widget_rule(decl Declaration, spec WidgetSpec, option_types map[string]bool, methods map[string]Declaration) !WidgetRule {
	if decl.return_type != '&Ctl' || decl.parent_name !in ['', 'App'] {
		return error('expected a public VTK constructor returning &Ctl, got `${decl.content}`')
	}
	params := decl.parameters()!
	mut names := []string{}
	mut args := []string{}
	mut defaults := map[string]string{}
	for i, param in params {
		names << param.name
		if fixed := spec.fixed[param.name] {
			args << fixed
			continue
		}
		args << param.placeholder()!
		if value := spec.defaults[param.name] {
			defaults[param.name] = value
		} else if i == params.len - 1 && param.typ in option_types {
			defaults[param.name] = 'vtk.${param.typ}{}'
		}
	}
	for name in spec.defaults.keys() {
		if name !in names || name in spec.fixed {
			return error('default for `${name}` has no matching VML argument in `${decl.content}`')
		}
	}
	for name in spec.fixed.keys() {
		if name !in names {
			return error('fixed argument `${name}` is absent from `${decl.content}`')
		}
	}
	prefix := if decl.parent_name == 'App' { 'app' } else { 'vtk' }
	mut add := ''
	if spec.add != '' {
		method := methods[spec.add] or { return error('unknown Ctl attachment method `${spec.add}`') }
		add = attachment(method)!
	}
	return WidgetRule{
		create:   '${prefix}.${decl.name}(${args.join(', ')})'
		add:      add
		defaults: defaults
	}
}

fn descriptor(api Api) !Descriptor {
	if api.module_name != 'vtk' {
		return error('expected the vtk API, got `${api.module_name}`')
	}
	mut declarations := []Declaration{}
	mut option_types := map[string]bool{}
	mut methods := map[string]Declaration{}
	for decl in api.contents {
		declarations << decl
		declarations << decl.children
		if 'params' in decl.attributes {
			option_types[decl.name] = true
		}
		if decl.name == 'Ctl' {
			for method in decl.children {
				methods[method.name] = method
			}
		}
	}
	mut properties := map[string]string{}
	for name in ['text', 'value'] {
		setter := 'set_${name}'
		method := methods[setter] or { return error('missing Ctl property setter `${setter}`') }
		params := method.parameters()!
		if params.len != 1 || params[0].prefix != '' {
			return error('`${setter}` must take one immutable argument')
		}
		properties[name] = '{{id}}.' + setter + '({{value}})'
	}
	mut widgets := map[string]WidgetRule{}
	for decl in declarations {
		for comment in decl.comments {
			line := comment.text.trim_left('\x01 \t')
			if !line.starts_with('vml:') {
				continue
			}
			spec := json2.decode[WidgetSpec](line.all_after('vml:')) or {
				return error('`${decl.name}`: invalid VML annotation: ${err}')
			}
			if spec.tag == '' || spec.tag in widgets {
				return error('`${decl.name}`: missing or duplicate VML tag `${spec.tag}`')
			}
			widgets[spec.tag] = widget_rule(decl, spec, option_types, methods) or {
				return error('${spec.tag}: ${err}')
			}
		}
	}
	if widgets.len == 0 {
		return error('the vtk API contains no VML widget annotations')
	}
	return Descriptor{
		imports:    ['vtk']
		params:     'mut app vtk.App'
		result:     '&vtk.Ctl'
		properties: properties
		widgets:    widgets
	}
}

fn sync_template() ! {
	library := os.join_path(@VMODROOT, 'lib')
	api := os.exec([@VEXE, 'doc', '-f', 'json', '-o', 'stdout', library])
	if api.exit_code != 0 {
		return error('v doc failed (${api.exit_code}): ${api.output.trim_space()}')
	}
	data := json2.decode[Api](api.output) or { return error('invalid v doc JSON: ${err}') }
	generated := json2.encode(descriptor(data)!, prettify: true) + '\n'
	path := os.join_path(@VMODROOT, 'vml', 'vtk.vmlt')
	if os.exists(path) && os.read_file(path)! == generated {
		return
	}
	temp_path := '${path}.${os.getpid()}.tmp'
	defer { os.rm(temp_path) or {} }
	os.write_file(temp_path, generated)!
	os.mv(temp_path, path)!
}

fn main() {
	sync_template() or {
		eprintln('vmlsync: ${err}')
		exit(1)
	}
}
