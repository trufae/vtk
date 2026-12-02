VTK_DIR ?= ../..
BUILD_DIR ?= $(VTK_DIR)/build
HELLO = $(BUILD_DIR)/vtk-c-hello$(EXE_EXT)
VTK_LINK_FLAGS = -L"$(abspath $(BUILD_DIR))" -lvtk

ifeq ($(OS),Windows_NT)
EXE_EXT = .exe
ifeq ($(origin CC),default)
CC = gcc
endif
else
VTK_LINK_FLAGS += -Wl,-rpath,"$(abspath $(BUILD_DIR))"
endif

all: $(HELLO)

run: $(HELLO)
	"$(HELLO)"

$(HELLO): hello.c $(VTK_DIR)/include/vtk.h Makefile | lib
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c99 -Wall -Wextra -I"$(VTK_DIR)/include" hello.c $(LDFLAGS) $(VTK_LINK_FLAGS) $(LDLIBS) -o "$@"

lib:
	$(MAKE) -C "$(VTK_DIR)" BUILD_DIR="$(abspath $(BUILD_DIR))" lib

.PHONY: all run lib
