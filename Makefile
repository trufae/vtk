V ?= v
.DEFAULT_GOAL := all
BUILD_DIR ?= build
PREFIX ?= /usr/local
EXAMPLES = htk vim widgets terminal
APPS = calc clock desktop fedi files gemini irc manpages minesweeper music paint pics slides word
BINARIES = $(addprefix $(BUILD_DIR)/,$(EXAMPLES) $(APPS) spreadsheet start)
# Use a checkout or installed module first. A fresh build keeps dependencies local.
V_MODULES := $(or $(VMODULES),$(HOME)/.vmodules)
V_SEP := $(if $(filter Windows_NT,$(OS)),;,:)
VIT_LOCAL := $(abspath $(BUILD_DIR)/deps/vit)
VIT_DIR ?= $(firstword $(wildcard vit ../vit $(addsuffix /vit,$(subst $(V_SEP), ,$(V_MODULES)))) $(VIT_LOCAL))
VIT_SOURCES = $(VIT_DIR)/v.mod $(filter-out %_test.v,$(wildcard $(VIT_DIR)/*.v))
export VMODULES := $(V_MODULES)$(V_SEP)$(abspath $(VIT_DIR)/..)

$(VIT_LOCAL)/v.mod:
	git clone --depth 1 https://github.com/trufae/vit.git "$(@D)"

SOURCES = $(wildcard lib/*.v lib/*.h lib/*.m render/*.v) $(VIT_SOURCES) v.mod
C_DESKTOP = $(wildcard bindings/c/*_d_vtk_shared_desktop.c.v)
C_BINDINGS = $(filter-out $(C_DESKTOP) %_test.c.v,$(wildcard bindings/c/*.v))
APP_SOURCES = $(wildcard app/programs/*/*.v app/programs/music/audio/*.v app/programs/music/audio/*.h app/fedi/*.v app/irc/*.v app/spread/*.v)
SHARED_DIR = $(BUILD_DIR)/shared
VML_SOURCES = vml/main.v vml/parser.v vml/generator.v vml/vtk_api.v
VML_EXAMPLES = hello preferences markdown widgets
VML_UIS = $(addsuffix /ui.v,$(addprefix vml/examples/,$(VML_EXAMPLES)))
VML_BINARIES = $(addprefix $(BUILD_DIR)/vml-,$(VML_EXAMPLES))

ifeq ($(OS),Windows_NT)
VTK_LIB_NAME = vtk.dll
VTK_IMPORT_LIBRARY = $(BUILD_DIR)/libvtk.dll.a
VTK_EXPORTS = $(BUILD_DIR)/vtk.def
VTK_LIB_INPUTS = $(VTK_EXPORTS)
VTK_SHARED_EXPORTS = $(SHARED_DIR)/vtk.def
ifeq ($(wildcard $(VTK_IMPORT_LIBRARY)),)
VTK_LIB_INPUTS += vtk-import-library-missing
.PHONY: vtk-import-library-missing
endif
ifeq ($(origin CC),default)
CC = gcc
endif
VTK_LIB_FLAGS = -ldflags '"$(abspath $(VTK_EXPORTS))" -Wl,--exclude-all-symbols,--out-implib,"$(abspath $(@D))/libvtk.dll.a"'
vtk_link_flags = -L"$(abspath $1)" -lvtk
VTK_SHARED_ENTRY_FLAGS = -municode
VTK_TEST_EXE = .exe
# Avoid starting the recipe with a quote when MinGW Make invokes MSYS2 sh.
vtk_test_env = env
else ifeq ($(shell uname -s),Darwin)
VTK_LIB_NAME = libvtk.dylib
VTK_LIB_FLAGS = -ldflags "-Wl,-install_name,@rpath/libvtk.dylib -Wl,-exported_symbol,_vtk_*"
vtk_link_flags = -L"$(abspath $1)" -lvtk -Wl,-rpath,"$(abspath $1)"
VTK_SHARED_RPATH = -Wl,-rpath,@loader_path
vtk_test_env = DYLD_LIBRARY_PATH="$(abspath $1)$${DYLD_LIBRARY_PATH:+:$$DYLD_LIBRARY_PATH}"
else
VTK_LIB_NAME = libvtk.so
# Only the desktop runs workers. The standalone toolkit must leave the
# host's thread suspension signals alone.
VTK_CORE_FLAGS = -prod -d no_gc_threads
VTK_LIB_INPUTS = bindings/c/vtk.map
VTK_SHARED_EXPORTS = bindings/c/vtk.map
VTK_LIB_FLAGS = -ldflags '-Wl,-soname,libvtk.so,--version-script="$(abspath bindings/c/vtk.map)"'
vtk_link_flags = -L"$(abspath $1)" -lvtk -Wl,-rpath,"$(abspath $1)"
VTK_SHARED_RPATH = -Wl,-rpath,'$$ORIGIN'
vtk_test_env = LD_LIBRARY_PATH="$(abspath $1)$${LD_LIBRARY_PATH:+:$$LD_LIBRARY_PATH}"
endif

VTK_LIBRARY = $(BUILD_DIR)/$(VTK_LIB_NAME)
VTK_SHARED_LIBRARY = $(SHARED_DIR)/$(VTK_LIB_NAME)
VTK_DESKTOP_LAUNCHER = $(SHARED_DIR)/vtk-desktop$(VTK_TEST_EXE)
VTK_PATH_APPS = $(addsuffix $(VTK_TEST_EXE),$(addprefix $(BUILD_DIR)/apps/vtk-,$(filter-out desktop,$(APPS)) spreadsheet))
VTK_APP_METADATA = $(addsuffix .vtk-app,$(VTK_PATH_APPS))
VTK_PLUGIN_SUFFIX = .vtk-plugin$(suffix $(VTK_LIB_NAME))
VTK_APP_PLUGINS = $(addsuffix $(VTK_PLUGIN_SUFFIX),$(VTK_PATH_APPS))
VTK_APP_PLUGIN_FLAGS = -shared
VTK_INSTALL_PREFIX = $(DESTDIR)$(PREFIX)
VTK_INSTALL_BIN = $(VTK_INSTALL_PREFIX)/bin
VTK_INSTALL_LIB = $(VTK_INSTALL_PREFIX)/lib
VTK_PC = $(BUILD_DIR)/vtk.pc
VTK_VERSION = $(shell sed -n "s/^[[:space:]]*version: '\([^']*\)'.*/\1/p" v.mod)
ifneq ($(OS),Windows_NT)
VTK_PC_RPATH = -Wl,-rpath,$${libdir}
VTK_APP_PLUGIN_FLAGS += -fPIC
endif

all: $(BINARIES) vml

lib: $(VTK_LIBRARY)

$(VTK_LIBRARY): $(VTK_LIB_INPUTS)
$(VTK_SHARED_LIBRARY): $(C_DESKTOP) $(VTK_SHARED_EXPORTS) $(APP_SOURCES)
$(VTK_LIBRARY): LIB_FLAGS = $(VTK_CORE_FLAGS)
$(VTK_SHARED_LIBRARY): LIB_FLAGS = -d vtk_shared_desktop

$(VTK_LIBRARY) $(VTK_SHARED_LIBRARY): $(C_BINDINGS) $(SOURCES) Makefile
	mkdir -p "$(@D)"
	$(V) -cc "$(CC)" -d no_segfault_handler $(LIB_FLAGS) $(VTK_LIB_FLAGS) -shared -o "$@" bindings/c

shared: $(VTK_DESKTOP_LAUNCHER)

apps: $(VTK_APP_METADATA) $(VTK_APP_PLUGINS)

install: shared apps install-sdk
	install -d "$(VTK_INSTALL_BIN)"
	install -m 755 "$(VTK_DESKTOP_LAUNCHER)" "$(VTK_INSTALL_BIN)/vtk$(VTK_TEST_EXE)"
ifneq ($(OS),Windows_NT)
	ln -sf "../lib/$(VTK_LIB_NAME)" "$(VTK_INSTALL_BIN)/$(VTK_LIB_NAME)"
endif
	install -m 755 $(VTK_PATH_APPS) $(VTK_APP_PLUGINS) "$(VTK_INSTALL_BIN)"
	install -m 644 $(VTK_APP_METADATA) "$(VTK_INSTALL_BIN)"

install-lib: $(VTK_LIBRARY) $(VTK_PC)
install-sdk: $(VTK_SHARED_LIBRARY) $(VTK_PC)
install-lib install-sdk:
	install -d "$(VTK_INSTALL_LIB)/pkgconfig" "$(VTK_INSTALL_PREFIX)/include"
ifeq ($(OS),Windows_NT)
	install -d "$(VTK_INSTALL_BIN)"
	install -m 755 "$<" "$(VTK_INSTALL_BIN)"
	install -m 644 "$(<D)/libvtk.dll.a" "$(VTK_INSTALL_LIB)"
else
	install -m 755 "$<" "$(VTK_INSTALL_LIB)"
endif
	install -m 644 include/vtk.h "$(VTK_INSTALL_PREFIX)/include"
	install -m 644 "$(VTK_PC)" "$(VTK_INSTALL_LIB)/pkgconfig"

$(VTK_PC): vtk.pc.in v.mod Makefile
	@mkdir -p "$(@D)"
	sed -e 's|@version@|$(VTK_VERSION)|' -e 's|@rpath@|$(VTK_PC_RPATH)|' "$<" > "$@"

ifeq ($(OS),Windows_NT)
$(VTK_SHARED_EXPORTS): $(C_DESKTOP)

# An explicit export list prevents MinGW from exporting V runtime symbols.
$(BUILD_DIR)/vtk.def $(VTK_SHARED_EXPORTS): $(C_BINDINGS) Makefile
	mkdir -p "$(@D)"
	{ printf 'LIBRARY vtk.dll\nEXPORTS\n'; \
	  sed -n "s/^@\[export: '\(vtk_[a-z0-9_]*\)']/    \1/p" $(filter %.v,$^); \
	} > "$@"

$(VTK_SHARED_LIBRARY): VTK_EXPORTS = $(VTK_SHARED_EXPORTS)
ifeq ($(wildcard $(SHARED_DIR)/libvtk.dll.a),)
$(VTK_SHARED_LIBRARY): vtk-import-library-missing
.PHONY: vtk-import-library-missing
endif
endif

$(VTK_DESKTOP_LAUNCHER): app/shared/main.c $(VTK_SHARED_LIBRARY) Makefile
	$(CC) $(CPPFLAGS) $(CFLAGS) $(VTK_SHARED_ENTRY_FLAGS) -std=c99 "$<" $(LDFLAGS) -L"$(@D)" -lvtk $(VTK_SHARED_RPATH) $(LDLIBS) -o "$@"

$(VTK_PATH_APPS): $(BUILD_DIR)/apps/vtk-%$(VTK_TEST_EXE): $(SOURCES) $(APP_SOURCES) $(wildcard app/*.v) Makefile
	@mkdir -p "$(@D)"
	$(V) -cc "$(CC)" -o "$@" "app/$(if $(filter spreadsheet,$*),spread,$*).v"

$(VTK_APP_PLUGINS): $(BUILD_DIR)/apps/vtk-%$(VTK_TEST_EXE)$(VTK_PLUGIN_SUFFIX): app/shared/plugin.c include/vtk.h $(VTK_SHARED_LIBRARY) Makefile
	@mkdir -p "$(@D)"
	$(CC) $(CPPFLAGS) $(CFLAGS) $(VTK_APP_PLUGIN_FLAGS) -std=c99 -Iinclude -DVTK_PROGRAM='"$*"' "$<" $(LDFLAGS) -L"$(SHARED_DIR)" -lvtk $(VTK_SHARED_RPATH) $(LDLIBS) -o "$@"

$(VTK_APP_METADATA): %.vtk-app: %
	env "$<" --app-info > "$@.tmp"
	mv "$@.tmp" "$@"

test-sdk-api: $(VIT_SOURCES)
	$(V) -cc "$(CC)" test bindings/c tests/api

test-lib: test-sdk-api $(VTK_LIBRARY) $(BUILD_DIR)/vtk-c-smoke$(VTK_TEST_EXE) $(BUILD_DIR)/vtk-v-smoke$(VTK_TEST_EXE)
	$(call vtk_test_env,$(BUILD_DIR)) "$(BUILD_DIR)/vtk-c-smoke$(VTK_TEST_EXE)"
	$(call vtk_test_env,$(BUILD_DIR)) "$(BUILD_DIR)/vtk-v-smoke$(VTK_TEST_EXE)"

test-shared: test-sdk-api shared apps $(SHARED_DIR)/vtk-c-smoke$(VTK_TEST_EXE) $(SHARED_DIR)/vtk-v-smoke$(VTK_TEST_EXE)
	$(V) -cc "$(CC)" -d vtk_shared_desktop test app/programs/start
	$(call vtk_test_env,$(SHARED_DIR)) "$(SHARED_DIR)/vtk-c-smoke$(VTK_TEST_EXE)"
	$(call vtk_test_env,$(SHARED_DIR)) "$(SHARED_DIR)/vtk-v-smoke$(VTK_TEST_EXE)" $(abspath $(VTK_APP_PLUGINS))

$(BUILD_DIR)/vtk-c-smoke$(VTK_TEST_EXE) $(SHARED_DIR)/vtk-c-smoke$(VTK_TEST_EXE): tests/shared/smoke.c include/vtk.h Makefile
	$(CC) -std=c99 -Wall -Wextra -Werror -Iinclude "$<" $(call vtk_link_flags,$(@D)) -o "$@"

# The shared library's Boehm collector owns the thread suspension signals.
$(BUILD_DIR)/vtk-v-smoke$(VTK_TEST_EXE) $(SHARED_DIR)/vtk-v-smoke$(VTK_TEST_EXE): tests/shared/smoke.v include/vtk.h Makefile
	$(V) -cc "$(CC)" -gc none -cflags '-I"$(CURDIR)/include" $(VTK_V_SMOKE_SANITIZER)' \
	  -ldflags '$(call vtk_link_flags,$(@D)) $(VTK_V_SMOKE_SANITIZER)' -o "$@" "$<"

$(BUILD_DIR)/vtk-c-smoke$(VTK_TEST_EXE) $(BUILD_DIR)/vtk-v-smoke$(VTK_TEST_EXE): $(VTK_LIBRARY)
$(SHARED_DIR)/vtk-c-smoke$(VTK_TEST_EXE) $(SHARED_DIR)/vtk-v-smoke$(VTK_TEST_EXE): $(VTK_SHARED_LIBRARY)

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

$(VML_UIS): vml/examples/%/ui.v: vml/examples/%/ui.vml $(BUILD_DIR)/vmlc $(SOURCES)
	$(BUILD_DIR)/vmlc $<

$(VML_BINARIES): $(BUILD_DIR)/vml-%: vml/examples/%/ui.v vml/examples/%/main.v $(SOURCES)
	$(V) -o $@ vml/examples/$*

vml: $(BUILD_DIR)/vmlc $(VML_BINARIES)

test: $(VML_UIS)
	$(V) test .

check-windows: $(VML_UIS)
	@set -e; for example in $(EXAMPLES); do $(V) -os windows -check examples/$$example.v; done
	@set -e; for app in $(APPS) spread start; do $(V) -os windows -check app/$$app.v; done
	$(V) -os windows -check vml
	@set -e; for example in $(VML_EXAMPLES); do $(V) -os windows -check vml/examples/$$example; done

fmt:
	$(V) fmt -w .

clean:
	rm -rf $(BUILD_DIR)

.PHONY: all lib shared apps install install-lib install-sdk test-sdk-api test-lib test-shared vml test check-windows fmt clean
