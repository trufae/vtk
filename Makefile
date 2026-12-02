V ?= v
BUILD_DIR ?= build
EXAMPLES = htk vim widgets terminal
APPS = calc clock desktop files paint slides word
BINARIES = $(addprefix $(BUILD_DIR)/,$(EXAMPLES) $(APPS) spreadsheet)
SOURCES = $(wildcard lib/*.v lib/*.h render/*.v) v.mod
APP_SOURCES = $(wildcard app/programs/*/*.v app/spread/*.v)
VML_SOURCES = vml/main.v vml/parser.v vml/generator.v vml/vtk.vmlt
VML_EXAMPLES = hello preferences markdown widgets
VML_UIS = $(addsuffix /ui.v,$(addprefix vml/examples/,$(VML_EXAMPLES)))
VML_BINARIES = $(addprefix $(BUILD_DIR)/vml-,$(VML_EXAMPLES))

ifeq ($(OS),Windows_NT)
VTK_LIBRARY = $(BUILD_DIR)/vtk.dll
VTK_IMPORT_LIBRARY = $(BUILD_DIR)/libvtk.dll.a
VTK_LIB_INPUTS = bindings/c/vtk.def
ifeq ($(wildcard $(VTK_IMPORT_LIBRARY)),)
VTK_LIB_INPUTS += vtk-import-library-missing
.PHONY: vtk-import-library-missing
endif
ifeq ($(origin CC),default)
CC = gcc
endif
VTK_LIB_FLAGS = -ldflags '"$(abspath bindings/c/vtk.def)" -Wl,--out-implib,"$(abspath $(VTK_IMPORT_LIBRARY))"'
VTK_LINK_FLAGS = -L"$(abspath $(BUILD_DIR))" -lvtk
VTK_TEST_EXE = .exe
else ifeq ($(shell uname -s),Darwin)
VTK_LIBRARY = $(BUILD_DIR)/libvtk.dylib
VTK_LIB_FLAGS = -ldflags "-Wl,-install_name,@rpath/libvtk.dylib"
VTK_LINK_FLAGS = -L"$(abspath $(BUILD_DIR))" -lvtk -Wl,-rpath,"$(abspath $(BUILD_DIR))"
else
VTK_LIBRARY = $(BUILD_DIR)/libvtk.so
VTK_LIB_FLAGS = -ldflags "-Wl,-soname,libvtk.so"
VTK_LINK_FLAGS = -L"$(abspath $(BUILD_DIR))" -lvtk -Wl,-rpath,"$(abspath $(BUILD_DIR))"
endif

all: $(BINARIES) vml

lib: $(VTK_LIBRARY)

$(VTK_LIBRARY): bindings/c/vtk_c.v $(VTK_LIB_INPUTS) $(SOURCES) Makefile
	mkdir -p "$(BUILD_DIR)"
	$(V) -cc "$(CC)" $(VTK_LIB_FLAGS) -shared -o "$@" bindings/c

test-lib: lib
	$(CC) -std=c99 -Wall -Wextra -Werror -Iinclude tests/shared/smoke.c $(VTK_LINK_FLAGS) -o "$(BUILD_DIR)/vtk-c-smoke$(VTK_TEST_EXE)"
	"$(BUILD_DIR)/vtk-c-smoke$(VTK_TEST_EXE)"
	$(V) -cc "$(CC)" -cflags '-I"$(CURDIR)/include"' -ldflags '$(VTK_LINK_FLAGS)' -o "$(BUILD_DIR)/vtk-v-smoke$(VTK_TEST_EXE)" tests/shared/smoke.v
	"$(BUILD_DIR)/vtk-v-smoke$(VTK_TEST_EXE)"

$(BUILD_DIR)/%: examples/%.v $(SOURCES)
	mkdir -p $(BUILD_DIR)
	$(V) -o $@ $<

$(BUILD_DIR)/%: app/%.v $(SOURCES) $(APP_SOURCES)
	mkdir -p $(BUILD_DIR)
	$(V) -o $@ $<

$(BUILD_DIR)/spreadsheet: app/spread.v $(SOURCES) $(APP_SOURCES)
	mkdir -p $(BUILD_DIR)
	$(V) -o $@ $<

$(BUILD_DIR)/vmlc: $(VML_SOURCES)
	mkdir -p $(BUILD_DIR)
	$(V) -o $@ vml

$(VML_UIS): vml/examples/%/ui.v: vml/examples/%/ui.vml $(BUILD_DIR)/vmlc
	$(BUILD_DIR)/vmlc $<

$(VML_BINARIES): $(BUILD_DIR)/vml-%: vml/examples/%/ui.v vml/examples/%/main.v $(SOURCES)
	$(V) -o $@ vml/examples/$*

vml: $(BUILD_DIR)/vmlc $(VML_BINARIES)

test: $(VML_UIS)
	$(V) test .

check-windows: $(VML_UIS)
	@set -e; for example in $(EXAMPLES); do $(V) -os windows -check examples/$$example.v; done
	@set -e; for app in $(APPS) spread; do $(V) -os windows -check app/$$app.v; done
	$(V) -os windows -check vml
	@set -e; for example in $(VML_EXAMPLES); do $(V) -os windows -check vml/examples/$$example; done

fmt:
	$(V) fmt -w .

clean:
	rm -rf $(BUILD_DIR)

.PHONY: all lib test-lib vml test check-windows fmt clean
