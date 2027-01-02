# Builds lib/libqwen3.dylib and bin/qwen3 (Apple Silicon Metal + jank clang++ ABI).
UNAME_S := $(shell uname -s)
JANK_BIN := $(shell command -v jank 2>/dev/null)
JANK_PREFIX ?= $(if $(JANK_BIN),$(shell dirname $$(dirname $$(readlink -f $(JANK_BIN))))/lib/jank/0.1,)
USE_JANK_CXX ?= $(if $(and $(JANK_PREFIX),$(wildcard $(JANK_PREFIX)/bin/clang++)),1,0)

SDK := $(shell xcrun --show-sdk-path)

ifeq ($(USE_JANK_CXX),1)
  CXX := $(JANK_PREFIX)/bin/clang++
  CXXFLAGS := -std=c++20 -O3 -ffp-contract=off -fPIC -isysroot $(SDK) -Iinclude -Wall -Wextra -Wno-unused-parameter
  LDFLAGS := -nostdlib++ -L$(JANK_PREFIX)/lib -lc++ -lc++abi -Wl,-rpath,$(JANK_PREFIX)/lib
else
  CXX ?= clang++
  CXXFLAGS := -std=c++20 -O3 -ffp-contract=off -fPIC -isysroot $(SDK) -Iinclude -Wall -Wextra -Wno-unused-parameter
  LDFLAGS := -lpthread
endif

SHLIB_FLAGS := -dynamiclib -isysroot $(SDK) -install_name @rpath/libqwen3.dylib
RPATH_BIN := -Wl,-rpath,@executable_path/../lib
METAL_LDFLAGS := -framework Metal -framework Foundation

SOURCES := native/model.cpp native/tokenizer.cpp native/cpu.cpp
OBJECTS := $(SOURCES:native/%.cpp=build/%.o) build/metal.o
HEADERS := include/qwen3/qwen3.hpp native/internal.hpp native/metal_abi.h native/json.hpp native/unicode_table.inc

all: lib/libqwen3.dylib bin/qwen3

build/%.o: native/%.cpp $(HEADERS)
	@mkdir -p build
	$(CXX) $(CXXFLAGS) -c $< -o $@

build/metal.o: native/metal.mm native/kernels.metal native/metal_abi.h
	@mkdir -p build
	clang++ -x objective-c++ -fobjc-arc -std=c++20 -O3 -ffp-contract=off -fPIC -isysroot $(SDK) -Inative -c native/metal.mm -o $@

lib/libqwen3.dylib: $(OBJECTS)
	@mkdir -p lib
	$(CXX) $(SHLIB_FLAGS) -o $@ $(OBJECTS) $(LDFLAGS) $(METAL_LDFLAGS)

bin/qwen3: native/cli.cpp lib/libqwen3.dylib $(HEADERS)
	@mkdir -p bin
	$(CXX) $(CXXFLAGS) native/cli.cpp -Llib -lqwen3 $(RPATH_BIN) $(LDFLAGS) -o $@

clean:
	rm -rf build lib bin

.PHONY: all clean
