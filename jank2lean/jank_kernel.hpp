#pragma once

#include <cstdint>
#include <string>
#include <vector>

#include <jank/runtime/object.hpp>

/* This header's own path: the bridge's sources, and the script that builds it, are
 * beside it (jank2lean.host). */
static constexpr char const *jank2lean_header_path{ __FILE__ };

namespace lean_kernel {
  jank::runtime::object_ref mk_const(jank::runtime::object_ref name,
                                     jank::runtime::object_ref levels);
  jank::runtime::object_ref mk_app(jank::runtime::object_ref f, jank::runtime::object_ref a);
  jank::runtime::object_ref mk_bvar(jank::runtime::object_ref n);
  jank::runtime::object_ref mk_sort(jank::runtime::object_ref level);
  jank::runtime::object_ref mk_lam(jank::runtime::object_ref name,
                                   jank::runtime::object_ref ty,
                                   jank::runtime::object_ref body);
  jank::runtime::object_ref mk_forall(jank::runtime::object_ref name,
                                      jank::runtime::object_ref ty,
                                      jank::runtime::object_ref body);
  jank::runtime::object_ref add_theorem(jank::runtime::object_ref name,
                                        jank::runtime::object_ref type,
                                        jank::runtime::object_ref proof);
  jank::runtime::object_ref lookup_def(jank::runtime::object_ref name);
  jank::runtime::object_ref cpp_raw_structs();
  /* Free C/C++ function definitions (`extern "C"`, `static`, namespaced) captured
   * from `cpp/raw` blocks, parsed via libclang with POSIX syscall lowering. */
  jank::runtime::object_ref cpp_raw_fns();
  jank::runtime::object_ref cpp_raw_fns_with_defines(jank::runtime::object_ref defines);
  /* Exact C++ source text for each struct/class captured from `cpp/raw`, keyed by
   * qualified C++ name (e.g. "ns::MyStruct"), extracted via libclang cursor extents. */
  jank::runtime::object_ref cpp_raw_struct_sources();
  /* Records the definitions in `code`, read from namespace `ns`, and returns their
   * keys. With `only_missing`, those already recorded are left as they are. */
  jank::runtime::object_ref capture_code_obj(jank::runtime::object_ref code,
                                             jank::runtime::object_ref ns,
                                             bool only_missing = false);
  /* The source file of namespace `ns` on the module path ("a.jar:b/c.jank" within a
   * JAR), or "" when it has none or comes with jank. */
  jank::runtime::object_ref module_source_path(jank::runtime::object_ref ns);
  /* Like module_source_path, including jank's own core modules (e.g. "clojure.core"). */
  jank::runtime::object_ref core_module_source_path(jank::runtime::object_ref ns);
  jank::runtime::object_ref read_source(jank::runtime::object_ref path);
  /* Whether the file was modified after this process started, so what was loaded from
   * it may not be what it says now. */
  jank::runtime::object_ref source_there(jank::runtime::object_ref path);
  jank::runtime::object_ref changed_since_start(jank::runtime::object_ref path);
  jank::runtime::object_ref analyze_code(jank::runtime::object_ref code);
  jank::runtime::object_ref eval_file_captured(jank::runtime::object_ref path);
  /* Call the 0-arg jank fn `fn` on a fresh thread with a 1 GiB stack, with the
   * caller's dynamic bindings, and return its result (or rethrow its error).
   * The translator recurses deeply on big proofs; the nREPL evaluates on
   * future threads, whose default stack is small. */
  jank::runtime::object_ref call_with_big_stack(jank::runtime::object_ref fn);
  /* Call the 0-arg jank fn `fn` and return its result, while no other thread is in
   * call_alone. */
  jank::runtime::object_ref call_alone(jank::runtime::object_ref fn);
  jank::runtime::object_ref elab(jank::runtime::object_ref code);
  /* The goals before and after each step of the proof in `code`, a request that
   * elab takes, as EDN. */
  jank::runtime::object_ref steps(jank::runtime::object_ref code);
  /* In-process interactive tactic stepping on the same Lean host (`JankHost.lean`). */
  jank::runtime::object_ref tactic_load(jank::runtime::object_ref code);
  jank::runtime::object_ref tactic_step(int64_t state_id, jank::runtime::object_ref tactic);
  jank::runtime::object_ref tactic_clear();
  /* This process's on-disk check cache use: "hits=N misses=N". */
  jank::runtime::object_ref cache_stats();

  /* Definition registry: definitions are captured as they are evaluated, so a
   * theorem call sees the live REPL definitions rather than a file snapshot. */
  std::string current_ns_name();
  void capture_code(std::string const &code, std::string const &initial_ns, uint64_t max_forms,
                    std::vector<std::string> *keys = nullptr, bool only_missing = false);
  void capture_file(std::string const &path, std::string const &initial_ns);
}
