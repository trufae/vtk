#ifdef _WIN32
#include <wchar.h>
typedef wchar_t vtk_argument;
#define VTK_MAIN wmain
#else
typedef char vtk_argument;
#define VTK_MAIN main
#endif

int vtk_desktop_main(int argc, vtk_argument **argv);

int VTK_MAIN(int argc, vtk_argument **argv) {
	return vtk_desktop_main(argc - 1, argv + 1);
}
