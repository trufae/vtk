#ifndef VTK_PROGRAM
#error VTK_PROGRAM must name a bundled VTK program
#endif

#ifdef _WIN32
#include <wchar.h>
typedef wchar_t vtk_argument;
#define VTK_MAIN wmain
#else
typedef char vtk_argument;
#define VTK_MAIN main
#endif

int vtk_program_main(const char *program, int argc, vtk_argument **argv);

int VTK_MAIN(int argc, vtk_argument **argv) {
	return vtk_program_main(VTK_PROGRAM, argc - 1, argv + 1);
}
