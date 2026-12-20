# Builds lib/libglimmer.{dylib,so} and bin/glimmer.
#
# Targets:
#   make               Auto-detects OS, jank's clang++/libc++ (if installed), and nvcc (if CUDA GPU present).
#   make CUDA=1        Force CUDA build (Linux GPU server: sm_75,80,89,90,120).
#   make CUDA=0        Force CPU-only build (macOS / Linux dev & unit tests).
#   make USE_JANK_CXX=1 Build with jank's clang++ & libc++ so C++ std:: types match jank's ABI.

UNAME_S := $(shell uname -s)
NVCC ?= $(shell command -v nvcc 2>/dev/null)
CUDA ?= $(if $(NVCC),1,0)
METAL ?= $(if $(filter Darwin,$(UNAME_S)),1,0)

JANK_BIN := $(shell command -v jank 2>/dev/null)
JANK_PREFIX ?= $(if $(JANK_BIN),$(shell dirname $$(dirname $$(readlink -f $(JANK_BIN))))/lib/jank/0.1,)
USE_JANK_CXX ?= $(if $(and $(JANK_PREFIX),$(wildcard $(JANK_PREFIX)/bin/clang++)),1,0)

ifeq ($(USE_JANK_CXX),1)
  CXX := $(JANK_PREFIX)/bin/clang++
  ifeq ($(UNAME_S),Darwin)
    SDK := $(shell xcrun --show-sdk-path)
    CXXFLAGS := -std=c++20 -O3 -ffp-contract=off -fPIC -isysroot $(SDK) -Iinclude -Wall -Wextra -Wno-unused-parameter
    LDFLAGS := -nostdlib++ -L$(JANK_PREFIX)/lib -lc++ -lc++abi -Wl,-rpath,$(JANK_PREFIX)/lib
  else
    CXXFLAGS := -std=c++20 -O3 -ffp-contract=off -fPIC -Iinclude -Wall -Wextra -Wno-unused-parameter -D_GLIBCXX_USE_CXX11_ABI=1
    LDFLAGS := -lstdc++ -lpthread
  endif
else
  CXX ?= c++
  CXXFLAGS := -std=c++20 -O3 -ffp-contract=off -fPIC -Iinclude -Wall -Wextra -Wno-unused-parameter
  LDFLAGS := -lpthread
endif

ifeq ($(UNAME_S),Darwin)
  LIB_EXT := dylib
  SHLIB_FLAGS := -dynamiclib -isysroot $(SDK) -install_name @rpath/libglimmer.dylib
  RPATH_BIN := -Wl,-rpath,@executable_path/../lib
else
  LIB_EXT := so
  SHLIB_FLAGS := -shared -Wl,-soname,libglimmer.so
  RPATH_BIN := -Wl,-rpath,'$$ORIGIN/../lib'
endif

SOURCES := native/model.cpp native/tokenizer.cpp native/cpu.cpp
OBJECTS := $(SOURCES:native/%.cpp=build/%.o)
HEADERS := include/glimmer/glimmer.hpp native/internal.hpp native/cuda_abi.h native/json.hpp native/unicode_table.inc

ifeq ($(CUDA),1)
  CUDA_HOME ?= $(shell dirname $$(dirname $(NVCC)))
  # Build fatbin for Turing (T4), Ampere (A100), Ada (L4), Hopper (H100), and Blackwell (G4/RTX PRO 6000) if supported by nvcc.
  NVCC_VER_MAJOR := $(shell $(NVCC) --version | sed -n 's/.*release \([0-9]*\)\..*/\1/p')
  NVCC_ARCHS := -gencode arch=compute_75,code=sm_75 \
                -gencode arch=compute_80,code=sm_80 \
                -gencode arch=compute_89,code=sm_89 \
                -gencode arch=compute_90,code=sm_90
  ifeq ($(shell test $(NVCC_VER_MAJOR) -ge 12 && $(NVCC) --list-gpu-arch 2>/dev/null | grep -q compute_120 && echo 1),1)
    NVCC_ARCHS += -gencode arch=compute_120,code=sm_120 -gencode arch=compute_120,code=compute_120
  else
    NVCC_ARCHS += -gencode arch=compute_90,code=compute_90
  endif
  CXXFLAGS += -DGLIMMER_CUDA=1
  OBJECTS += build/cuda.o
  CUDA_LDFLAGS := -L$(CUDA_HOME)/lib64 -lcudart -lcublas -Wl,-rpath,$(CUDA_HOME)/lib64 -Wl,-rpath,/usr/lib64-nvidia
endif

ifeq ($(METAL),1)
  CXXFLAGS += -DGLIMMER_CUDA=1 -DGLIMMER_METAL=1
  OBJECTS += build/metal.o
  METAL_LDFLAGS := -framework Metal -framework Foundation
endif

all: lib/libglimmer.$(LIB_EXT) bin/glimmer

build/%.o: native/%.cpp $(HEADERS)
	@mkdir -p build
	$(CXX) $(CXXFLAGS) -c $< -o $@

ifeq ($(CUDA),1)
build/cuda.o: native/cuda.cu $(HEADERS)
	@mkdir -p build
	$(NVCC) -std=c++20 -O3 -DGLIMMER_CUDA=1 -Iinclude --compiler-options "-fPIC" $(NVCC_ARCHS) -c $< -o $@
endif

ifeq ($(METAL),1)
build/metal.o: native/metal.mm native/kernels.metal $(HEADERS)
	@mkdir -p build
	$(CXX) $(CXXFLAGS) -fobjc-arc -fno-objc-msgsend-selector-stubs -fno-objc-msgsend-class-selector-stubs -c $< -o $@
endif

lib/libglimmer.$(LIB_EXT): $(OBJECTS)
	@mkdir -p lib
	$(CXX) $(SHLIB_FLAGS) $(OBJECTS) $(LDFLAGS) $(CUDA_LDFLAGS) $(METAL_LDFLAGS) -o $@

bin/glimmer: native/cli.cpp lib/libglimmer.$(LIB_EXT) $(HEADERS)
	@mkdir -p bin
	$(CXX) $(CXXFLAGS) native/cli.cpp -Llib -lglimmer $(LDFLAGS) $(CUDA_LDFLAGS) $(METAL_LDFLAGS) $(RPATH_BIN) -o $@

clean:
	rm -rf build lib bin

.PHONY: all clean
