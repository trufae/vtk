module main

import os

fn test_external_modules_cannot_write_private_control_fields() {
	fixture := os.join_path(@VMODROOT, 'tests', 'api', 'testdata', 'private_fields.v')
	result := os.exec([@VEXE, '-check', fixture])
	assert result.exit_code != 0
	for field in ['caption', 'value', 'md_mode'] {
		assert result.output.split_into_lines().any(it.contains('error:') && it.contains('Ctl.${field}')
			&& (it.contains('not public') || it.contains('private'))), result.output
	}
}
