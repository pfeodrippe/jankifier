#include <jank/c_api.h>
#include <jank/error.hpp>
#include <jank/runtime/object.hpp>
#include <jank/util/cli.hpp>
#include <jank/util/try.hpp>
#include <lean/lean.h>
#include <gc/gc.h>

#include <jank_kernel.hpp>

#include <cstdio>
#include <cstdlib>
#include <string>

#ifndef JANK_DIR_STR
#define JANK_DIR_STR "/Users/pfeodrippe/dev/jank/compiler+runtime"
#endif
#ifndef LEAN_KERNEL_DIR_STR
#define LEAN_KERNEL_DIR_STR "/Users/pfeodrippe/dev/jankifier/lean-kernel"
#endif

namespace {
  bool initialized{ false };

  void register_current_thread() {
    static thread_local bool registered{ false };
    if(registered) {
      return;
    }
    GC_stack_base sb{};
    if(GC_get_stack_base(&sb) == GC_SUCCESS) {
      GC_register_my_thread(&sb);
    }
    registered = true;
  }

  void ensure_init() {
    if(initialized) {
      register_current_thread();
      return;
    }
    GC_set_all_interior_pointers(1);
    GC_init();
    GC_allow_register_threads();
    register_current_thread();
    char const *env_jank{ std::getenv("JANK_DIR") };
    char const *env_lk{ std::getenv("LEAN_KERNEL_DIR") };
    std::string const jank_dir{ (env_jank && env_jank[0]) ? env_jank : JANK_DIR_STR };
    std::string const lk_dir{ (env_lk && env_lk[0]) ? env_lk : LEAN_KERNEL_DIR_STR };
    jank_add_include_path(lk_dir.c_str());
    jank_add_include_path((jank_dir + "/include/cpp").c_str());
    jank_add_include_path((jank_dir + "/third-party/bdwgc/include").c_str());
    jank_add_include_path((jank_dir + "/third-party/folly").c_str());
    jank_add_include_path((jank_dir + "/third-party/immer").c_str());
    jank_add_include_path((jank_dir + "/third-party/cpptrace/include").c_str());
    jank_add_include_path((jank_dir + "/build/third-party/cpptrace/include").c_str());
    jank_add_include_path((jank_dir + "/third-party/isocline/include").c_str());
    jank_override_resource_dir((jank_dir + "/build").c_str());
    char const *env_mp{ std::getenv("JANK_MODULE_PATH") };
    jank::util::cli::opts.module_path =
      (env_mp && env_mp[0]) ? std::string{ env_mp }
                            : (lk_dir + "/src:" + lk_dir + "/../src");
    jank::util::cli::opts.repl_port = 7888;
    if(jank_init_dynamic_embedded(1, nullptr, 0) != 0) {
      throw std::runtime_error("jank init failed");
    }
    jank_init_core_libs();
    jank_require_c("clojure.core");
    auto const ns{ jank_read_string_c("(ns user)") };
    jank_eval(ns);
    initialized = true;
  }
}

extern "C" LEAN_EXPORT lean_object *l_jankSetModulePath(lean_object *path, lean_object * /*world*/) {
  jank::util::cli::opts.module_path = std::string{ lean_string_cstr(path) };
  return lean_io_result_mk_ok(lean_box(0));
}

extern "C" LEAN_EXPORT lean_object *l_jankEval(lean_object *code, lean_object * /*world*/) {
  std::string result;
  try {
    ensure_init();
    auto const initial_ns{ lean_kernel::current_ns_name() };
    auto const form{ jank_read_string_c(lean_string_cstr(code)) };
    auto const value{ jank_eval(form) };
    lean_kernel::capture_code(lean_string_cstr(code), initial_ns, 1);
    jank::runtime::object_ref const value_obj{ reinterpret_cast<jank::runtime::object *>(value) };
    auto const s{ value_obj.to_string() };
    result.assign(s.data(), s.size());
  } catch(jank::error_ref e) {
    jank::util::print_exception(e);
    result = "jank error";
  } catch(jank::runtime::object_ref const) {
    result = "jank error";
  } catch(std::exception const &e) {
    result = e.what();
  } catch(...) {
    result = "jank error";
  }
  return lean_io_result_mk_ok(lean_mk_string(result.c_str()));
}

extern "C" LEAN_EXPORT lean_object *lean_jank_eval(lean_object *code, lean_object *world) {
  return l_jankEval(code, world);
}

extern "C" LEAN_EXPORT lean_object *l_jankEvalFile(lean_object *path, lean_object * /*world*/) {
  std::string result;
  try {
    ensure_init();
    auto const initial_ns{ lean_kernel::current_ns_name() };
    /* Capture before evaluating, so a file can define a function and prove a
     * theorem about it in the same file. REPL calls capture after evaluation. */
    lean_kernel::capture_file(lean_string_cstr(path), initial_ns);
    auto const value{ jank_eval_file_c(lean_string_cstr(path)) };
    if(value) {
      jank::runtime::object_ref const value_obj{ reinterpret_cast<jank::runtime::object *>(value) };
      auto const s{ value_obj.to_string() };
      result.assign(s.data(), s.size());
    } else {
      result = "nil";
    }
  } catch(jank::error_ref e) {
    jank::util::print_exception(e);
    result = "jank error";
  } catch(jank::runtime::object_ref const) {
    result = "jank error";
  } catch(std::exception const &e) {
    result = e.what();
  } catch(...) {
    result = "jank error";
  }
  return lean_io_result_mk_ok(lean_mk_string(result.c_str()));
}
