#ifndef VTK_PROGRAM
#error VTK_PROGRAM must name a bundled VTK program
#endif

int vtk_program_main(const char *program, int argc, char **argv);

int main(int argc, char **argv) {
	return vtk_program_main(VTK_PROGRAM, argc - 1, argv + 1);
}
