#pragma once

#include <cstdint>
#include <string>
#include <vector>

#include <jank/runtime/object.hpp>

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
  jank::runtime::object_ref read_forms(jank::runtime::object_ref path);
  jank::runtime::object_ref check_constant(jank::runtime::object_ref name);
  jank::runtime::object_ref lookup_def(jank::runtime::object_ref name);
  jank::runtime::object_ref cpp_raw_structs();
  jank::runtime::object_ref capture_code_obj(jank::runtime::object_ref code,
                                             jank::runtime::object_ref ns);
  jank::runtime::object_ref analyze_code(jank::runtime::object_ref code);
  jank::runtime::object_ref eval_file_captured(jank::runtime::object_ref path);
  /* Call the 0-arg jank fn `fn` on a fresh thread with a 1 GiB stack, with the
   * caller's dynamic bindings, and return its result (or rethrow its error).
   * The translator recurses deeply on big proofs; the nREPL evaluates on
   * future threads, whose default stack is small. */
  jank::runtime::object_ref call_with_big_stack(jank::runtime::object_ref fn);
  jank::runtime::object_ref elab(jank::runtime::object_ref code);

  /* Definition registry: definitions are captured as they are evaluated, so a
   * theorem call sees the live REPL definitions rather than a file snapshot. */
  std::string current_ns_name();
  void capture_code(std::string const &code, std::string const &initial_ns, uint64_t max_forms,
                    std::vector<std::string> *keys = nullptr);
  void capture_file(std::string const &path, std::string const &initial_ns);
}
