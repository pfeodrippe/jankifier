#include "jank_kernel.hpp"

#include <exception>
#include <clang-c/Index.h>
#include <algorithm>
#include <functional>
#include <condition_variable>
#include <mutex>
#include <optional>
#include <regex>
#include <sstream>
#include <pthread.h>
#include <sys/stat.h>
#include <unistd.h>
#ifdef __APPLE__
#include <sys/sysctl.h>
#endif
#include <stdexcept>
#include <unordered_map>
#include <vector>

#if __has_include(<clang/Frontend/CompilerInstance.h>) && __has_include(<CppInterOp/Compatibility.h>)
  #include <clang/Frontend/CompilerInstance.h>
  #include <CppInterOp/Compatibility.h>
  #define JANK2LEAN_CLANG
#endif

#include <jank/runtime/core/make_box.hpp>
#include <jank/runtime/obj/cons.hpp>
#include <jank/runtime/obj/persistent_string.hpp>
#include <jank/runtime/obj/symbol.hpp>
#include <jank/runtime/rtti.hpp>
#include <jank/runtime/context.hpp>
#include <jank/runtime/module/loader.hpp>
#include <jank/c_api.h>
#include <jank/analyze/expression.hpp>
#include <jank/analyze/expr/call.hpp>
#include <jank/analyze/expr/case.hpp>
#include <jank/analyze/expr/cpp_builtin_operator_call.hpp>
#include <jank/analyze/expr/cpp_conversion.hpp>
#include <jank/analyze/expr/cpp_constructor_call.hpp>
#include <jank/analyze/expr/cpp_call.hpp>
#include <jank/analyze/expr/cpp_literal.hpp>
#include <jank/analyze/expr/cpp_member_access.hpp>
#include <jank/analyze/expr/cpp_member_call.hpp>
#include <jank/analyze/expr/cpp_new.hpp>
#include <jank/analyze/expr/cpp_delete.hpp>
#include <jank/analyze/expr/try.hpp>
#include <jank/analyze/expr/throw.hpp>
#include <jank/analyze/cppinterop.hpp>
#include <jank/analyze/expr/cpp_value.hpp>
#include <jank/analyze/expr/def.hpp>
#include <jank/analyze/expr/do.hpp>
#include <jank/analyze/expr/function.hpp>
#include <jank/analyze/expr/if.hpp>
#include <jank/analyze/expr/let.hpp>
#include <jank/analyze/expr/list.hpp>
#include <jank/analyze/expr/map.hpp>
#include <jank/analyze/expr/set.hpp>
#include <jank/analyze/expr/vector.hpp>
#include <jank/analyze/expr/local_reference.hpp>
#include <jank/analyze/expr/primitive_literal.hpp>
#include <jank/analyze/expr/recur.hpp>
#include <jank/analyze/expr/var_deref.hpp>
#include <jank/analyze/expr/var_ref.hpp>
#include <jank/runtime/core/seq.hpp>
#include <jank/runtime/core/meta.hpp>
#include <jank/read/lex.hpp>
#include <jank/read/parse.hpp>
#include <jank/read/source.hpp>
#include <jank/runtime/obj/persistent_vector.hpp>
#include <jank/runtime/obj/persistent_array_map.hpp>
#include <jank/runtime/obj/persistent_hash_map.hpp>

#include <lean/lean.h>

#include <cstdlib>
#include <fstream>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <vector>

extern "C" lean_object *l_String_toName(lean_object *);
extern "C" lean_object *lean_expr_mk_const(lean_object *, lean_object *);
extern "C" lean_object *lean_expr_mk_app(lean_object *, lean_object *);
extern "C" lean_object *lean_expr_mk_bvar(lean_object *);
extern "C" lean_object *lean_expr_mk_sort(lean_object *);
extern "C" lean_object *lean_expr_mk_lambda(lean_object *, lean_object *, lean_object *, uint8_t);
extern "C" lean_object *lean_expr_mk_forall(lean_object *, lean_object *, lean_object *, uint8_t);
extern "C" lean_object *lean_level_mk_zero(lean_object *);
extern "C" lean_object *lean_level_mk_succ(lean_object *);
extern "C" lean_object *lean_level_mk_param(lean_object *);

/* Lean's runtime (libleanshared). */
extern "C" void lean_initialize();
extern "C" void lean_init_task_manager();
extern "C" void lean_io_mark_end_initialization();
extern "C" void lean_initialize_thread();
extern "C" void lean_finalize_thread();

/* JankHost.lean, compiled to C and linked into this library. */
extern "C" lean_object *initialize_JankHost(uint8_t builtin);
extern "C" lean_object *jank2lean_init(lean_object *sysroot);
extern "C" lean_object *jank2lean_elab(lean_object *request);
extern "C" lean_object *jank2lean_steps(lean_object *request);
extern "C" lean_object *jank2lean_tactic_load(lean_object *request);
extern "C" lean_object *jank2lean_tactic_step(uint64_t state_id, lean_object *tactic);
extern "C" lean_object *jank2lean_tactic_clear();
extern "C" lean_object *jank2lean_cache_stats();
extern "C" lean_object *jank2lean_error_string(lean_object *error);
extern "C" lean_object *
jank2lean_add_theorem(lean_object *name, lean_object *type, lean_object *proof);

namespace {
  std::vector<lean_object *> g_exprs;

  /* Keep the source of every top-level def the host has seen, keyed by
   * "ns/name". The model builder walks this at theorem-call time, so
   * redefining a function in the REPL automatically changes the model. */
  std::unordered_map<std::string, std::string> g_defs;
  std::vector<std::string> g_cpp_raw;

  std::string ns_name(jank::runtime::ns_ref const ns) {
    auto const &s{ ns->name->name };
    return { s.data(), s.size() };
  }

  std::string current_ns() {
    if(!jank::runtime::__rt_ctx) {
      return "user";
    }
    return ns_name(jank::runtime::__rt_ctx->current_ns());
  }

  jank::runtime::obj::symbol_ref as_symbol(jank::runtime::object_ref const o) {
    return jank::runtime::dyn_cast<jank::runtime::obj::symbol>(o);
  }

  /* Store normal top-level definitions exactly as written. Macroexpansion is
   * done later by the model builder, in the definition's own namespace. This
   * keeps capture independent of the current macro environment and makes REPL
   * redefinitions overwrite the previous source. */
  std::string source_text(jank::runtime::object_ref const form, std::string const &code) {
    auto const source{ jank::runtime::object_source(form) };
    if(source.start.offset < source.end.offset && source.end.offset <= code.size()) {
      return code.substr(source.start.offset, source.end.offset - source.start.offset);
    }
    auto const printed{ form.to_code_string() };
    return { printed.data(), printed.size() };
  }

  std::string to_std(jank::runtime::object_ref const o);

  void capture_form(jank::runtime::object_ref const form, std::string const &code,
                    std::string &tracked_ns, std::vector<std::string> *keys, bool const only_missing) {
    if(form.is_nil() || !form.has_behavior(jank::runtime::object_behavior::sequence_like)) {
      return;
    }
    auto const head{ as_symbol(form.first()) };
    if(head.is_nil()) {
      return;
    }
    if(head->name == "ns") {
      auto const rest{ form.next() };
      if(!rest.is_nil()) {
        auto const name{ as_symbol(rest.first()) };
        if(!name.is_nil()) {
          tracked_ns.assign(name->name.data(), name->name.size());
        }
      }
      return;
    }
    if(head->name == "raw" && head->ns == "cpp") {
      auto const rest{ form.next() };
      if(!rest.is_nil()) {
        auto const code{ to_std(rest.first()) };
        /* A file loaded again records the same code again. */
        if(std::find(g_cpp_raw.begin(), g_cpp_raw.end(), code) == g_cpp_raw.end()) {
          g_cpp_raw.push_back(code);
        }
      }
      return;
    }
    /* What a do at the top holds is at the top, too. */
    if(head->name == "do" && head->ns.empty()) {
      for(auto rest{ form.next() }; !rest.is_nil(); rest = rest.next()) {
        capture_form(rest.first(), code, tracked_ns, keys, only_missing);
      }
      return;
    }
    if(head->name != "def" && head->name != "defn" && head->name != "defn-") {
      return;
    }
    auto const rest{ form.next() };
    if(rest.is_nil()) {
      return;
    }
    auto const name{ as_symbol(rest.first()) };
    if(name.is_nil()) {
      return;
    }
    auto const ns{ name->ns.empty() ? tracked_ns : std::string(name->ns.data(), name->ns.size()) };
    auto const key{ ns + "/" + std::string(name->name.data(), name->name.size()) };
    if(only_missing && g_defs.contains(key)) {
      return;
    }
    g_defs[key] = source_text(form, code);
    if(keys) {
      keys->push_back(key);
    }
  }

  std::string to_std(jank::runtime::object_ref const o) {
    auto const s{ o.to_string() };
    return { s.data(), s.size() };
  }

  jank::runtime::object_ref jstr(std::string_view const s) {
    return jank::runtime::make_box<jank::runtime::obj::persistent_string>(
      jtl::immutable_string{ s.data(), s.size() });
  }

  void start_lean();

  lean_object *mk_name(std::string const &s) {
    return l_String_toName(lean_mk_string(s.c_str()));
  }

  lean_object *mk_level(std::string const &s) {
    if(s == "0") {
      return lean_level_mk_zero(lean_box(0));
    }
    if(s == "1") {
      return lean_level_mk_succ(lean_level_mk_zero(lean_box(0)));
    }
    if(s.rfind("p:", 0) == 0) {
      return lean_level_mk_param(mk_name(s.substr(2)));
    }
    throw std::runtime_error("unsupported level: " + s);
  }

  lean_object *mk_levels(std::string const &s) {
    lean_object *ls{ lean_box(0) };
    if(s.empty()) {
      return ls;
    }
    std::vector<std::string> parts;
    size_t start{};
    while(start <= s.size()) {
      auto const comma{ s.find(',', start) };
      parts.push_back(s.substr(start, comma == std::string::npos ? std::string::npos : comma - start));
      if(comma == std::string::npos) {
        break;
      }
      start = comma + 1;
    }
    for(auto it{ parts.rbegin() }; it != parts.rend(); ++it) {
      auto const cell{ lean_alloc_ctor(1, 2, 0) };
      lean_ctor_set(cell, 0, mk_level(*it));
      lean_ctor_set(cell, 1, ls);
      ls = cell;
    }
    return ls;
  }

  lean_object *expr_at(std::string const &handle) {
    size_t idx{};
    try {
      idx = std::stoull(handle);
    } catch(...) {
      throw std::runtime_error("bad term handle: " + handle);
    }
    if(idx >= g_exprs.size()) {
      throw std::runtime_error("unknown term handle: " + handle);
    }
    return g_exprs[idx];
  }

  jank::runtime::object_ref store(lean_object *e) {
    g_exprs.push_back(e);
    return jstr(std::to_string(g_exprs.size() - 1));
  }

  /* When this process started, in seconds since the epoch. */
  time_t process_start_time() {
#ifdef __APPLE__
    kinfo_proc info{};
    size_t size{ sizeof(info) };
    int mib[4]{ CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid() };
    if(sysctl(mib, 4, &info, &size, nullptr, 0) == 0) {
      return info.kp_proc.p_starttime.tv_sec;
    }
#else
    struct stat s{};
    if(::stat("/proc/self", &s) == 0) {
      return s.st_ctime;
    }
#endif
    return 0;
  }

  /* The result of a finished Lean IO action (consumed), or its error thrown. */
  void check_io(lean_object *res) {
    if(lean_io_result_is_ok(res)) {
      return;
    }
    auto const e{ lean_io_result_get_error(res) };
    lean_inc(e);
    lean_dec(res);
    auto const message{ jank2lean_error_string(e) };
    std::string const out{ lean_string_cstr(message) };
    lean_dec(message);
    throw std::runtime_error(out);
  }

  void io_unit(lean_object *res) {
    check_io(res);
    lean_dec(res);
  }

  std::string io_string(lean_object *res) {
    check_io(res);
    std::string const out{ lean_string_cstr(lean_io_result_get_value(res)) };
    lean_dec(res);
    return out;
  }

  /* Lean recurses deeply, in its initializers and in elaboration, and jank calls from
   * threads whose stacks are small (nREPL's futures; std::thread has 512 KB on macOS). */
  pthread_t lean_thread(void *(*run)(void *), void *arg) {
    pthread_attr_t attr;
    pthread_attr_init(&attr);
    pthread_attr_setstacksize(&attr, 256ull * 1024ull * 1024ull);
    pthread_t thread;
    auto const rc{ pthread_create(&thread, &attr, run, arg) };
    pthread_attr_destroy(&attr);
    if(rc != 0) {
      throw std::runtime_error("can't start a thread for Lean");
    }
    return thread;
  }

  /* Starts Lean in this process, on the first check: a REPL that proves nothing
   * never pays for it. Lean's main thread must outlive every use of it, and jank's
   * callers come and go, so Lean gets a thread that initializes it and then sleeps. */
  void start_lean() {
    static std::mutex lock;
    static bool started{ false };
    std::lock_guard<std::mutex> const guard{ lock };
    if(started) {
      return;
    }
    /* Not std::promise: on Linux it needs a thread-local variable of the C++ library,
     * which code with jank's -femulated-tls doesn't find. */
    struct {
      std::mutex lock;
      std::condition_variable done;
      bool finished{ false };
      std::string error;
    } start;
    using start_t = decltype(start);
    pthread_detach(lean_thread(
      [](void *p) -> void * {
        std::string error;
        try {
          lean_initialize();
          io_unit(initialize_JankHost(1));
          lean_io_mark_end_initialization();
          lean_init_task_manager();
          io_unit(jank2lean_init(lean_mk_string(JANK2LEAN_LEAN_SYSROOT)));
        } catch(std::exception const &e) {
          error = std::string("can't start Lean: ") + e.what();
        }
        {
          auto &start{ *static_cast<start_t *>(p) };
          std::lock_guard<std::mutex> const guard{ start.lock };
          start.error = error;
          start.finished = true;
          start.done.notify_one();
        }
        while(true) {
          pause();
        }
        return nullptr;
      },
      &start));
    std::unique_lock<std::mutex> waiting{ start.lock };
    start.done.wait(waiting, [&] { return start.finished; });
    if(!start.error.empty()) {
      throw std::runtime_error(start.error);
    }
    started = true;
  }

  /* Runs `f` (a call into Lean returning a string) on a thread of its own, known to
   * Lean's runtime, and returns its result. `f` touches no jank object: jank's GC
   * doesn't know the thread. */
  std::string on_lean_thread(std::function<std::string()> const &f) {
    struct job {
      std::function<std::string()> const &f;
      std::string out;
      std::string error;
      bool failed{ false };
    };
    start_lean();
    job j{ f, {}, {} };
    auto const thread{ lean_thread(
      [](void *p) -> void * {
        auto &j{ *static_cast<job *>(p) };
        lean_initialize_thread();
        try {
          j.out = j.f();
        } catch(std::exception const &e) {
          j.error = e.what();
          j.failed = true;
        }
        lean_finalize_thread();
        return nullptr;
      },
      &j) };
    pthread_join(thread, nullptr);
    if(j.failed) {
      throw std::runtime_error(j.error);
    }
    return j.out;
  }
}

namespace lean_kernel {
  std::string current_ns_name() {
    return current_ns();
  }

  /* Calls `f` with each form of `code`, in one pass, until it returns false, and returns
   * whether all it saw could be read. (jank's read_string has the nth form, from the start.) */
  static bool each_form(std::string const &code,
                        std::function<bool(jank::runtime::object_ref)> const &f) {
    using namespace jank;
    runtime::context::binding_scope const no_file{ runtime::obj::persistent_hash_map::create_unique(
      std::make_pair(runtime::__rt_ctx->current_file_var, runtime::jank_nil)) };
    jtl::immutable_string const text{ code.data(), code.size() };
    read::lex::processor lexer{ text };
    read::parse::processor parser{ lexer.begin(), lexer.end() };
    for(auto const &form : parser) {
      if(form.is_err()) {
        return false;
      }
      if(form.expect_ok().is_some() && !f(form.expect_ok().unwrap().ptr)) {
        return true;
      }
    }
    return true;
  }

  void capture_code(std::string const &code, std::string const &initial_ns, uint64_t max_forms,
                    std::vector<std::string> *keys, bool const only_missing) {
    std::string tracked_ns{ initial_ns };
    uint64_t n{};
    try {
      each_form(code, [&](auto const form) {
        capture_form(form, code, tracked_ns, keys, only_missing);
        return ++n != max_forms;
      });
    } catch(...) {
      /* Code that can't be read: jank says why when it evaluates it. */
    }
  }

  void capture_file(std::string const &path, std::string const &initial_ns) {
    std::ifstream in{ path };
    if(!in) {
      fprintf(stderr, "capture_file: cannot open %s\n", path.c_str());
      return;
    }
    std::stringstream buf;
    buf << in.rdbuf();
    capture_code(buf.str(), initial_ns, 0);
  }

  jank::runtime::object_ref core_module_source_path(jank::runtime::object_ref ns) {
    auto const module{ to_std(ns) };
    auto const found{ jank::runtime::__rt_ctx->module_loader.find(
      module, jank::runtime::module::origin::source) };
    if(found.is_err()) {
      return jstr("");
    }
    auto const &sources{ found.expect_ok().sources };
    auto const &entry{ sources.jank.is_some() ? sources.jank : sources.cljc };
    if(entry.is_none()) {
      return jstr("");
    }
    auto const &file{ entry.unwrap() };
    std::string const path{ file.path.data(), file.path.size() };
    if(file.archive_path.is_some()) {
      auto const &jar{ file.archive_path.unwrap() };
      return jstr(std::string{ jar.data(), jar.size() } + ":" + path);
    }
    return jstr(path);
  }

  jank::runtime::object_ref module_source_path(jank::runtime::object_ref ns) {
    auto const module{ to_std(ns) };
    if(jank::runtime::module::is_core_module(module)) {
      return jstr("");
    }
    return core_module_source_path(ns);
  }

  jank::runtime::object_ref read_source(jank::runtime::object_ref path) {
    auto const file{ jank::runtime::module::loader::read_file(to_std(path)) };
    if(file.is_err()) {
      throw std::runtime_error("can't read " + to_std(path));
    }
    auto const &view{ file.expect_ok() };
    return jstr({ view.data(), view.size() });
  }

  jank::runtime::object_ref source_there(jank::runtime::object_ref path) {
    return jank::runtime::make_box(
      jank::runtime::module::loader::read_file(to_std(path)).is_ok());
  }

  jank::runtime::object_ref changed_since_start(jank::runtime::object_ref path) {
    auto file{ to_std(path) };
    if(auto const jar{ file.find(".jar:") }; jar != std::string::npos) {
      file.resize(jar + 4);
    }
    struct stat s{};
    if(::stat(file.c_str(), &s) != 0) {
      return jank::runtime::make_box(true);
    }
    return jank::runtime::make_box(s.st_mtime >= process_start_time());
  }

  jank::runtime::object_ref capture_code_obj(jank::runtime::object_ref code,
                                             jank::runtime::object_ref ns,
                                             bool const only_missing) {
    try {
      std::vector<std::string> keys;
      capture_code(to_std(code), to_std(ns), 0, &keys, only_missing);
      jank::runtime::object_ref list{};
      for(auto it{ keys.rbegin() }; it != keys.rend(); ++it) {
        list = jank::runtime::make_box<jank::runtime::obj::cons>(jstr(*it), list);
      }
      return list;
    } catch(std::exception const &e) {
      return jstr(std::string("error: ") + e.what());
    }
  }

  namespace {
    jank::runtime::object_ref ir_to_data(jank::analyze::expression_ref e);

    jank::runtime::object_ref ir_vec(
      jank::native_vector<jank::analyze::expression_ref> const &exprs) {
      auto vec{ jank::runtime::make_box<jank::runtime::obj::persistent_vector>() };
      for(auto const &e : exprs) {
        vec = vec->conj(ir_to_data(e));
      }
      return vec;
    }

    jank::runtime::object_ref ir_to_data(jank::analyze::expression_ref e) {
      using namespace jank;
      using namespace jank::runtime;
      jank::runtime::object_ref data{ obj::persistent_array_map::create_unique(
        make_box("kind"), make_box(analyze::expression_kind_str(e->kind))) };
      if(!e->form.is_nil()) {
        data = assoc(data, make_box("form"), e->form);
      }
      switch(e->kind) {
        case analyze::expression_kind::def: {
          auto const d{ static_box_cast<analyze::expr::def>(e) };
          data = assoc(data, make_box("name"), d->name);
          if(d->value.is_some()) {
            data = assoc(data, make_box("value"), ir_to_data(d->value.unwrap()));
          }
          break;
        }
        case analyze::expression_kind::function: {
          auto const f{ static_box_cast<analyze::expr::function>(e) };
          auto arities{ make_box<obj::persistent_vector>() };
          for(auto const &arity : f->arities) {
            auto params{ make_box<obj::persistent_vector>() };
            for(auto const &p : arity.params) {
              params = params->conj(p.name);
            }
            auto am{ obj::persistent_array_map::create_unique(
              make_box("params"), params,
              make_box("body"), ir_to_data(arity.body)) };
            arities = arities->conj(am);
          }
          auto const [fn_name, fn_unique_name]{
            [&](auto const &fn) -> std::pair<jtl::immutable_string, jtl::immutable_string> {
              if constexpr(requires { fn->name; }) {
                return { fn->name, fn->unique_name };
              } else if(!fn->arities.empty()) {
                return { fn->arities[0].fn_ctx->name, fn->arities[0].fn_ctx->unique_name };
              } else {
                return { {}, {} };
              }
            }(f)
          };
          data = assoc(data, make_box("name"), make_box(fn_name));
          data = assoc(data, make_box("unique_name"), make_box(fn_unique_name));
          data = assoc(data, make_box("arities"), arities);
          break;
        }
        case analyze::expression_kind::do_: {
          auto const d{ static_box_cast<analyze::expr::do_>(e) };
          data = assoc(data, make_box("body"), ir_vec(d->values));
          break;
        }
        case analyze::expression_kind::if_: {
          auto const i{ static_box_cast<analyze::expr::if_>(e) };
          data = assoc(data, make_box("condition"), ir_to_data(i->condition));
          data = assoc(data, make_box("then"), ir_to_data(i->then));
          if(i->else_.is_some()) {
            data = assoc(data, make_box("else"), ir_to_data(i->else_.unwrap()));
          }
          break;
        }
        case analyze::expression_kind::case_: {
          auto const c{ static_box_cast<analyze::expr::case_>(e) };
          data = assoc(data, make_box("value"), ir_to_data(c->value_expr));
          data = assoc(data, make_box("default"), ir_to_data(c->default_expr));
          auto pairs{ make_box<obj::persistent_vector>() };
          for(usize i{}; i < c->keys.size(); ++i) {
            auto pair{ make_box<obj::persistent_vector>() };
            pair = pair->conj(make_box(c->keys[i]));
            pair = pair->conj(ir_to_data(c->exprs[i]));
            pairs = pairs->conj(pair);
          }
          data = assoc(data, make_box("pairs"), pairs);
          data = assoc(data, make_box("shift"), make_box(c->shift));
          data = assoc(data, make_box("mask"), make_box(c->mask));
          break;
        }
        case analyze::expression_kind::let: {
          auto const l{ static_box_cast<analyze::expr::let>(e) };
          auto pairs{ make_box<obj::persistent_vector>() };
          for(auto const &p : l->pairs) {
            auto pair{ make_box<obj::persistent_vector>() };
            pair = pair->conj(p.first->name);
            pair = pair->conj(ir_to_data(p.second));
            pairs = pairs->conj(pair);
          }
          data = assoc(data, make_box("pairs"), pairs);
          data = assoc(data, make_box("body"), ir_to_data(l->body));
          data = assoc(data, make_box("loop_kind"),
                       make_box(l->loop_kind == analyze::expr::let::loop_kind::normal
                                  ? "normal"
                                  : (l->loop_kind == analyze::expr::let::loop_kind::loop_with_recur
                                       ? "loop_with_recur"
                                       : "loop_without_recur")));
          break;
        }
        case analyze::expression_kind::call: {
          auto const c{ static_box_cast<analyze::expr::call>(e) };
          data = assoc(data, make_box("source"), ir_to_data(c->source_expr));
          auto args{ make_box<obj::persistent_vector>() };
          for(auto const &a : c->arg_exprs) {
            args = args->conj(ir_to_data(a));
          }
          data = assoc(data, make_box("args"), args);
          break;
        }
        case analyze::expression_kind::cpp_call: {
          auto const c{ static_box_cast<analyze::expr::cpp_call>(e) };
          data = assoc(data, make_box("source"), ir_to_data(c->source_expr));
          auto args{ make_box<obj::persistent_vector>() };
          for(auto const &a : c->arg_exprs) {
            args = args->conj(ir_to_data(a));
          }
          data = assoc(data, make_box("args"), args);
          if(!c->function_code.empty()) {
            data = assoc(data, make_box("function_code"), make_box(c->function_code));
          }
          break;
        }
        case analyze::expression_kind::cpp_member_access: {
          auto const m{ static_box_cast<analyze::expr::cpp_member_access>(e) };
          data = assoc(data, make_box("name"), make_box(m->name));
          data = assoc(data, make_box("obj"), ir_to_data(m->obj_expr));
          break;
        }
        case analyze::expression_kind::cpp_member_call: {
          auto const m{ static_box_cast<analyze::expr::cpp_member_call>(e) };
          auto args{ make_box<obj::persistent_vector>() };
          for(auto const &a : m->arg_exprs) {
            args = args->conj(ir_to_data(a));
          }
          data = assoc(data, make_box("args"), args);
          data = assoc(data, make_box("fn_name"),
                       make_box(analyze::cppinterop::get_name(m->fn)));
          break;
        }
        case analyze::expression_kind::throw_: {
          auto const t{ static_box_cast<analyze::expr::throw_>(e) };
          if(t->value.is_some()) {
            data = assoc(data, make_box("value"), ir_to_data(t->value.unwrap()));
          }
          break;
        }
        case analyze::expression_kind::try_: {
          auto const t{ static_box_cast<analyze::expr::try_>(e) };
          data = assoc(data, make_box("body"), ir_to_data(t->body));
          auto catches{ make_box<obj::persistent_vector>() };
          for(auto const &c : t->catch_bodies) {
            jank::runtime::object_ref m{ make_box<obj::persistent_array_map>() };
            m = assoc(m, make_box("sym"), c.sym);
            m = assoc(m, make_box("catch_all"),
                      make_box(analyze::cppinterop::is_void(c.type)));
            if(!analyze::cppinterop::is_void(c.type)) {
              m = assoc(m, make_box("catch_type"),
                        jstr(analyze::cppinterop::mangle_rtti(c.type)));
            }
            m = assoc(m, make_box("body"), ir_to_data(c.body));
            catches = catches->conj(m);
          }
          data = assoc(data, make_box("catches"), catches);
          if(t->finally_body.is_some()) {
            data = assoc(data, make_box("finally"), ir_to_data(t->finally_body.unwrap()));
          }
          break;
        }
        case analyze::expression_kind::cpp_new: {
          auto const n{ static_box_cast<analyze::expr::cpp_new>(e) };
          data = assoc(data, make_box("value"), ir_to_data(n->value_expr));
          break;
        }
        case analyze::expression_kind::cpp_delete: {
          auto const d{ static_box_cast<analyze::expr::cpp_delete>(e) };
          data = assoc(data, make_box("value"), ir_to_data(d->value_expr));
          break;
        }
        case analyze::expression_kind::cpp_conversion: {
          auto const c{ static_box_cast<analyze::expr::cpp_conversion>(e) };
          data = assoc(data, make_box("value"), ir_to_data(c->value_expr));
          data = assoc(data, make_box("policy"),
                       make_box(analyze::conversion_policy_str(c->policy)));
          break;
        }
        case analyze::expression_kind::cpp_constructor_call: {
          auto const c{ static_box_cast<analyze::expr::cpp_constructor_call>(e) };
          auto args{ make_box<obj::persistent_vector>() };
          for(auto const &a : c->arg_exprs) {
            args = args->conj(ir_to_data(a));
          }
          data = assoc(data, make_box("args"), args);
          data = assoc(data, make_box("is_aggregate"), make_box(c->is_aggregate));
          break;
        }
        case analyze::expression_kind::cpp_builtin_operator_call: {
          auto const c{ static_box_cast<analyze::expr::cpp_builtin_operator_call>(e) };
          auto args{ make_box<obj::persistent_vector>() };
          for(auto const &a : c->arg_exprs) {
            args = args->conj(ir_to_data(a));
          }
          data = assoc(data, make_box("op"), make_box(static_cast<int64_t>(c->op)));
          data = assoc(data, make_box("args"), args);
          break;
        }
        case analyze::expression_kind::cpp_value: {
          auto const v{ static_box_cast<analyze::expr::cpp_value>(e) };
          data = assoc(data, make_box("value_kind"),
                       make_box(analyze::expr::cpp_value::value_kind_str(v->val_kind)));
          if(!v->form.is_nil()) {
            data = assoc(data, make_box("value_form"), v->form);
          }
          break;
        }
        case analyze::expression_kind::cpp_literal: {
          auto const l{ static_box_cast<analyze::expr::cpp_literal>(e) };
          data = assoc(data, make_box("data"), l->data);
          break;
        }
        case analyze::expression_kind::primitive_literal: {
          auto const l{ static_box_cast<analyze::expr::primitive_literal>(e) };
          data = assoc(data, make_box("data"), l->data);
          break;
        }
        case analyze::expression_kind::list: {
          auto const l{ static_box_cast<analyze::expr::list>(e) };
          auto items{ make_box<obj::persistent_vector>() };
          for(auto const &x : l->data_exprs) {
            items = items->conj(ir_to_data(x));
          }
          data = assoc(data, make_box("items"), items);
          break;
        }
        case analyze::expression_kind::vector: {
          auto const v{ static_box_cast<analyze::expr::vector>(e) };
          auto items{ make_box<obj::persistent_vector>() };
          for(auto const &x : v->data_exprs) {
            items = items->conj(ir_to_data(x));
          }
          data = assoc(data, make_box("items"), items);
          break;
        }
        case analyze::expression_kind::set: {
          auto const s{ static_box_cast<analyze::expr::set>(e) };
          auto items{ make_box<obj::persistent_vector>() };
          for(auto const &x : s->data_exprs) {
            items = items->conj(ir_to_data(x));
          }
          data = assoc(data, make_box("items"), items);
          break;
        }
        case analyze::expression_kind::map: {
          auto const m{ static_box_cast<analyze::expr::map>(e) };
          auto pairs{ make_box<obj::persistent_vector>() };
          for(auto const &p : m->data_exprs) {
            auto pair{ make_box<obj::persistent_vector>() };
            pair = pair->conj(ir_to_data(p.first));
            pair = pair->conj(ir_to_data(p.second));
            pairs = pairs->conj(pair);
          }
          data = assoc(data, make_box("pairs"), pairs);
          break;
        }
        case analyze::expression_kind::local_reference: {
          auto const r{ static_box_cast<analyze::expr::local_reference>(e) };
          data = assoc(data, make_box("name"), r->name);
          break;
        }
        case analyze::expression_kind::var_deref: {
          auto const r{ static_box_cast<analyze::expr::var_deref>(e) };
          data = assoc(data, make_box("qualified_name"), r->qualified_name);
          break;
        }
        case analyze::expression_kind::var_ref: {
          auto const r{ static_box_cast<analyze::expr::var_ref>(e) };
          data = assoc(data, make_box("qualified_name"), r->qualified_name);
          break;
        }
        case analyze::expression_kind::recur: {
          auto const r{ static_box_cast<analyze::expr::recur>(e) };
          auto args{ make_box<obj::persistent_vector>() };
          for(auto const &a : r->arg_exprs) {
            args = args->conj(ir_to_data(a));
          }
          data = assoc(data, make_box("args"), args);
          break;
        }
        default:
          break;
      }
      return data;
    }
  }

  namespace {
    struct big_stack_call {
      jank::runtime::object_ref fn;
      jank::runtime::obj::persistent_hash_map_ref bindings;
      jank::runtime::object_ref result;
      jank::runtime::object_ref error;
      bool failed{ false };
      /* Anything else it threw: a jank compile error or a C++ exception. */
      std::exception_ptr other;
      /* *1 *2 *3 *e as the callee left them (the nREPL reads results there). */
      jank::runtime::object_ref repl_vars[4];
    };

    jank::runtime::var_ref repl_var(int i) {
      static char const *names[4]{ "*1", "*2", "*3", "*e" };
      return jank::runtime::__rt_ctx->find_var("clojure.core", names[i]);
    }

    void *run_big_stack_call(void *p) {
      auto *c{ static_cast<big_stack_call *>(p) };
      jank::runtime::__rt_ctx->push_thread_bindings(c->bindings).expect_ok();
      try {
        c->result = c->fn.call();
      } catch(jank::runtime::object_ref const o) {
        c->error = o;
        c->failed = true;
      } catch(...) {
        c->other = std::current_exception();
      }
      for(int i{}; i < 4; ++i) {
        c->repl_vars[i] = repl_var(i)->deref();
      }
      jank::runtime::__rt_ctx->pop_thread_bindings();
      return nullptr;
    }
  }

  jank::runtime::object_ref call_alone(jank::runtime::object_ref fn) {
    static std::recursive_mutex lock;
    std::lock_guard<std::recursive_mutex> const guard{ lock };
    return fn.call();
  }

  jank::runtime::object_ref call_with_big_stack(jank::runtime::object_ref fn) {
    big_stack_call c{ fn, jank::runtime::__rt_ctx->get_thread_bindings(), {}, {} };
    pthread_attr_t attr;
    pthread_attr_init(&attr);
    pthread_attr_setstacksize(&attr, 1024ull * 1024ull * 1024ull);
    pthread_t thread;
    auto const rc{ pthread_create(&thread, &attr, run_big_stack_call, &c) };
    pthread_attr_destroy(&attr);
    if(rc != 0) {
      return fn.call();
    }
    pthread_join(thread, nullptr);
    for(int i{}; i < 4; ++i) {
      auto const v{ repl_var(i) };
      if(v->get_thread_binding().is_some()) {
        v->set(c.repl_vars[i]).expect_ok();
      }
    }
    if(c.failed) {
      throw c.error;
    }
    if(c.other) {
      std::rethrow_exception(c.other);
    }
    return c.result;
  }

  jank::runtime::object_ref eval_file_captured(jank::runtime::object_ref path) {
    auto const p{ to_std(path) };
    capture_file(p, current_ns_name());
    /* (Not jank_eval_file_c: it only prints what the file throws, and a run would go on
     * without the theorems that come behind it.) */
    std::cout << "[file] " << p << std::endl;
    auto const value{ jank::runtime::__rt_ctx->eval_file(p).unwrap_or(jank::runtime::jank_nil) };
    auto const s{ value.to_string() };
    std::string const out{ s.data(), s.size() };
    return jstr(out);
  }

  jank::runtime::object_ref analyze_code(jank::runtime::object_ref code) {
    try {
      auto const exprs{ jank::runtime::__rt_ctx->analyze_string(to_std(code), false) };
      jank::runtime::object_ref list{};
      for(auto it{ exprs.rbegin() }; it != exprs.rend(); ++it) {
        list = jank::runtime::make_box<jank::runtime::obj::cons>(
          ir_to_data(*it), list);
      }
      return list;
    } catch(std::exception const &e) {
      return jstr(std::string("error: ") + e.what());
    }
  }

  jank::runtime::object_ref lookup_def(jank::runtime::object_ref name) {
    auto const key{ to_std(name) };
    auto const it{ g_defs.find(key) };
    if(it == g_defs.end()) {
      return jstr("");
    }
    return jstr(it->second);
  }

  namespace {
    std::string cxstr(CXString const &s) {
      auto const c{ clang_getCString(s) };
      std::string out{ c ? c : "" };
      clang_disposeString(s);
      return out;
    }

    std::string cpp_type_keyword(std::string const &raw) {
      std::string t = raw;
      while(!t.empty() && (t.front() == ' ' || t.front() == '\t')) t.erase(t.begin());
      while(!t.empty() && (t.back() == ' ' || t.back() == '\t')) t.pop_back();
      if(t.rfind("const ", 0) == 0) {
        t = t.substr(6);
        while(!t.empty() && (t.front() == ' ' || t.front() == '\t')) t.erase(t.begin());
      }
      if(!t.empty() && t.back() == '*') {
        auto base{ t.substr(0, t.size() - 1) };
        while(!base.empty() && (base.back() == ' ' || base.back() == '\t')) {
          base.pop_back();
        }
        auto const inner{ cpp_type_keyword(base) };
        if(!inner.empty()) { return "[:ptr " + inner + "]"; }
        return "";
      }
      if(t == "double") return ":f64";
      if(t == "float") return ":f32";
      if(t == "int" || t == "int32_t") return ":i32";
      if(t == "unsigned int" || t == "uint32_t") return ":u32";
      if(t == "long" || t == "long long" || t == "int64_t" || t == "ssize_t") return ":i64";
      if(t == "unsigned long" || t == "unsigned long long" || t == "uint64_t" || t == "size_t") return ":u64";
      if(t == "short" || t == "int16_t") return ":i16";
      if(t == "unsigned short" || t == "uint16_t") return ":u16";
      if(t == "signed char" || t == "int8_t") return ":i8";
      if(t == "unsigned char" || t == "uint8_t") return ":u8";
      if(t == "char") return ":char";
      if(t == "bool") return ":bool";
      return "";
    }

    using subst_map = std::unordered_map<std::string, std::string>;

    std::string substituted_type(subst_map const &subst, std::string const &t) {
      auto const it{ subst.find(t) };
      return it == subst.end() ? t : it->second;
    }

    std::string cpp_type_of_cursor_type(CXType ct, subst_map const &subst) {
      // In a const method a field of type T is a const T.
      auto sp{ cxstr(clang_getTypeSpelling(clang_getUnqualifiedType(ct))) };
      auto k{ cpp_type_keyword(substituted_type(subst, sp)) };
      if(!k.empty()) return k;
      auto canon{ cxstr(clang_getTypeSpelling(clang_getCanonicalType(ct))) };
      return cpp_type_keyword(substituted_type(subst, canon));
    }

    std::string template_type_name(std::string const &t) {
      if(t == "double") return "Double";
      if(t == "float") return "Float";
      if(t == "int") return "Int";
      if(t == "unsigned int") return "UInt";
      if(t == "long") return "Long";
      if(t == "unsigned long") return "ULong";
      if(t == "bool") return "Bool";
      std::string out;
      for(char c : t) {
        if(std::isalnum(static_cast<unsigned char>(c))) { out += c; }
      }
      return out;
    }

    std::string cpp_qualified_name(CXCursor c) {
      std::string out{ cxstr(clang_getCursorSpelling(c)) };
      auto parent{ clang_getCursorSemanticParent(c) };
      while(clang_getCursorKind(parent) == CXCursor_Namespace) {
        auto const n{ cxstr(clang_getCursorSpelling(parent)) };
        if(!n.empty()) { out = n + "::" + out; }
        parent = clang_getCursorSemanticParent(parent);
      }
      return out;
    }

    std::string edn_string(std::string const &s) {
      std::string out{ "\"" };
      for(char const c : s) {
        if(c == '"' || c == '\\') { out += '\\'; }
        out += (c == '\n' ? ' ' : c);
      }
      return out + "\"";
    }

    struct raw_struct {
      std::string name;
      std::string cpp_name;
      std::vector<std::string> bases;
      std::vector<std::pair<std::string, std::string>> fields;
      std::vector<std::string> methods;
      bool has_destructor{ false };
    };

    std::vector<CXCursor> cursor_children(CXCursor c) {
      std::vector<CXCursor> out;
      clang_visitChildren(c, [](CXCursor ch, CXCursor, CXClientData d) {
        static_cast<std::vector<CXCursor> *>(d)->push_back(ch);
        return CXChildVisit_Continue;
      }, &out);
      return out;
    }

    std::vector<std::string> range_tokens(CXTranslationUnit tu, CXSourceRange rng) {
      CXToken *tokens{};
      unsigned n{};
      clang_tokenize(tu, rng, &tokens, &n);
      std::vector<std::string> ts;
      ts.reserve(n);
      for(unsigned i{}; i < n; ++i) {
        ts.push_back(cxstr(clang_getTokenSpelling(tu, tokens[i])));
      }
      clang_disposeTokens(tu, tokens, n);
      return ts;
    }

    // What the body of a C++ method says, as data for jank2lean.runtime/cpp->lean:
    //   [:if c a b]  [:let :i32 "x" init body]  [:add :i32 a b]  [:const :u8 "255"]
    // A body is read only if all of it has the same value in the model: return, if, variables
    // that never change, and sums and questions on numbers. Types, constants and conversions
    // are clang's own. Anything else (a loop, an assignment, a call) is refused, and `why` says
    // what it was.
    struct body_reader {
      struct loop_const_entry {
        CXCursor decl;
        __int128 val;
      };
      CXTranslationUnit tu;
      subst_map const &subst;
      std::string why;
      std::vector<loop_const_entry> loop_consts{};
      bool allow_calls{ false };
      std::unordered_set<std::string> timespec_vars{};

      std::optional<__int128> find_loop_const(CXCursor ref) const {
        if(clang_Cursor_isNull(ref)) { return std::nullopt; }
        for(auto it = loop_consts.rbegin(); it != loop_consts.rend(); ++it) {
          if(clang_equalCursors(it->decl, ref)) { return it->val; }
        }
        return std::nullopt;
      }

      void set_loop_const(CXCursor decl, __int128 val) {
        for(auto &e : loop_consts) {
          if(clang_equalCursors(e.decl, decl)) {
            e.val = val;
            return;
          }
        }
        loop_consts.push_back({ decl, val });
      }

      void erase_loop_const(CXCursor decl) {
        for(auto it = loop_consts.begin(); it != loop_consts.end(); ++it) {
          if(clang_equalCursors(it->decl, decl)) {
            loop_consts.erase(it);
            return;
          }
        }
      }

      std::string no(std::string const &what) {
        if(why.empty()) { why = what; }
        return "";
      }

      std::string fn_type(CXType ct) const {
        if(allow_calls) {
          auto const canon{ clang_getCanonicalType(ct) };
          if(canon.kind == CXType_Void) { return ":nil"; }
          if(canon.kind == CXType_Pointer) {
            auto const pt{ clang_getUnqualifiedType(clang_getPointeeType(canon)) };
            if(pt.kind == CXType_Char_S || pt.kind == CXType_Char_U) { return ":string"; }
          }
        }
        return cpp_type_of_cursor_type(ct, subst);
      }

      static std::string unescape_c_string_token(std::string const &tok) {
        if(tok.size() < 2 || tok.front() != '"' || tok.back() != '"') { return ""; }
        std::string out;
        for(size_t i = 1; i + 1 < tok.size(); ++i) {
          if(tok[i] == '\\' && i + 2 < tok.size()) {
            ++i;
            switch(tok[i]) {
              case 'n': out += '\n'; break;
              case 'r': out += '\r'; break;
              case 't': out += '\t'; break;
              case '\\': out += '\\'; break;
              case '"': out += '"'; break;
              case '0': out += '\0'; break;
              default: out += tok[i]; break;
            }
          } else {
            out += tok[i];
          }
        }
        return out;
      }

      static bool is_int(std::string const &t) {
        return t == ":i8" || t == ":i16" || t == ":i32" || t == ":i64" ||
               t == ":u8" || t == ":u16" || t == ":u32" || t == ":u64";
      }
      static bool is_float(std::string const &t) { return t == ":f32" || t == ":f64"; }
      static bool is_signed(std::string const &t) { return t[1] == 'i'; }
      static int bits(std::string const &t) { return std::stoi(t.substr(2)); }

      // Every value of `from` is one of `to`, too.
      static bool keeps_values(std::string const &from, std::string const &to) {
        if(!is_int(to)) { return false; }
        if(from == ":bool") { return true; }
        if(!is_int(from)) { return false; }
        if(is_signed(from) == is_signed(to)) { return bits(from) <= bits(to); }
        return is_signed(to) && bits(from) < bits(to);
      }

      static bool fits(__int128 const v, std::string const &t) {
        if(t == ":bool") { return v == 0 || v == 1; }
        auto const one{ static_cast<__int128>(1) };
        if(is_signed(t)) {
          return v >= -(one << (bits(t) - 1)) && v < (one << (bits(t) - 1));
        }
        return v >= 0 && v < (one << bits(t));
      }

      static std::string constant_text(std::string const &t, __int128 v) {
        if(t == ":bool") { return v ? "[:const :bool \"true\"]" : "[:const :bool \"false\"]"; }
        bool const negative{ v < 0 };
        std::string digits;
        do {
          auto const d{ static_cast<int>(v % 10) };
          digits.insert(digits.begin(), static_cast<char>('0' + (d < 0 ? -d : d)));
          v /= 10;
        } while(v != 0);
        return "[:const " + t + " \"" + (negative ? "-" : "") + digits + "\"]";
      }

      static std::string node(std::string const &op, std::string const &t,
                              std::string const &a, std::string const &b) {
        if(a.empty() || b.empty()) { return ""; }
        return "[" + op + " " + t + " " + a + " " + b + "]";
      }

      static bool is_cast(CXCursorKind const k) {
        return k == CXCursor_ParenExpr || k == CXCursor_UnexposedExpr ||
               k == CXCursor_CStyleCastExpr || k == CXCursor_CXXStaticCastExpr ||
               k == CXCursor_CXXFunctionalCastExpr;
      }

      // The expressions right below c, without the names of types.
      static std::vector<CXCursor> parts(CXCursor c) {
        std::vector<CXCursor> out;
        for(auto const &ch : cursor_children(c)) {
          auto const k{ clang_getCursorKind(ch) };
          if(k != CXCursor_TypeRef && k != CXCursor_NamespaceRef && k != CXCursor_TemplateRef) {
            out.push_back(ch);
          }
        }
        return out;
      }

      // The type of an expression. In a template clang leaves the type of a sum open.
      std::string type(CXCursor c) {
        auto const t{ fn_type(clang_getCursorType(c)) };
        if(!t.empty() || subst.empty()) { return t; }
        auto const k{ clang_getCursorKind(c) };
        auto const ps{ parts(c) };
        if(k == CXCursor_ParenExpr && ps.size() == 1) { return type(ps[0]); }
        if(k == CXCursor_UnaryOperator && ps.size() == 1) { return type(ps[0]); }
        if(k == CXCursor_BinaryOperator && ps.size() == 2) {
          auto const op{ clang_getCursorBinaryOperatorKind(c) };
          if(op >= CXBinaryOperator_LT && op <= CXBinaryOperator_NE) { return ":bool"; }
          if(op == CXBinaryOperator_LAnd || op == CXBinaryOperator_LOr) { return ":bool"; }
          auto const l{ constant(ps[0]) ? type(ps[1]) : type(ps[0]) };
          auto const r{ constant(ps[1]) ? l : type(ps[1]) };
          // Smaller numbers would be made int first, which a template doesn't show.
          return (l == r && (is_float(l) || (is_int(l) && bits(l) >= 32))) ? l : "";
        }
        return "";
      }

      static bool is_trivial_cpp_raw_record(CXType ct) {
        auto const canon{ clang_getCanonicalType(ct) };
        if(canon.kind != CXType_Record) { return false; }
        auto const decl{ clang_getTypeDeclaration(canon) };
        if(clang_Cursor_isNull(decl)) { return false; }
        auto const loc{ clang_getCursorLocation(decl) };
        CXFile file{};
        unsigned line{}, col{}, off{};
        clang_getFileLocation(loc, &file, &line, &col, &off);
        if(cxstr(clang_getFileName(file)).find("cpp_raw_input.cpp") == std::string::npos) {
          return false;
        }
        for(auto const &ch : cursor_children(decl)) {
          auto const ck{ clang_getCursorKind(ch) };
          if(ck == CXCursor_Constructor || ck == CXCursor_Destructor) { return false; }
        }
        return true;
      }

      static bool is_stateless_method(CXCursor m) {
        if(clang_getCursorKind(m) != CXCursor_CXXMethod) { return false; }
        if(clang_CXXMethod_isVirtual(m)) { return false; }
        std::function<bool(CXCursor)> uses_this = [&](CXCursor cur) -> bool {
          auto const k{ clang_getCursorKind(cur) };
          if(k == CXCursor_CXXThisExpr || k == CXCursor_MemberRefExpr) { return true; }
          if(k == CXCursor_DeclRefExpr) {
            auto const r{ clang_getCursorReferenced(cur) };
            if(!clang_Cursor_isNull(r) && clang_getCursorKind(r) == CXCursor_FieldDecl) {
              return true;
            }
          }
          for(auto const &ch : cursor_children(cur)) {
            if(uses_this(ch)) { return true; }
          }
          return false;
        };
        return !uses_this(m);
      }

      // Nothing in c changes anything, so that its value is all there is to it.
      static bool only_a_value(CXCursor c) {
        auto const k{ clang_getCursorKind(c) };
        if(k == CXCursor_CallExpr || k == CXCursor_CompoundAssignOperator ||
           k == CXCursor_CXXThrowExpr || k == CXCursor_CXXNewExpr ||
           k == CXCursor_CXXDeleteExpr || k == CXCursor_LambdaExpr || k == CXCursor_StmtExpr) {
          return false;
        }
        if(k == CXCursor_BinaryOperator) {
          auto const op{ clang_getCursorBinaryOperatorKind(c) };
          if(op >= CXBinaryOperator_Assign || op == CXBinaryOperator_Invalid) { return false; }
        }
        if(k == CXCursor_UnaryOperator) {
          auto const op{ clang_getCursorUnaryOperatorKind(c) };
          if(op != CXUnaryOperator_Plus && op != CXUnaryOperator_Minus &&
             op != CXUnaryOperator_Not && op != CXUnaryOperator_LNot) {
            return false;
          }
        }
        for(auto const &ch : cursor_children(c)) {
          if(!only_a_value(ch)) { return false; }
        }
        return true;
      }

      // The value of c, if clang knows it already: 0x1F, -1, 9223372036854775807 - 1,
      // or a compile-time bounded for-loop index variable.
      static CXCursor strip_casts(CXCursor c) {
        while(is_cast(clang_getCursorKind(c))) {
          auto const ps{ parts(c) };
          if(ps.size() != 1) { break; }
          c = ps[0];
        }
        return c;
      }

      std::optional<__int128> constant(CXCursor c) {
        auto const t{ cpp_type_of_cursor_type(clang_getCursorType(c), subst) };
        if(!is_int(t) && t != ":bool") { return std::nullopt; }
        auto const inner{ strip_casts(c) };
        if(clang_getCursorKind(inner) == CXCursor_DeclRefExpr && !loop_consts.empty()) {
          if(auto const v{ find_loop_const(clang_getCursorReferenced(inner)) }) {
            if(fits(*v, t)) { return *v; }
            return std::nullopt;
          }
        }
        auto const k{ clang_getCursorKind(c) };
        if(!subst.empty() && k != CXCursor_IntegerLiteral && k != CXCursor_CXXBoolLiteralExpr) {
          auto const ps{ parts(c) };
          if(k == CXCursor_UnaryOperator && ps.size() == 1 &&
             clang_getCursorUnaryOperatorKind(c) == CXUnaryOperator_Minus && is_signed(t)) {
            if(auto const v{ constant(ps[0]) }) { return -*v; }
          }
          return std::nullopt;
        }
        if(!only_a_value(c)) { return std::nullopt; }
        auto const r{ clang_Cursor_Evaluate(c) };
        if(!r) { return std::nullopt; }
        std::optional<__int128> v;
        if(clang_EvalResult_getKind(r) == CXEval_Int) {
          v = clang_EvalResult_isUnsignedInt(r)
                ? static_cast<__int128>(clang_EvalResult_getAsUnsigned(r))
                : static_cast<__int128>(clang_EvalResult_getAsLongLong(r));
        }
        clang_EvalResult_dispose(r);
        if(v && !fits(*v, t)) { return std::nullopt; }
        return v;
      }

      // c as a number of type t, when it is one: of that type, a constant, or a number of that
      // type that was only made wider. Empty, without a reason, when it isn't.
      std::string as(CXCursor c, std::string const &t) {
        if(auto const v{ constant(c) }) {
          if(is_float(t)) { return "[:const " + t + " " + std::to_string(static_cast<long long>(*v)) + "]"; }
          return ((is_int(t) || t == ":bool") && fits(*v, t)) ? constant_text(t, *v) : "";
        }
        auto const own{ type(c) };
        if(!own.empty() && own == t) { return expr(c); }
        auto const ps{ parts(c) };
        if(is_cast(clang_getCursorKind(c)) && ps.size() == 1 && !own.empty() &&
           keeps_values(type(ps[0]), own)) {
          return as(ps[0], t);
        }
        return "";
      }

      // c, cut to the last bits(t) bits. Sums don't care whether that is done before or after.
      std::string cut_to(CXCursor c, std::string const &t) {
        auto const own{ type(c) };
        if(own == t) { return expr(c); }
        if(!is_int(own) || bits(own) < bits(t)) { return ""; }
        auto const k{ clang_getCursorKind(c) };
        auto const ps{ parts(c) };
        if(auto const v{ constant(c) }) {
          auto const all{ static_cast<__int128>(1) << bits(t) };
          auto rest{ *v % all };
          if(rest < 0) { rest += all; }
          return constant_text(t, fits(rest, t) ? rest : rest - all);
        }
        if(is_cast(k) && ps.size() == 1) { return cut_to(ps[0], t); }
        if(k == CXCursor_UnaryOperator && ps.size() == 1) {
          auto const op{ clang_getCursorUnaryOperatorKind(c) };
          auto const a{ cut_to(ps[0], t) };
          if(a.empty()) { return ""; }
          if(op == CXUnaryOperator_Minus) { return "[:neg " + t + " " + a + "]"; }
          if(op == CXUnaryOperator_Not) { return "[:bnot " + t + " " + a + "]"; }
          return op == CXUnaryOperator_Plus ? a : "";
        }
        if(k == CXCursor_BinaryOperator && ps.size() == 2) {
          std::string op;
          switch(clang_getCursorBinaryOperatorKind(c)) {
            case CXBinaryOperator_Add: op = ":add"; break;
            case CXBinaryOperator_Sub: op = ":sub"; break;
            case CXBinaryOperator_Mul: op = ":mul"; break;
            case CXBinaryOperator_And: op = ":band"; break;
            case CXBinaryOperator_Or: op = ":bor"; break;
            case CXBinaryOperator_Xor: op = ":bxor"; break;
            default: return "";
          }
          return node(op, t, cut_to(ps[0], t), cut_to(ps[1], t));
        }
        return "";
      }

      std::string truth(CXCursor c) {
        auto const t{ type(c) };
        if(t == ":bool") { return expr(c); }
        if(is_int(t)) { return node(":ne", t, expr(c), constant_text(t, 0)); }
        return no("a condition that is neither a bool nor a whole number");
      }

      // The type two numbers had before C++ made them the same: for 200 < b with a uint8_t b
      // that is uint8_t.
      std::string compared(std::string const &op, CXCursor l, CXCursor r) {
        for(auto const &side : { l, r }) {
          auto c{ side };
          while(is_cast(clang_getCursorKind(c)) && parts(c).size() == 1) {
            c = parts(c)[0];
            auto const t{ type(c) };
            if(t.empty()) { break; }
            auto const before{ why };
            auto const both{ node(op, t, as(l, t), as(r, t)) };
            if(!both.empty()) { return both; }
            why = before;
          }
        }
        auto const t{ constant(l) ? type(r) : type(l) };
        if(!is_int(t) && !is_float(t) && t != ":bool") {
          return no("a comparison of what isn't a number");
        }
        auto const both{ node(op, t, as(l, t), as(r, t)) };
        return both.empty() ? no("a comparison of numbers of two types") : both;
      }

      std::string converted(CXCursor c, CXCursor from) {
        auto const t{ type(c) };
        auto const s{ type(from) };
        if(t.empty() || s.empty()) {
          return no("a value of type " + cxstr(clang_getTypeSpelling(clang_getCursorType(c))));
        }
        if(s == t) { return expr(from); }
        if(t == ":bool" && is_int(s)) { return truth(from); }
        if(is_int(t) && s == ":bool") {
          auto const p{ expr(from) };
          return p.empty() ? "" : "[:if " + p + " " + constant_text(t, 1) + " " + constant_text(t, 0) + "]";
        }
        if(is_float(t) && constant(from)) { return as(from, t); }
        if(is_int(t) && is_int(s)) {
          // (uint32_t)(-(int32_t)n) is -n in uint32_t.
          auto const before{ why };
          auto const r{ keeps_values(s, t) ? "" : cut_to(from, t) };
          if(!r.empty()) { return r; }
          why = before;
          auto const v{ expr(from) };
          return v.empty() ? "" : "[:int " + t + " " + s + " " + v + "]";
        }
        return no("a conversion from " + s.substr(1) + " to " + t.substr(1));
      }

      std::string expr(CXCursor c) {
        auto const t{ type(c) };
        if(auto const v{ constant(c) }) { return constant_text(t, *v); }
        auto const k{ clang_getCursorKind(c) };
        auto const ps{ parts(c) };
        if(is_cast(k)) {
          if(ps.size() != 1) { return no("an expression clang gives no name"); }
          return converted(c, ps[0]);
        }
        if(k == CXCursor_FloatingLiteral) {
          auto const ts{ range_tokens(tu, clang_getCursorExtent(c)) };
          auto s{ ts.empty() ? std::string{} : ts[0] };
          while(!s.empty() && std::string{ "fFlL" }.find(s.back()) != std::string::npos) { s.pop_back(); }
          static std::regex const plain{ "[0-9]+\\.[0-9]+([eE][-+]?[0-9]+)?" };
          if(!is_float(t) || !std::regex_match(s, plain)) { return no("the number " + s); }
          return "[:const " + t + " \"" + s + "\"]";
        }
        if(allow_calls && k == CXCursor_StringLiteral) {
          auto const ts{ range_tokens(tu, clang_getCursorExtent(c)) };
          std::string s;
          for(auto const &tok : ts) { s += unescape_c_string_token(tok); }
          return "[:str :string " + edn_string(s) + "]";
        }
        if(allow_calls && (k == CXCursor_CXXNullPtrLiteralExpr || k == CXCursor_GNUNullExpr)) {
          return "[:str :string \"\"]";
        }
        if(k == CXCursor_DeclRefExpr) {
          auto const name{ cxstr(clang_getCursorSpelling(c)) };
          auto const ref{ clang_getCursorReferenced(c) };
          auto const rk{ clang_getCursorKind(ref) };
          if(allow_calls && name == "__jank2lean_errno_var") {
            return "[:call :i32 \"posix_errno\"]";
          }
          if((rk != CXCursor_ParmDecl && rk != CXCursor_VarDecl) ||
             clang_getCursorLinkage(ref) != CXLinkage_NoLinkage) {
            return no("the name " + name + ", neither a parameter nor a variable of the method");
          }
          if(t.empty()) { return no(name + ", of a type the model doesn't have"); }
          return "[:name " + t + " \"" + name + "\"]";
        }
        if(k == CXCursor_MemberRefExpr) {
          auto const name{ cxstr(clang_getCursorSpelling(c)) };
          if(allow_calls && ps.size() == 1) {
            auto const base{ strip_casts(ps[0]) };
            if(clang_getCursorKind(base) == CXCursor_DeclRefExpr) {
              auto const bname{ cxstr(clang_getCursorSpelling(base)) };
              if(timespec_vars.find(bname) != timespec_vars.end()) {
                if(name == "tv_sec") {
                  return "[:call :i64 \"posix_ns_to_sec\" [:name :i64 \"" + bname + "__ns\"]]";
                }
                if(name == "tv_nsec") {
                  return "[:call :i64 \"posix_ns_to_nsec\" [:name :i64 \"" + bname + "__ns\"]]";
                }
              }
            }
          }
          // Without a part it is the object's own: x, not other.x.
          if(ps.size() > 1 || (ps.size() == 1 && clang_getCursorKind(ps[0]) != CXCursor_CXXThisExpr)) {
            return no("the field " + name + " of another object");
          }
          if(t.empty()) { return no("the field " + name + ", of a type the model doesn't have"); }
          return "[:field " + t + " \"" + name + "\"]";
        }
        if(k == CXCursor_UnaryOperator && ps.size() == 1) {
          auto const op{ clang_getCursorUnaryOperatorKind(c) };
          if(op == CXUnaryOperator_LNot) {
            auto const p{ truth(ps[0]) };
            return p.empty() ? "" : "[:not :bool " + p + "]";
          }
          auto const a{ (op == CXUnaryOperator_Minus || op == CXUnaryOperator_Not ||
                         op == CXUnaryOperator_Plus) && !t.empty() ? as(ps[0], t) : "" };
          if(a.empty()) { return no("the operator " + cxstr(clang_getUnaryOperatorKindSpelling(op))); }
          if(op == CXUnaryOperator_Minus) { return "[:neg " + t + " " + a + "]"; }
          if(op == CXUnaryOperator_Not) { return is_int(t) ? "[:bnot " + t + " " + a + "]" : no("~"); }
          return a;
        }
        if(k == CXCursor_ConditionalOperator && ps.size() == 3) {
          if(t.empty()) { return no("a value of a type the model doesn't have"); }
          auto const p{ truth(ps[0]) };
          auto const a{ as(ps[1], t) };
          auto const b{ as(ps[2], t) };
          if(p.empty() || a.empty() || b.empty()) { return no("the parts of a ?:"); }
          return "[:if " + p + " " + a + " " + b + "]";
        }
        if(k == CXCursor_BinaryOperator && ps.size() == 2) { return sum(c, t, ps[0], ps[1]); }
        auto const sp{ cxstr(clang_getCursorKindSpelling(k)) };
        if(k == CXCursor_CallExpr) {
          if(allow_calls) { return call_expr(c); }
          return no("a call of " + cxstr(clang_getCursorSpelling(c)));
        }
        return no("an expression that isn't read (" + sp + ")");
      }

      std::string as_int_arg(CXCursor c, std::string const &target_t) {
        auto const direct{ as(c, target_t) };
        if(!direct.empty()) { return direct; }
        auto const s{ type(c) };
        if(is_int(s)) {
          auto const v{ expr(c) };
          if(!v.empty()) { return "[:int " + target_t + " " + s + " " + v + "]"; }
        }
        return "";
      }

      std::string as_string_arg(CXCursor c) {
        auto const inner{ strip_casts(c) };
        if(auto const v{ constant(inner) }) {
          if(*v == 0) { return "[:str :string \"\"]"; }
        }
        if(clang_getCursorKind(inner) == CXCursor_CXXNullPtrLiteralExpr ||
           clang_getCursorKind(inner) == CXCursor_GNUNullExpr) {
          return "[:str :string \"\"]";
        }
        if(type(inner) == ":string") { return expr(inner); }
        return "";
      }

      bool extract_buf_slice(CXCursor c, std::string &buf_edn, std::string &off_edn) {
        auto const inner{ strip_casts(c) };
        if(clang_getCursorKind(inner) == CXCursor_BinaryOperator &&
           clang_getCursorBinaryOperatorKind(inner) == CXBinaryOperator_Add) {
          auto const ps{ parts(inner) };
          if(ps.size() == 2) {
            if(type(strip_casts(ps[0])) == ":string" && is_int(type(ps[1]))) {
              buf_edn = expr(strip_casts(ps[0]));
              off_edn = as_int_arg(ps[1], ":i64");
              return !buf_edn.empty() && !off_edn.empty();
            }
            if(type(strip_casts(ps[1])) == ":string" && is_int(type(ps[0]))) {
              buf_edn = expr(strip_casts(ps[1]));
              off_edn = as_int_arg(ps[0], ":i64");
              return !buf_edn.empty() && !off_edn.empty();
            }
          }
        }
        buf_edn = as_string_arg(inner);
        off_edn.clear();
        return !buf_edn.empty();
      }

      bool parse_clock_gettime_stmt(CXCursor c, std::string &ts_var, std::string &clk_edn) {
        if(clang_getCursorKind(c) != CXCursor_CallExpr) { return false; }
        auto const ref{ clang_getCursorReferenced(c) };
        auto const cname{ clang_Cursor_isNull(ref)
                            ? cxstr(clang_getCursorSpelling(c))
                            : cpp_qualified_name(ref) };
        if(cname != "clock_gettime") { return false; }
        auto const nargs{ clang_Cursor_getNumArguments(c) };
        if(nargs != 2) { return false; }
        auto const a0{ clang_Cursor_getArgument(c, 0) };
        auto const a1{ strip_casts(clang_Cursor_getArgument(c, 1)) };
        if(clang_getCursorKind(a1) != CXCursor_UnaryOperator ||
           clang_getCursorUnaryOperatorKind(a1) != CXUnaryOperator_AddrOf) { return false; }
        auto const ups{ parts(a1) };
        if(ups.size() != 1) { return false; }
        auto const target{ strip_casts(ups[0]) };
        if(clang_getCursorKind(target) != CXCursor_DeclRefExpr) { return false; }
        auto const nm{ cxstr(clang_getCursorSpelling(target)) };
        if(timespec_vars.find(nm) == timespec_vars.end()) { return false; }
        clk_edn = as_int_arg(a0, ":i64");
        if(clk_edn.empty()) { return false; }
        ts_var = nm;
        return true;
      }

      std::string as_optval_int_arg(CXCursor c) {
        auto const inner{ strip_casts(c) };
        if(clang_getCursorKind(inner) == CXCursor_UnaryOperator &&
           clang_getCursorUnaryOperatorKind(inner) == CXUnaryOperator_AddrOf) {
          auto const ups{ parts(inner) };
          if(ups.size() == 1) {
            return as_int_arg(ups[0], ":i64");
          }
        }
        if(auto const v{ constant(inner) }) {
          if(*v == 0) { return "[:const :i64 \"0\"]"; }
        }
        if(clang_getCursorKind(inner) == CXCursor_CXXNullPtrLiteralExpr ||
           clang_getCursorKind(inner) == CXCursor_GNUNullExpr) {
          return "[:const :i64 \"0\"]";
        }
        return "";
      }

      std::string call_expr(CXCursor c) {
        auto const ref{ clang_getCursorReferenced(c) };
        auto const cname{ clang_Cursor_isNull(ref)
                            ? cxstr(clang_getCursorSpelling(c))
                            : cpp_qualified_name(ref) };
        auto const nargs{ clang_Cursor_getNumArguments(c) };
        auto arg = [&](int i) -> CXCursor {
          return clang_Cursor_getArgument(c, static_cast<unsigned>(i));
        };
        if(cname == "open" && (nargs == 2 || nargs == 3)) {
          auto const p{ as_string_arg(arg(0)) };
          auto const fl{ as_int_arg(arg(1), ":i64") };
          auto const md{ nargs == 3 ? as_int_arg(arg(2), ":i64") : std::string("[:const :i64 \"0\"]") };
          if(p.empty() || fl.empty() || md.empty()) { return no("arguments to open"); }
          return "[:call :i32 \"posix_open\" " + p + " " + fl + " " + md + "]";
        }
        if(cname == "write" && nargs == 3) {
          auto const fd{ as_int_arg(arg(0), ":i64") };
          std::string buf, off;
          auto const cnt{ as_int_arg(arg(2), ":i64") };
          if(fd.empty() || !extract_buf_slice(arg(1), buf, off) || cnt.empty()) {
            return no("arguments to write");
          }
          if(!off.empty()) {
            return "[:call :i64 \"posix_write_slice\" " + fd + " " + buf + " " + off + " " + cnt + "]";
          }
          return "[:call :i64 \"posix_write\" " + fd + " " + buf + " " + cnt + "]";
        }
        if(cname == "pwrite" && nargs == 4) {
          auto const fd{ as_int_arg(arg(0), ":i64") };
          std::string buf, off;
          auto const cnt{ as_int_arg(arg(2), ":i64") };
          auto const foff{ as_int_arg(arg(3), ":i64") };
          if(fd.empty() || !extract_buf_slice(arg(1), buf, off) || cnt.empty() || foff.empty()) {
            return no("arguments to pwrite");
          }
          if(!off.empty()) {
            return "[:call :i64 \"posix_pwrite_slice\" " + fd + " " + buf + " " + off + " " + cnt + " " + foff + "]";
          }
          return "[:call :i64 \"posix_pwrite\" " + fd + " " + buf + " " + cnt + " " + foff + "]";
        }
        // Fixed-arity standard POSIX syscalls (data-driven table; only varargs/pointer-slice/timespec are special above).
        struct posix_sig { char const *c_name; char const *model_name; char const *ret; std::initializer_list<char const *> args; };
        static posix_sig const k_posix_table[] = {
          { "fsync",     "posix_fsync",     ":i32", { ":i64" } },
          { "fdatasync", "posix_fdatasync", ":i32", { ":i64" } },
          { "ftruncate", "posix_ftruncate", ":i32", { ":i64", ":i64" } },
          { "close",     "posix_close",     ":i32", { ":i64" } },
          { "rename",    "posix_rename",    ":i32", { ":string", ":string" } },
          { "unlink",    "posix_unlink",    ":i32", { ":string" } },
          { "mkdir",     "posix_mkdir",     ":i32", { ":string", ":i64" } },
          { "access",    "posix_access",    ":i32", { ":string", ":i64" } },
          { "socket",    "posix_socket",    ":i32", { ":i64", ":i64", ":i64" } },
          { "connect",   "posix_connect",   ":i32", { ":i64", ":string", ":i64" } },
          { "usleep",    "posix_usleep",    ":i32", { ":i64" } },
          { "strlen",    "posix_strlen",    ":u64", { ":string" } },
        };
        for(auto const &ps : k_posix_table) {
          if(cname == ps.c_name && nargs == static_cast<int>(ps.args.size())) {
            std::string args_edn;
            int idx = 0;
            for(char const *pt : ps.args) {
              auto const av{ std::string(pt) == ":string" ? as_string_arg(arg(idx)) : as_int_arg(arg(idx), pt) };
              if(av.empty()) { return no(std::string("arguments to ") + ps.c_name); }
              args_edn += " " + av;
              ++idx;
            }
            return std::string("[:call ") + ps.ret + " \"" + ps.model_name + "\"" + args_edn + "]";
          }
        }
        if(cname == "fcntl" && (nargs == 2 || nargs == 3)) {
          auto const fd{ as_int_arg(arg(0), ":i64") };
          auto const cmd{ as_int_arg(arg(1), ":i64") };
          auto const a{ nargs == 3 ? as_int_arg(arg(2), ":i64") : std::string("[:const :i64 \"0\"]") };
          if(fd.empty() || cmd.empty() || a.empty()) { return no("arguments to fcntl"); }
          return "[:call :i32 \"posix_fcntl\" " + fd + " " + cmd + " " + a + "]";
        }
        if(cname == "send" && nargs == 4) {
          auto const fd{ as_int_arg(arg(0), ":i64") };
          std::string buf, off;
          auto const len{ as_int_arg(arg(2), ":i64") };
          auto const fl{ as_int_arg(arg(3), ":i64") };
          if(fd.empty() || !extract_buf_slice(arg(1), buf, off) || len.empty() || fl.empty()) {
            return no("arguments to send");
          }
          if(!off.empty()) {
            return "[:call :i64 \"posix_send_slice\" " + fd + " " + buf + " " + off + " " + len + " " + fl + "]";
          }
          return "[:call :i64 \"posix_send\" " + fd + " " + buf + " " + len + " " + fl + "]";
        }
        if(cname == "sendto" && nargs == 6) {
          auto const fd{ as_int_arg(arg(0), ":i64") };
          std::string buf, off;
          auto const len{ as_int_arg(arg(2), ":i64") };
          auto const fl{ as_int_arg(arg(3), ":i64") };
          auto const dst{ as_string_arg(arg(4)) };
          if(fd.empty() || !extract_buf_slice(arg(1), buf, off) || len.empty() || fl.empty() || dst.empty()) {
            return no("arguments to sendto");
          }
          if(!off.empty()) {
            return "[:call :i64 \"posix_sendto_slice\" " + fd + " " + buf + " " + off + " " + len + " " + fl + " " + dst + "]";
          }
          return "[:call :i64 \"posix_sendto\" " + fd + " " + buf + " " + len + " " + fl + " " + dst + "]";
        }
        if(cname == "recv" && nargs == 4) {
          auto const fd{ as_int_arg(arg(0), ":i64") };
          auto const len{ as_int_arg(arg(2), ":i64") };
          auto const fl{ as_int_arg(arg(3), ":i64") };
          if(fd.empty() || len.empty() || fl.empty()) { return no("arguments to recv"); }
          return "[:call :i64 \"posix_recv\" " + fd + " " + len + " " + fl + "]";
        }
        if(cname == "read" && nargs == 3) {
          auto const fd{ as_int_arg(arg(0), ":i64") };
          auto const len{ as_int_arg(arg(2), ":i64") };
          if(fd.empty() || len.empty()) { return no("arguments to read"); }
          return "[:call :i64 \"posix_read\" " + fd + " " + len + "]";
        }
        if(cname == "setsockopt" && nargs == 5) {
          auto const fd{ as_int_arg(arg(0), ":i64") };
          auto const lvl{ as_int_arg(arg(1), ":i64") };
          auto const opt{ as_int_arg(arg(2), ":i64") };
          auto const val{ as_optval_int_arg(arg(3)) };
          auto const optlen{ as_int_arg(arg(4), ":i64") };
          if(fd.empty() || lvl.empty() || opt.empty() || val.empty() || optlen.empty()) {
            return no("arguments to setsockopt");
          }
          return "[:call :i32 \"posix_setsockopt\" " + fd + " " + lvl + " " + opt + " " + val + " " + optlen + "]";
        }
        if((cname == "signal" || cname == "std::signal") && nargs == 2) {
          auto const sig{ as_int_arg(arg(0), ":i64") };
          auto const h{ as_int_arg(arg(1), ":i64") };
          if(sig.empty() || h.empty()) { return no("arguments to signal"); }
          return "[:call :i64 \"posix_signal\" " + sig + " " + h + "]";
        }
        // User-defined free C/C++ function or stateless pure-struct method in the same cpp/raw TU
        if(!clang_Cursor_isNull(ref)) {
          auto const rk{ clang_getCursorKind(ref) };
          bool const is_free_fn{ rk == CXCursor_FunctionDecl };
          bool const is_pure_method{ rk == CXCursor_CXXMethod };
          if(is_free_fn || is_pure_method) {
            auto const def{ clang_isCursorDefinition(ref) ? ref : clang_getCursorDefinition(ref) };
            auto const target{ clang_Cursor_isNull(def) ? ref : def };
            if(is_pure_method) {
              if(!is_stateless_method(target)) { return no("a stateful method call to " + cname); }
              auto const parent{ clang_getCursorSemanticParent(target) };
              if(!is_trivial_cpp_raw_record(clang_getCursorType(parent))) {
                return no("a non-trivial struct method call to " + cname);
              }
              auto const cps{ parts(c) };
              if(cps.empty() || !only_a_value(cps[0])) {
                return no("a side-effecting receiver in call to " + cname);
              }
            }
            auto const loc{ clang_getCursorLocation(target) };
            CXFile file{};
            unsigned line{}, col{}, off{};
            clang_getFileLocation(loc, &file, &line, &col, &off);
            auto const fn_file{ cxstr(clang_getFileName(file)) };
            auto const rty{ fn_type(clang_getCursorResultType(target)) };
            if(fn_file.find("cpp_raw_input.cpp") != std::string::npos && !rty.empty()) {
              auto const fn_nargs{ clang_Cursor_getNumArguments(target) };
              if(nargs == fn_nargs) {
                std::string args_edn;
                for(int i = 0; i < nargs; ++i) {
                  auto const pa{ clang_Cursor_getArgument(target, static_cast<unsigned>(i)) };
                  auto const pt{ fn_type(clang_getCursorType(pa)) };
                  if(pt.empty()) { return no("parameter type in call to " + cname); }
                  auto const av{ pt == ":string" ? as_string_arg(arg(i)) : as_int_arg(arg(i), pt) };
                  if(av.empty()) { return no("argument " + std::to_string(i) + " in call to " + cname); }
                  args_edn += " " + av;
                }
                return "[:call " + rty + " " + edn_string(cname) + args_edn + "]";
              }
            }
          }
        }
        return no("a call of " + cname);
      }

      std::string sum(CXCursor c, std::string const &t, CXCursor l, CXCursor r) {
        auto const op{ clang_getCursorBinaryOperatorKind(c) };
        auto const sp{ cxstr(clang_getBinaryOperatorKindSpelling(op)) };
        auto const both = [&](std::string const &name, bool const whole) -> std::string {
          if(!is_int(t) && (whole || !is_float(t))) { return no(sp + " on what isn't a number"); }
          auto const a{ as(l, t) };
          auto const b{ as(r, t) };
          if(a.empty() || b.empty()) { return no(sp + " on numbers of two types"); }
          return node(name, t, a, b);
        };
        switch(op) {
          case CXBinaryOperator_LAnd: return node(":and", ":bool", truth(l), truth(r));
          case CXBinaryOperator_LOr: return node(":or", ":bool", truth(l), truth(r));
          case CXBinaryOperator_LT: return compared(":lt", l, r);
          case CXBinaryOperator_LE: return compared(":le", l, r);
          case CXBinaryOperator_GT: return compared(":gt", l, r);
          case CXBinaryOperator_GE: return compared(":ge", l, r);
          case CXBinaryOperator_EQ: return compared(":eq", l, r);
          case CXBinaryOperator_NE: return compared(":ne", l, r);
          case CXBinaryOperator_Add: return both(":add", false);
          case CXBinaryOperator_Sub: return both(":sub", false);
          case CXBinaryOperator_Mul: return both(":mul", false);
          case CXBinaryOperator_Div: return both(":div", false);
          case CXBinaryOperator_Rem: return both(":rem", true);
          case CXBinaryOperator_And: return both(":band", true);
          case CXBinaryOperator_Or: return both(":bor", true);
          case CXBinaryOperator_Xor: return both(":bxor", true);
          case CXBinaryOperator_Shl:
          case CXBinaryOperator_Shr: {
            // C++ gives a shift by more than the number has no meaning.
            auto const by{ constant(r) };
            if(is_int(t) && by && *by >= 0 && *by < bits(t)) {
              return node(op == CXBinaryOperator_Shl ? ":shl" : ":shr", t, as(l, t),
                          constant_text(t, *by));
            }
            return no("a shift by what isn't a known number of bits");
          }
          case CXBinaryOperator_Assign: return no("an assignment");
          default: return no("the operator " + sp);
        }
      }

      // Helper: does cursor subtree `c` assign or increment/decrement variable decl `vd`?
      static bool assigns_var(CXCursor c, CXCursor vd) {
        auto const k{ clang_getCursorKind(c) };
        auto const ps{ parts(c) };
        if(k == CXCursor_BinaryOperator && ps.size() == 2 &&
           clang_getCursorBinaryOperatorKind(c) == CXBinaryOperator_Assign) {
          auto const lhs{ strip_casts(ps[0]) };
          if(clang_getCursorKind(lhs) == CXCursor_DeclRefExpr &&
             clang_equalCursors(clang_getCursorReferenced(lhs), vd)) { return true; }
        }
        if(k == CXCursor_CompoundAssignOperator && ps.size() == 2) {
          auto const lhs{ strip_casts(ps[0]) };
          if(clang_getCursorKind(lhs) == CXCursor_DeclRefExpr &&
             clang_equalCursors(clang_getCursorReferenced(lhs), vd)) { return true; }
        }
        if(k == CXCursor_UnaryOperator && ps.size() == 1) {
          auto const op{ clang_getCursorUnaryOperatorKind(c) };
          if(op == CXUnaryOperator_PreInc || op == CXUnaryOperator_PostInc ||
             op == CXUnaryOperator_PreDec || op == CXUnaryOperator_PostDec) {
            auto const lhs{ strip_casts(ps[0]) };
            if(clang_getCursorKind(lhs) == CXCursor_DeclRefExpr &&
               clang_equalCursors(clang_getCursorReferenced(lhs), vd)) { return true; }
          }
        }
        for(auto const &ch : cursor_children(c)) {
          if(assigns_var(ch, vd)) { return true; }
        }
        return false;
      }

      // Helper: parse a pure local assignment `x = rhs` or `x op= rhs` inside a bounded loop.
      bool parse_local_assign(CXCursor c, std::string &lhs_name, std::string &lhs_t,
                              std::string &rhs_edn) {
        while(clang_getCursorKind(c) == CXCursor_CompoundStmt) {
          auto const ch{ cursor_children(c) };
          if(ch.size() != 1) { return false; }
          c = ch[0];
        }
        auto const k{ clang_getCursorKind(c) };
        auto const ps{ parts(c) };
        if(ps.size() != 2) { return false; }
        auto const is_plain{ k == CXCursor_BinaryOperator &&
                             clang_getCursorBinaryOperatorKind(c) == CXBinaryOperator_Assign };
        auto const is_comp{ k == CXCursor_CompoundAssignOperator };
        if(!is_plain && !is_comp) { return false; }
        auto const lhs{ strip_casts(ps[0]) };
        if(clang_getCursorKind(lhs) != CXCursor_DeclRefExpr) { return false; }
        auto const ref{ clang_getCursorReferenced(lhs) };
        auto const rk{ clang_getCursorKind(ref) };
        if((rk != CXCursor_ParmDecl && rk != CXCursor_VarDecl) ||
           clang_getCursorLinkage(ref) != CXLinkage_NoLinkage) { return false; }
        if(find_loop_const(ref)) { return false; }
        lhs_name = cxstr(clang_getCursorSpelling(lhs));
        lhs_t = type(lhs);
        if(lhs_t.empty()) { return false; }
        if(is_plain) {
          rhs_edn = as(ps[1], lhs_t);
          return !rhs_edn.empty();
        }
        auto const op{ clang_getCursorBinaryOperatorKind(c) };
        std::string op_name;
        bool whole{ false };
        switch(op) {
          case CXBinaryOperator_AddAssign: op_name = ":add"; break;
          case CXBinaryOperator_SubAssign: op_name = ":sub"; break;
          case CXBinaryOperator_MulAssign: op_name = ":mul"; break;
          case CXBinaryOperator_AndAssign: op_name = ":band"; whole = true; break;
          case CXBinaryOperator_OrAssign:  op_name = ":bor";  whole = true; break;
          case CXBinaryOperator_XorAssign: op_name = ":bxor"; whole = true; break;
          default: return false;
        }
        if(!is_int(lhs_t) && (whole || !is_float(lhs_t))) { return false; }
        auto const rv{ as(ps[1], lhs_t) };
        if(rv.empty()) { return false; }
        rhs_edn = node(op_name, lhs_t, "[:name " + lhs_t + " \"" + lhs_name + "\"]", rv);
        return !rhs_edn.empty();
      }

      // Helper: parse a compile-time bounded `for (T i = start; i < end; ++i / i += step)` loop
      // with 0 <= trips <= 64 and immutable loop index `i` (verifying no post-loop wrap).
      bool parse_const_for(CXCursor c, CXCursor &ivar_decl, __int128 &start,
                           __int128 &step, size_t &trips, CXCursor &body_out) {
        auto const ch{ cursor_children(c) };
        if(ch.size() != 4) { return false; }
        // 1. init: `T ivar = start;`
        if(clang_getCursorKind(ch[0]) != CXCursor_DeclStmt) { return false; }
        auto const decls{ cursor_children(ch[0]) };
        if(decls.size() != 1) { return false; }
        auto const vd{ decls[0] };
        if(clang_getCursorKind(vd) != CXCursor_VarDecl ||
           clang_Cursor_getStorageClass(vd) == CX_SC_Static) { return false; }
        auto const ivar{ cxstr(clang_getCursorSpelling(vd)) };
        if(ivar.empty() || find_loop_const(vd)) { return false; }
        ivar_decl = vd;
        auto const ivar_t{ cpp_type_of_cursor_type(clang_getCursorType(vd), subst) };
        if(!is_int(ivar_t)) { return false; }
        auto const vps{ parts(vd) };
        if(vps.size() != 1) { return false; }
        auto const s_opt{ constant(vps[0]) };
        if(!s_opt) { return false; }
        start = *s_opt;
        // 2. cond: `ivar < end` or `ivar <= end`
        if(clang_getCursorKind(ch[1]) != CXCursor_BinaryOperator) { return false; }
        auto const cop{ clang_getCursorBinaryOperatorKind(ch[1]) };
        if(cop != CXBinaryOperator_LT && cop != CXBinaryOperator_LE) { return false; }
        auto const cps{ parts(ch[1]) };
        if(cps.size() != 2) { return false; }
        auto const clhs{ strip_casts(cps[0]) };
        if(clang_getCursorKind(clhs) != CXCursor_DeclRefExpr ||
           !clang_equalCursors(clang_getCursorReferenced(clhs), vd)) { return false; }
        auto const e_opt{ constant(cps[1]) };
        if(!e_opt) { return false; }
        __int128 const end_v{ *e_opt };
        // 3. inc: `++ivar`, `ivar++`, or `ivar += step`
        auto const ik{ clang_getCursorKind(ch[2]) };
        auto const ips{ parts(ch[2]) };
        if(ik == CXCursor_UnaryOperator && ips.size() == 1) {
          auto const uop{ clang_getCursorUnaryOperatorKind(ch[2]) };
          if(uop != CXUnaryOperator_PreInc && uop != CXUnaryOperator_PostInc) { return false; }
          auto const ilhs{ strip_casts(ips[0]) };
          if(clang_getCursorKind(ilhs) != CXCursor_DeclRefExpr ||
             !clang_equalCursors(clang_getCursorReferenced(ilhs), vd)) { return false; }
          step = 1;
        } else if(ik == CXCursor_CompoundAssignOperator && ips.size() == 2 &&
                  clang_getCursorBinaryOperatorKind(ch[2]) == CXBinaryOperator_AddAssign) {
          auto const ilhs{ strip_casts(ips[0]) };
          if(clang_getCursorKind(ilhs) != CXCursor_DeclRefExpr ||
             !clang_equalCursors(clang_getCursorReferenced(ilhs), vd)) { return false; }
          auto const st_opt{ constant(ips[1]) };
          if(!st_opt || *st_opt <= 0) { return false; }
          step = *st_opt;
        } else {
          return false;
        }
        bool const is_lt{ cop == CXBinaryOperator_LT };
        if((is_lt && start >= end_v) || (!is_lt && start > end_v)) {
          trips = 0;
        } else {
          __int128 const span{ end_v - start - (is_lt ? 1 : 0) };
          if(span < 0 || (span / step) >= 64) { return false; }
          trips = static_cast<size_t>(span / step) + 1;
        }
        // Check `ivar` stays in type range on every trip AND after the final increment (no wrap!).
        if(!fits(start, ivar_t)) { return false; }
        for(size_t k{}; k <= trips; ++k) {
          if(!fits(start + static_cast<__int128>(k) * step, ivar_t)) { return false; }
        }
        if(assigns_var(ch[3], vd)) { return false; }
        body_out = ch[3];
        return true;
      }

      // What the statements from i on return, as a value of type ret, with lazy continuation `make_cont`.
      std::string stmts_cont(std::vector<CXCursor> const &all, size_t i, std::string const &ret,
                             std::function<std::string()> const &make_cont, bool const in_loop) {
        while(i < all.size() && clang_getCursorKind(all[i]) == CXCursor_NullStmt) { ++i; }
        if(i >= all.size()) { return make_cont(); }
        auto const c{ all[i] };
        auto const k{ clang_getCursorKind(c) };
        auto const ch{ cursor_children(c) };
        auto const rest_cont = [&]() -> std::string {
          return stmts_cont(all, i + 1, ret, make_cont, in_loop);
        };
        if(k == CXCursor_CompoundStmt) { return stmts_cont(ch, 0, ret, rest_cont, in_loop); }
        if(k == CXCursor_ReturnStmt) {
          if(ch.empty() && allow_calls && ret == ":nil") { return "[:nil]"; }
          if(ch.size() != 1) { return no("a return without a value"); }
          auto const v{ as(ch[0], ret) };
          return v.empty() ? no("a return of another type") : v;
        }
        if(allow_calls &&
           (k == CXCursor_CStyleCastExpr || k == CXCursor_CXXStaticCastExpr) &&
           clang_getCanonicalType(clang_getCursorType(c)).kind == CXType_Void) {
          if(ch.size() == 1) {
            auto const inner{ strip_casts(ch[0]) };
            if(only_a_value(inner)) {
              return rest_cont();
            }
            if(clang_getCursorKind(inner) == CXCursor_CallExpr) {
              std::string ts_var, clk_edn;
              if(parse_clock_gettime_stmt(inner, ts_var, clk_edn)) {
                auto const rest{ rest_cont() };
                return rest.empty() ? "" : "[:let :i64 \"" + ts_var + "__ns\" [:call :i64 \"posix_clock_gettime_ns\" " + clk_edn + "] " + rest + "]";
              }
              auto const ce{ call_expr(inner) };
              if(ce.empty()) { return ""; }
              auto const rest{ rest_cont() };
              return rest.empty() ? "" : "[:do " + ce + " " + rest + "]";
            }
            return no("a side-effecting void cast");
          }
          return rest_cont();
        }
        if(allow_calls && k == CXCursor_CallExpr) {
          std::string ts_var, clk_edn;
          if(parse_clock_gettime_stmt(c, ts_var, clk_edn)) {
            auto const rest{ rest_cont() };
            return rest.empty() ? "" : "[:let :i64 \"" + ts_var + "__ns\" [:call :i64 \"posix_clock_gettime_ns\" " + clk_edn + "] " + rest + "]";
          }
          auto const ce{ call_expr(c) };
          if(ce.empty()) { return ""; }
          auto const rest{ rest_cont() };
          return rest.empty() ? "" : "[:do " + ce + " " + rest + "]";
        }
        if(k == CXCursor_IfStmt && (ch.size() == 2 || ch.size() == 3) &&
           !clang_isStatement(clang_getCursorKind(ch[0])) && !clang_isDeclaration(clang_getCursorKind(ch[0]))) {
          auto const p{ truth(ch[0]) };
          if(p.empty()) { return ""; }
          if(in_loop) {
            // Linear O(N) fast-path for `if (p) x = e1; [else x = e2;]` inside bounded loops.
            std::string t_nm, t_ty, t_rhs, e_nm, e_ty, e_rhs;
            auto const saved_why{ why };
            if(parse_local_assign(ch[1], t_nm, t_ty, t_rhs)) {
              if(ch.size() == 2) {
                auto const rest{ rest_cont() };
                if(rest.empty()) { return ""; }
                return "[:let " + t_ty + " \"" + t_nm + "\" [:if " + p + " " + t_rhs +
                       " [:name " + t_ty + " \"" + t_nm + "\"]] " + rest + "]";
              }
              if(parse_local_assign(ch[2], e_nm, e_ty, e_rhs) && e_nm == t_nm && e_ty == t_ty) {
                auto const rest{ rest_cont() };
                if(rest.empty()) { return ""; }
                return "[:let " + t_ty + " \"" + t_nm + "\" [:if " + p + " " + t_rhs +
                       " " + e_rhs + "] " + rest + "]";
              }
            }
            why = saved_why;
          }
          auto const a{ stmts_cont({ ch[1] }, 0, ret, rest_cont, in_loop) };
          auto const b{ ch.size() == 3 ? stmts_cont({ ch[2] }, 0, ret, rest_cont, in_loop) : rest_cont() };
          return (a.empty() || b.empty()) ? "" : "[:if " + p + " " + a + " " + b + "]";
        }
        if(k == CXCursor_DeclStmt) {
          std::string lets;
          size_t n_lets{ 0 };
          for(auto const &v : ch) {
            auto const name{ cxstr(clang_getCursorSpelling(v)) };
            if(allow_calls && clang_getCursorKind(v) == CXCursor_VarDecl) {
              auto const vty{ clang_getCursorType(v) };
              auto const sp{ cxstr(clang_getTypeSpelling(clang_getCanonicalType(vty))) };
              if(sp == "timespec" || sp == "struct timespec") {
                timespec_vars.insert(name);
                continue;
              }
              if(is_trivial_cpp_raw_record(vty)) {
                auto const vps{ parts(v) };
                if(vps.empty() || (vps.size() == 1 && only_a_value(vps[0]))) {
                  continue;
                }
              }
            }
            auto const t{ fn_type(clang_getCursorType(v)) };
            auto const ps{ parts(v) };
            if(clang_getCursorKind(v) != CXCursor_VarDecl ||
               clang_Cursor_getStorageClass(v) == CX_SC_Static || t.empty() || ps.size() != 1) {
              return no("the variable " + name + ", of a type the model doesn't have, static, or without a value");
            }
            auto const init{ t == ":string" ? as_string_arg(ps[0]) : as(ps[0], t) };
            if(init.empty()) { return no("the value of the variable " + name); }
            lets += "[:let " + t + " \"" + name + "\" " + init + " ";
            ++n_lets;
          }
          auto const rest{ rest_cont() };
          return rest.empty() ? "" : lets + rest + std::string(n_lets, ']');
        }
        if(in_loop) {
          std::string lhs_name, lhs_t, rhs_edn;
          auto const saved_why{ why };
          if(parse_local_assign(c, lhs_name, lhs_t, rhs_edn)) {
            auto const rest{ rest_cont() };
            return rest.empty() ? "" : "[:let " + lhs_t + " \"" + lhs_name + "\" " + rhs_edn + " " + rest + "]";
          }
          why = saved_why;
        }
        if(k == CXCursor_ForStmt) {
          CXCursor ivar_decl{};
          __int128 start{}, step{};
          size_t trips{};
          CXCursor body_c{};
          auto const saved_why{ why };
          if(parse_const_for(c, ivar_decl, start, step, trips, body_c)) {
            std::function<std::string(size_t)> run_iter = [&](size_t idx) -> std::string {
              if(idx >= trips) {
                auto const saved_lc{ loop_consts };
                erase_loop_const(ivar_decl);
                auto const r{ rest_cont() };
                loop_consts = saved_lc;
                return r;
              }
              set_loop_const(ivar_decl, start + static_cast<__int128>(idx) * step);
              auto const res{ stmts_cont({ body_c }, 0, ret, [&]() { return run_iter(idx + 1); }, true) };
              erase_loop_const(ivar_decl);
              return res;
            };
            return run_iter(0);
          }
          why = saved_why;
          return no("a loop");
        }
        switch(k) {
          case CXCursor_WhileStmt:
          case CXCursor_DoStmt:
          case CXCursor_CXXForRangeStmt: return no("a loop");
          case CXCursor_CompoundAssignOperator: return no("an assignment");
          case CXCursor_BinaryOperator:
          case CXCursor_UnaryOperator:
          case CXCursor_CallExpr: { auto const e{ expr(c) }; return no("a statement that isn't a return"); }
          default: return no("a statement that isn't read (" + cxstr(clang_getCursorKindSpelling(k)) + ")");
        }
      }

      // What the statements from i on return, as a value of type ret.
      std::string stmts(std::vector<CXCursor> const &all, size_t i, std::string const &ret) {
        return stmts_cont(all, i, ret, [&]() {
          if(allow_calls && ret == ":nil") { return std::string("[:nil]"); }
          return no("a way through that returns nothing");
        }, false);
      }

      // Does clang itself complain about something inside c? What it then makes of c isn't C++'s.
      std::string complaint(CXCursor c) {
        unsigned from{};
        unsigned to{};
        auto const extent{ clang_getCursorExtent(c) };
        clang_getFileLocation(clang_getRangeStart(extent), nullptr, nullptr, nullptr, &from);
        clang_getFileLocation(clang_getRangeEnd(extent), nullptr, nullptr, nullptr, &to);
        std::string found;
        for(unsigned i{}; i < clang_getNumDiagnostics(tu) && found.empty(); ++i) {
          auto const d{ clang_getDiagnostic(tu, i) };
          unsigned at{};
          clang_getFileLocation(clang_getDiagnosticLocation(d), nullptr, nullptr, nullptr, &at);
          if(clang_getDiagnosticSeverity(d) >= CXDiagnostic_Error && at >= from && at <= to) {
            found = cxstr(clang_getDiagnosticSpelling(d));
          }
          clang_disposeDiagnostic(d);
        }
        return found;
      }

      std::string body(CXCursor method, std::string const &ret) {
        for(auto const &c : cursor_children(method)) {
          if(clang_getCursorKind(c) != CXCursor_CompoundStmt) { continue; }
          auto const bad{ complaint(method) };
          return bad.empty() ? stmts({ c }, 0, ret) : no("what clang can't read here: " + bad);
        }
        return no("no body where it is declared");
      }
    };

    struct root_ctx {
      CXTranslationUnit tu;
      std::vector<raw_struct> *structs;
      std::vector<CXCursor> templates;
    };

    struct field_ctx {
      raw_struct *s;
      CXTranslationUnit tu;
    };

    struct fill_ctx {
      raw_struct *s;
      CXTranslationUnit tu;
      subst_map const *subst;
    };

    void fill_struct(CXCursor c, raw_struct &s, CXTranslationUnit tu,
                     subst_map const &subst) {
      fill_ctx fc{ &s, tu, &subst };
      clang_visitChildren(c, [](CXCursor child, CXCursor, CXClientData d) {
        auto *fc{ static_cast<fill_ctx *>(d) };
        auto *rs{ fc->s };
        auto const kind{ clang_getCursorKind(child) };
        if(kind == CXCursor_CXXBaseSpecifier) {
          auto const base_decl{ clang_getTypeDeclaration(clang_getCursorType(child)) };
          auto base{ clang_Cursor_isNull(base_decl)
                       ? cxstr(clang_getTypeSpelling(clang_getCursorType(child)))
                       : cpp_qualified_name(base_decl) };
          if(!base.empty()) { rs->bases.push_back(base); }
        } else if(kind == CXCursor_FieldDecl) {
          auto const name{ cxstr(clang_getCursorSpelling(child)) };
          auto const ty{ cpp_type_of_cursor_type(clang_getCursorType(child), *fc->subst) };
          if(!name.empty() && !ty.empty()) { rs->fields.emplace_back(name, ty); }
        } else if(kind == CXCursor_Destructor) {
          rs->has_destructor = true;
        } else if(kind == CXCursor_CXXMethod) {
          auto const mname{ cxstr(clang_getCursorSpelling(child)) };
          auto const ret{ cpp_type_of_cursor_type(clang_getCursorResultType(child), *fc->subst) };
          if(mname.empty() || ret.empty()) { return CXChildVisit_Continue; }
          std::string args;
          auto const nargs{ clang_Cursor_getNumArguments(child) };
          for(int i{}; i < nargs; ++i) {
            auto const a{ clang_Cursor_getArgument(child, static_cast<unsigned>(i)) };
            auto const an{ cxstr(clang_getCursorSpelling(a)) };
            auto const at{ cpp_type_of_cursor_type(clang_getCursorType(a), *fc->subst) };
            if(an.empty() || at.empty()) { return CXChildVisit_Continue; }
            if(!args.empty()) { args += " "; }
            args += "[" + an + " " + at + "]";
          }
          body_reader reader{ fc->tu, *fc->subst, {} };
          auto const said{ reader.body(child, ret) };
          bool throws{ false };
          clang_visitChildren(child, [](CXCursor cc, CXCursor, CXClientData d) {
            auto *out{ static_cast<bool *>(d) };
            if(clang_getCursorKind(cc) == CXCursor_CXXThrowExpr) { *out = true; }
            return CXChildVisit_Recurse;
          }, &throws);
          rs->methods.push_back("{:name " + mname + " :ret " + ret +
                                " :args [" + args + "] :body " +
                                (said.empty() ? "nil :why " + edn_string(reader.why) : "[:cpp " + said + "]") +
                                " :virtual " +
                                (clang_CXXMethod_isVirtual(child) ? "true" : "false") +
                                " :throws " + (throws ? "true" : "false") + "}");
        }
        return CXChildVisit_Continue;
      }, &fc);
    }

    std::string strip_includes_for_shadow_parse(std::string const &src) {
      std::string out;
      out.reserve(src.size());
      size_t i = 0;
      while(i < src.size()) {
        size_t nl = src.find('\n', i);
        std::string line = (nl == std::string::npos) ? src.substr(i) : src.substr(i, nl - i);
        size_t p = 0;
        while(p < line.size() && (line[p] == ' ' || line[p] == '\t')) ++p;
        if(line.compare(p, 8, "#include") == 0) {
          out += "\n";
        } else {
          out += line;
          if(nl != std::string::npos) out += "\n";
        }
        if(nl == std::string::npos) break;
        i = nl + 1;
      }
      return out;
    }
  }

  jank::runtime::object_ref cpp_raw_structs() {
    try {
      if(g_cpp_raw.empty()) { return jstr("[]"); }
      std::string code =
        "typedef signed char int8_t;\n"
        "typedef unsigned char uint8_t;\n"
        "typedef short int16_t;\n"
        "typedef unsigned short uint16_t;\n"
        "typedef int int32_t;\n"
        "typedef unsigned int uint32_t;\n"
        "typedef long long int64_t;\n"
        "typedef unsigned long long uint64_t;\n"
        "typedef unsigned long size_t;\n"
        "typedef long ssize_t;\n"
        "#define INT8_MIN (-128)\n"
        "#define INT8_MAX 127\n"
        "#define UINT8_MAX 255\n"
        "#define INT16_MIN (-32768)\n"
        "#define INT16_MAX 32767\n"
        "#define UINT16_MAX 65535\n"
        "#define INT32_MIN (-2147483647 - 1)\n"
        "#define INT32_MAX 2147483647\n"
        "#define UINT32_MAX 4294967295U\n"
        "#define INT64_MIN (-9223372036854775807LL - 1)\n"
        "#define INT64_MAX 9223372036854775807LL\n"
        "#define UINT64_MAX 18446744073709551615ULL\n";
      for(auto const &r : g_cpp_raw) {
        code += strip_includes_for_shadow_parse(r);
        code += "\n";
      }
      CXIndex idx{ clang_createIndex(0, 0) };
      char const *args[]{ "-std=c++20", "-x", "c++" };
      CXTranslationUnit tu{};
      CXUnsavedFile unsaved{ "cpp_raw_input.cpp", code.c_str(), code.size() };
      auto const err{ clang_parseTranslationUnit2(idx, "cpp_raw_input.cpp",
                                                  args, 3, &unsaved, 1,
                                                  CXTranslationUnit_None, &tu) };
      if(err != CXError_Success || !tu) {
        clang_disposeIndex(idx);
        return jstr("[]");
      }
      std::vector<raw_struct> structs;
      auto const root{ clang_getTranslationUnitCursor(tu) };
      root_ctx rctx{ tu, &structs, {} };
      clang_visitChildren(root, [](CXCursor c, CXCursor, CXClientData data) {
        auto *rctx{ static_cast<root_ctx *>(data) };
        auto *out{ rctx->structs };
        auto const kind{ clang_getCursorKind(c) };
        if(kind == CXCursor_Namespace) {
          return CXChildVisit_Recurse;
        }
        if(kind == CXCursor_ClassTemplate) {
          rctx->templates.push_back(c);
          return CXChildVisit_Continue;
        }
        if(kind == CXCursor_TypeAliasDecl || kind == CXCursor_TypedefDecl) {
          auto const loc{ clang_getCursorLocation(c) };
          CXFile file{};
          unsigned line{}, column{}, offset{};
          clang_getFileLocation(loc, &file, &line, &column, &offset);
          auto const file_name{ cxstr(clang_getFileName(file)) };
          if(file_name.find("cpp_raw_input.cpp") == std::string::npos) {
            return CXChildVisit_Continue;
          }
          auto const t{ clang_getCursorType(c) };
          auto const canon{ clang_getCanonicalType(t) };
          auto const nargs{ clang_Type_getNumTemplateArguments(canon) };
          if(nargs <= 0) { return CXChildVisit_Continue; }
          auto const decl{ clang_getTypeDeclaration(canon) };
          CXCursor templ_decl{};
          bool found_template{ false };
          for(auto const t : rctx->templates) {
            if(cpp_qualified_name(t) == cpp_qualified_name(decl)) {
              templ_decl = t;
              found_template = true;
              break;
            }
          }
          if(!found_template) { return CXChildVisit_Continue; }
          raw_struct s;
          s.name = cxstr(clang_getCursorSpelling(c));
          s.cpp_name = cpp_qualified_name(c);
          subst_map subst;
          std::vector<std::string> params;
          auto const templ{ clang_getCursorSemanticParent(decl) };
          if(clang_getCursorKind(templ) == CXCursor_ClassTemplate) {
            clang_visitChildren(templ, [](CXCursor ch, CXCursor, CXClientData d) {
              auto *ps{ static_cast<std::vector<std::string> *>(d) };
              if(clang_getCursorKind(ch) == CXCursor_TemplateTypeParameter) {
                ps->push_back(cxstr(clang_getCursorSpelling(ch)));
              }
              return CXChildVisit_Continue;
            }, &params);
          }
          for(int i{}; i < nargs; ++i) {
            auto const arg{ clang_Type_getTemplateArgumentAsType(canon, static_cast<unsigned>(i)) };
            auto const arg_spelling{ cxstr(clang_getTypeSpelling(arg)) };
            if(i < static_cast<int>(params.size())) {
              subst[params[i]] = arg_spelling;
            } else if(i == 0) {
              subst["T"] = arg_spelling;
            }
          }
          fill_struct(templ_decl, s, rctx->tu, subst);
          if(!s.fields.empty() || !s.methods.empty()) {
            out->push_back(std::move(s));
          }
          return CXChildVisit_Continue;
        }
        if(kind != CXCursor_StructDecl && kind != CXCursor_ClassDecl) {
          return CXChildVisit_Continue;
        }
        auto const loc{ clang_getCursorLocation(c) };
        CXFile file{};
        unsigned line{}, column{}, offset{};
        clang_getFileLocation(loc, &file, &line, &column, &offset);
        auto const file_name{ cxstr(clang_getFileName(file)) };
        if(file_name.find("cpp_raw_input.cpp") == std::string::npos) {
          return CXChildVisit_Continue;
        }
        auto const parent{ clang_getCursorSemanticParent(c) };
        auto const pk{ clang_getCursorKind(parent) };
        if(pk == CXCursor_StructDecl || pk == CXCursor_ClassDecl) {
          return CXChildVisit_Continue;
        }
        raw_struct s;
        s.name = cxstr(clang_getCursorSpelling(c));
        if(s.name.empty()) { return CXChildVisit_Continue; }
        s.cpp_name = cpp_qualified_name(c);
        fill_struct(c, s, rctx->tu, {});
        if(!s.fields.empty() || !s.methods.empty() || !s.bases.empty()) {
          out->push_back(std::move(s));
        }
        return CXChildVisit_Continue;
      }, &rctx);
      clang_disposeTranslationUnit(tu);
      clang_disposeIndex(idx);
      std::string out{ "[" };
      bool first_s{ true };
      for(auto const &s : structs) {
        if(!first_s) { out += " "; }
        first_s = false;
        out += "{:name " + s.name + " :cpp-name \"" + s.cpp_name + "\" :bases [";
        for(size_t i{}; i < s.bases.size(); ++i) {
          if(i) { out += " "; }
          out += "\"" + s.bases[i] + "\"";
        }
        out += "] :fields [";
        for(size_t i{}; i < s.fields.size(); ++i) {
          if(i) { out += " "; }
          out += "[" + s.fields[i].first + " " + s.fields[i].second + "]";
        }
        out += "] :has-destructor " + std::string(s.has_destructor ? "true" : "false") +
               " :methods [";
        for(size_t i{}; i < s.methods.size(); ++i) {
          if(i) { out += " "; }
          out += s.methods[i];
        }
        out += "]}";
      }
      out += "]";
      return jstr(out);
    } catch(std::exception const &) {
      return jstr("[]");
    }
  }

  jank::runtime::object_ref cpp_raw_fns_with_defines(jank::runtime::object_ref defines_obj) {
    try {
      if(g_cpp_raw.empty()) { return jstr("[]"); }
      std::string const defines_str{ to_std(defines_obj) };
      std::string code =
        "typedef signed char int8_t;\n"
        "typedef unsigned char uint8_t;\n"
        "typedef short int16_t;\n"
        "typedef unsigned short uint16_t;\n"
        "typedef int int32_t;\n"
        "typedef unsigned int uint32_t;\n"
        "typedef long long int64_t;\n"
        "typedef unsigned long long uint64_t;\n"
        "typedef unsigned long size_t;\n"
        "typedef long ssize_t;\n"
        "#define INT8_MIN (-128)\n"
        "#define INT8_MAX 127\n"
        "#define UINT8_MAX 255\n"
        "#define INT16_MIN (-32768)\n"
        "#define INT16_MAX 32767\n"
        "#define UINT16_MAX 65535\n"
        "#define INT32_MIN (-2147483647 - 1)\n"
        "#define INT32_MAX 2147483647\n"
        "#define UINT32_MAX 4294967295U\n"
        "#define INT64_MIN (-9223372036854775807LL - 1)\n"
        "#define INT64_MAX 9223372036854775807LL\n"
        "#define UINT64_MAX 18446744073709551615ULL\n"
        "typedef long off_t;\n"
        "typedef unsigned int mode_t;\n"
        "typedef int clockid_t;\n"
        "typedef unsigned int useconds_t;\n"
        "typedef long __jank2lean_sighandler_t;\n"
        "struct timespec { long tv_sec; long tv_nsec; };\n"
        "struct stat { long st_size; };\n"
        "struct statvfs { unsigned long f_bavail; unsigned long f_frsize; };\n"
        "#define O_RDONLY 0\n"
        "#define O_WRONLY 1\n"
        "#define O_RDWR 2\n"
        "#define O_CREAT 64\n"
        "#define O_EXCL 128\n"
        "#define O_TRUNC 512\n"
        "#define O_APPEND 1024\n"
        "#define F_OK 0\n"
        "#define R_OK 4\n"
        "#define W_OK 2\n"
        "#define X_OK 1\n"
        "#ifndef __JANK2LEAN_LINUX__\n"
        "#define F_FULLFSYNC 51\n"
        "#endif\n"
        "#define EINTR 4\n"
        "#define EIO 5\n"
        "#define ENOENT 2\n"
        "#define EAGAIN 11\n"
        "#define EWOULDBLOCK 11\n"
        "#define EEXIST 17\n"
        "#define ENOTDIR 20\n"
        "#define EINVAL 22\n"
        "#define ENOSPC 28\n"
        "#define EPIPE 32\n"
        "#define ECONNRESET 104\n"
        "#define CLOCK_REALTIME 0\n"
        "#define CLOCK_MONOTONIC 1\n"
        "#define AF_INET 2\n"
        "#define SOCK_STREAM 1\n"
        "#define SOCK_DGRAM 2\n"
        "#define SOL_SOCKET 1\n"
        "#define IPPROTO_TCP 6\n"
        "#define SIGHUP 1\n"
        "#define SIGPIPE 13\n"
        "#define SIG_DFL ((__jank2lean_sighandler_t)0)\n"
        "#define SIG_IGN ((__jank2lean_sighandler_t)1)\n"
        "#define SIG_ERR ((__jank2lean_sighandler_t)-1)\n"
        "#if defined(__JANK2LEAN_MACOS__) || (defined(__APPLE__) && !defined(__JANK2LEAN_LINUX__))\n"
        "#define SO_NOSIGPIPE 4130\n"
        "#define TCP_RXT_CONNDROPTIME 128\n"
        "#define TCP_KEEPALIVE 16\n"
        "#else\n"
        "#define MSG_NOSIGNAL 16384\n"
        "#define TCP_USER_TIMEOUT 18\n"
        "#define TCP_KEEPIDLE 4\n"
        "#endif\n"
        "extern int __jank2lean_errno_var;\n"
        "#define errno (__jank2lean_errno_var)\n"
        "extern \"C\" {\n"
        "  int open(const char* path, int flags, ...);\n"
        "  ssize_t write(int fd, const void* buf, size_t count);\n"
        "  ssize_t read(int fd, void* buf, size_t count);\n"
        "  ssize_t pread(int fd, void* buf, size_t count, off_t offset);\n"
        "  ssize_t pwrite(int fd, const void* buf, size_t count, off_t offset);\n"
        "  int fsync(int fd);\n"
        "  int fdatasync(int fd);\n"
        "  int fcntl(int fd, int cmd, ...);\n"
        "  int ftruncate(int fd, off_t length);\n"
        "  int close(int fd);\n"
        "  int rename(const char* oldpath, const char* newpath);\n"
        "  int unlink(const char* pathname);\n"
        "  int mkdir(const char* pathname, mode_t mode);\n"
        "  int access(const char* pathname, int mode);\n"
        "  int stat(const char* pathname, struct stat* statbuf);\n"
        "  int statvfs(const char* path, struct statvfs* buf);\n"
        "  int socket(int domain, int type, int protocol);\n"
        "  int connect(int sockfd, const void* addr, unsigned int addrlen);\n"
        "  int setsockopt(int sockfd, int level, int optname, const void* optval, unsigned int optlen);\n"
        "  __jank2lean_sighandler_t signal(int signum, __jank2lean_sighandler_t handler);\n"
        "  ssize_t send(int sockfd, const void* buf, size_t len, int flags);\n"
        "  ssize_t recv(int sockfd, void* buf, size_t len, int flags);\n"
        "  ssize_t sendto(int sockfd, const void* buf, size_t len, int flags, const void* dest_addr, unsigned int addrlen);\n"
        "  ssize_t recvfrom(int sockfd, void* buf, size_t len, int flags, void* src_addr, unsigned int* addrlen);\n"
        "  int clock_gettime(clockid_t clk_id, struct timespec* tp);\n"
        "  int usleep(useconds_t usec);\n"
        "  size_t strlen(const char* s);\n"
        "}\n"
        "namespace std { using ::signal; }\n";
      unsigned const preamble_lines = static_cast<unsigned>(std::count(code.begin(), code.end(), '\n'));
      for(auto const &r : g_cpp_raw) {
        code += strip_includes_for_shadow_parse(r);
        code += "\n";
      }
      CXIndex idx{ clang_createIndex(0, 0) };
      std::vector<std::string> arg_storage{ "-std=c++20", "-x", "c++" };
      std::istringstream iss(defines_str);
      std::string tok;
      while(iss >> tok) { arg_storage.push_back(tok); }
      std::vector<char const *> args;
      args.reserve(arg_storage.size());
      for(auto const &s : arg_storage) { args.push_back(s.c_str()); }
      CXTranslationUnit tu{};
      CXUnsavedFile unsaved{ "cpp_raw_input.cpp", code.c_str(), code.size() };
      auto const err{ clang_parseTranslationUnit2(idx, "cpp_raw_input.cpp",
                                                  args.data(), static_cast<int>(args.size()),
                                                  &unsaved, 1,
                                                  CXTranslationUnit_None, &tu) };
      if(err != CXError_Success || !tu) {
        clang_disposeIndex(idx);
        return jstr("[]");
      }
      struct fn_ctx {
        CXTranslationUnit tu;
        unsigned preamble_lines;
        std::vector<std::string> fns;
      };
      fn_ctx fctx{ tu, preamble_lines, {} };
      auto const root{ clang_getTranslationUnitCursor(tu) };
      clang_visitChildren(root, [](CXCursor c, CXCursor, CXClientData data) {
        auto *ctx{ static_cast<fn_ctx *>(data) };
        auto const kind{ clang_getCursorKind(c) };
        if(kind == CXCursor_Namespace || kind == CXCursor_LinkageSpec || kind == CXCursor_UnexposedDecl) {
          return CXChildVisit_Recurse;
        }
        if(kind == CXCursor_StructDecl || kind == CXCursor_ClassDecl) {
          auto const loc{ clang_getCursorLocation(c) };
          CXFile file{};
          unsigned line{}, column{}, offset{};
          clang_getFileLocation(loc, &file, &line, &column, &offset);
          if(cxstr(clang_getFileName(file)).find("cpp_raw_input.cpp") != std::string::npos &&
             line > ctx->preamble_lines) {
            return CXChildVisit_Recurse;
          }
          return CXChildVisit_Continue;
        }
        bool const is_method{ kind == CXCursor_CXXMethod };
        if((kind != CXCursor_FunctionDecl && !is_method) || !clang_isCursorDefinition(c)) {
          return CXChildVisit_Continue;
        }
        if(is_method && !body_reader::is_stateless_method(c)) {
          return CXChildVisit_Continue;
        }
        auto const loc{ clang_getCursorLocation(c) };
        CXFile file{};
        unsigned line{}, column{}, offset{};
        clang_getFileLocation(loc, &file, &line, &column, &offset);
        auto const file_name{ cxstr(clang_getFileName(file)) };
        if(file_name.find("cpp_raw_input.cpp") == std::string::npos || line <= ctx->preamble_lines) {
          return CXChildVisit_Continue;
        }
        auto const fname{ cxstr(clang_getCursorSpelling(c)) };
        if(fname.empty()) { return CXChildVisit_Continue; }
        auto const qname{ cpp_qualified_name(c) };
        auto const short_or_q{ is_method ? qname : fname };
        subst_map empty_subst{};
        body_reader reader{ ctx->tu, empty_subst, {}, {}, true, {} };
        auto const ret{ reader.fn_type(clang_getCursorResultType(c)) };
        if(ret.empty()) { return CXChildVisit_Continue; }
        std::string args_s;
        auto const nargs{ clang_Cursor_getNumArguments(c) };
        bool ok_args{ true };
        for(int i{}; i < nargs; ++i) {
          auto const a{ clang_Cursor_getArgument(c, static_cast<unsigned>(i)) };
          auto const an{ cxstr(clang_getCursorSpelling(a)) };
          auto const at{ reader.fn_type(clang_getCursorType(a)) };
          if(an.empty() || at.empty()) { ok_args = false; break; }
          if(!args_s.empty()) { args_s += " "; }
          args_s += "[" + an + " " + at + "]";
        }
        if(!ok_args) { return CXChildVisit_Continue; }
        auto const said{ reader.body(c, ret) };
        ctx->fns.push_back("{:name " + edn_string(short_or_q) +
                           " :cpp-name " + edn_string(qname) +
                           " :ret " + ret +
                           " :args [" + args_s + "]" +
                           " :body " +
                           (said.empty() ? "nil :why " + edn_string(reader.why) : "[:cpp " + said + "]") +
                           "}");
        return CXChildVisit_Continue;
      }, &fctx);
      clang_disposeTranslationUnit(tu);
      clang_disposeIndex(idx);
      std::string out{ "[" };
      for(size_t i{}; i < fctx.fns.size(); ++i) {
        if(i) { out += " "; }
        out += fctx.fns[i];
      }
      out += "]";
      return jstr(out);
    } catch(std::exception const &) {
      return jstr("[]");
    }
  }

  jank::runtime::object_ref cpp_raw_fns() {
    return cpp_raw_fns_with_defines(jstr(""));
  }

  jank::runtime::object_ref cpp_raw_struct_sources() {
    try {
      if(g_cpp_raw.empty()) { return jstr("{}"); }
      std::string code =
        "typedef signed char int8_t;\n"
        "typedef unsigned char uint8_t;\n"
        "typedef short int16_t;\n"
        "typedef unsigned short uint16_t;\n"
        "typedef int int32_t;\n"
        "typedef unsigned int uint32_t;\n"
        "typedef long long int64_t;\n"
        "typedef unsigned long long uint64_t;\n"
        "typedef unsigned long size_t;\n"
        "typedef long ssize_t;\n"
        "#define INT8_MIN (-128)\n"
        "#define INT8_MAX 127\n"
        "#define UINT8_MAX 255\n"
        "#define INT16_MIN (-32768)\n"
        "#define INT16_MAX 32767\n"
        "#define UINT16_MAX 65535\n"
        "#define INT32_MIN (-2147483647 - 1)\n"
        "#define INT32_MAX 2147483647\n"
        "#define UINT32_MAX 4294967295U\n"
        "#define INT64_MIN (-9223372036854775807LL - 1)\n"
        "#define INT64_MAX 9223372036854775807LL\n"
        "#define UINT64_MAX 18446744073709551615ULL\n";
      for(auto const &r : g_cpp_raw) {
        code += strip_includes_for_shadow_parse(r);
        code += "\n";
      }
      CXIndex idx{ clang_createIndex(0, 0) };
      char const *args[]{ "-std=c++20", "-x", "c++" };
      CXTranslationUnit tu{};
      CXUnsavedFile unsaved{ "cpp_raw_input.cpp", code.c_str(), code.size() };
      auto const err{ clang_parseTranslationUnit2(idx, "cpp_raw_input.cpp",
                                                  args, 3, &unsaved, 1,
                                                  CXTranslationUnit_None, &tu) };
      if(err != CXError_Success || !tu) {
        clang_disposeIndex(idx);
        return jstr("{}");
      }
      struct src_ctx {
        std::string const *code;
        std::vector<std::pair<std::string, std::string>> entries;
      };
      src_ctx sctx{ &code, {} };
      auto const root{ clang_getTranslationUnitCursor(tu) };
      clang_visitChildren(root, [](CXCursor c, CXCursor, CXClientData data) {
        auto *ctx{ static_cast<src_ctx *>(data) };
        auto const kind{ clang_getCursorKind(c) };
        if(kind == CXCursor_Namespace) {
          return CXChildVisit_Recurse;
        }
        if((kind != CXCursor_StructDecl && kind != CXCursor_ClassDecl) ||
           !clang_isCursorDefinition(c)) {
          return CXChildVisit_Continue;
        }
        auto const loc{ clang_getCursorLocation(c) };
        CXFile file{};
        unsigned line{}, column{}, offset{};
        clang_getFileLocation(loc, &file, &line, &column, &offset);
        auto const file_name{ cxstr(clang_getFileName(file)) };
        if(file_name.find("cpp_raw_input.cpp") == std::string::npos) {
          return CXChildVisit_Continue;
        }
        auto const parent{ clang_getCursorSemanticParent(c) };
        auto const pk{ clang_getCursorKind(parent) };
        if(pk == CXCursor_StructDecl || pk == CXCursor_ClassDecl) {
          return CXChildVisit_Continue;
        }
        auto const qname{ cpp_qualified_name(c) };
        if(qname.empty()) { return CXChildVisit_Continue; }
        auto const ext{ clang_getCursorExtent(c) };
        unsigned start_off{}, end_off{};
        CXFile sf{}, ef{};
        unsigned sl{}, sc{}, el{}, ec{};
        clang_getFileLocation(clang_getRangeStart(ext), &sf, &sl, &sc, &start_off);
        clang_getFileLocation(clang_getRangeEnd(ext), &ef, &el, &ec, &end_off);
        if(start_off < end_off && end_off <= ctx->code->size()) {
          std::string body{ ctx->code->substr(start_off, end_off - start_off) };
          while(!body.empty() && (body.back() == ' ' || body.back() == '\t' || body.back() == '\n' || body.back() == '\r')) {
            body.pop_back();
          }
          if(!body.empty() && body.back() != ';') { body += ";"; }
          // Wrap in enclosing namespace(s) when qualified (e.g. a::b::S)
          std::vector<std::string> nss;
          size_t pos = 0;
          while(true) {
            auto const sep{ qname.find("::", pos) };
            if(sep == std::string::npos) { break; }
            nss.push_back(qname.substr(pos, sep - pos));
            pos = sep + 2;
          }
          std::string wrapped;
          for(auto const &ns : nss) { wrapped += "namespace " + ns + " {\n"; }
          wrapped += body + "\n";
          for(size_t i = 0; i < nss.size(); ++i) { wrapped += "}\n"; }
          ctx->entries.emplace_back(qname, std::move(wrapped));
        }
        return CXChildVisit_Continue;
      }, &sctx);
      clang_disposeTranslationUnit(tu);
      clang_disposeIndex(idx);
      std::string out{ "{" };
      bool first{ true };
      for(auto const &kv : sctx.entries) {
        if(!first) { out += " "; }
        first = false;
        out += edn_string(kv.first) + " " + edn_string(kv.second);
      }
      out += "}";
      return jstr(out);
    } catch(std::exception const &) {
      return jstr("{}");
    }
  }

  jank::runtime::object_ref mk_const(jank::runtime::object_ref name,
                                     jank::runtime::object_ref levels) {
    try {
      start_lean();
      return store(lean_expr_mk_const(mk_name(to_std(name)), mk_levels(to_std(levels))));
    } catch(std::exception const &e) {
      return jstr(std::string("error: ") + e.what());
    }
  }

  jank::runtime::object_ref mk_app(jank::runtime::object_ref f, jank::runtime::object_ref a) {
    try {
      auto const fe{ expr_at(to_std(f)) };
      auto const ae{ expr_at(to_std(a)) };
      lean_inc(fe);
      lean_inc(ae);
      return store(lean_expr_mk_app(fe, ae));
    } catch(std::exception const &e) {
      return jstr(std::string("error: ") + e.what());
    }
  }

  jank::runtime::object_ref mk_bvar(jank::runtime::object_ref n) {
    try {
      start_lean();
      auto const idx{ static_cast<unsigned>(std::stoul(to_std(n))) };
      return store(lean_expr_mk_bvar(lean_unsigned_to_nat(idx)));
    } catch(std::exception const &e) {
      return jstr(std::string("error: ") + e.what());
    }
  }

  jank::runtime::object_ref mk_sort(jank::runtime::object_ref level) {
    try {
      start_lean();
      return store(lean_expr_mk_sort(mk_level(to_std(level))));
    } catch(std::exception const &e) {
      return jstr(std::string("error: ") + e.what());
    }
  }

  jank::runtime::object_ref mk_lam(jank::runtime::object_ref name,
                                   jank::runtime::object_ref ty,
                                   jank::runtime::object_ref body) {
    try {
      auto const te{ expr_at(to_std(ty)) };
      auto const be{ expr_at(to_std(body)) };
      lean_inc(te);
      lean_inc(be);
      return store(lean_expr_mk_lambda(mk_name(to_std(name)), te, be, 0));
    } catch(std::exception const &e) {
      return jstr(std::string("error: ") + e.what());
    }
  }

  jank::runtime::object_ref mk_forall(jank::runtime::object_ref name,
                                      jank::runtime::object_ref ty,
                                      jank::runtime::object_ref body) {
    try {
      auto const te{ expr_at(to_std(ty)) };
      auto const be{ expr_at(to_std(body)) };
      lean_inc(te);
      lean_inc(be);
      return store(lean_expr_mk_forall(mk_name(to_std(name)), te, be, 0));
    } catch(std::exception const &e) {
      return jstr(std::string("error: ") + e.what());
    }
  }

  jank::runtime::object_ref elab(jank::runtime::object_ref code) {
    try {
      auto const request{ to_std(code) };
      return jstr(on_lean_thread([&] {
        return io_string(jank2lean_elab(lean_mk_string(request.c_str())));
      }));
    } catch(std::exception const &e) {
      return jstr(std::string("error: ") + e.what());
    }
  }

  jank::runtime::object_ref steps(jank::runtime::object_ref code) {
    try {
      auto const request{ to_std(code) };
      return jstr(on_lean_thread([&] {
        return io_string(jank2lean_steps(lean_mk_string(request.c_str())));
      }));
    } catch(std::exception const &) {
      return jstr("[]");
    }
  }

  jank::runtime::object_ref tactic_load(jank::runtime::object_ref code) {
    try {
      auto const request{ to_std(code) };
      return jstr(on_lean_thread([&] {
        return io_string(jank2lean_tactic_load(lean_mk_string(request.c_str())));
      }));
    } catch(std::exception const &e) {
      return jstr(std::string("{:ok false :err \"") + e.what() + "\"}");
    }
  }

  jank::runtime::object_ref tactic_step(int64_t state_id, jank::runtime::object_ref tactic) {
    try {
      auto const tac{ to_std(tactic) };
      auto const sid{ static_cast<uint64_t>(state_id < 0 ? 0 : state_id) };
      return jstr(on_lean_thread([&] {
        return io_string(jank2lean_tactic_step(sid, lean_mk_string(tac.c_str())));
      }));
    } catch(std::exception const &e) {
      return jstr(std::string("{:ok false :err \"") + e.what() + "\"}");
    }
  }

  jank::runtime::object_ref tactic_clear() {
    try {
      return jstr(on_lean_thread([] { return io_string(jank2lean_tactic_clear()); }));
    } catch(std::exception const &) {
      return jstr("ok");
    }
  }

  jank::runtime::object_ref cache_stats() {
    return jstr(on_lean_thread([] { return io_string(jank2lean_cache_stats()); }));
  }

  jank::runtime::object_ref add_theorem(jank::runtime::object_ref name,
                                        jank::runtime::object_ref type,
                                        jank::runtime::object_ref proof) {
    try {
      auto const n{ to_std(name) };
      auto const te{ expr_at(to_std(type)) };
      auto const pe{ expr_at(to_std(proof)) };
      return jstr(on_lean_thread([&] {
        /* The terms stay in g_exprs, and now two threads use them. */
        lean_mark_mt(te);
        lean_mark_mt(pe);
        lean_inc(te);
        lean_inc(pe);
        return io_string(jank2lean_add_theorem(lean_mk_string(n.c_str()), te, pe));
      }));
    } catch(std::exception const &e) {
      return jstr(std::string("error: ") + e.what());
    }
  }
}

/* Have what jank compiles from now on know the lines it came from, for stack traces, and no
 * more of its debug information. With all of it, clang describes jank's own classes again for
 * each snippet, and LLVM compares each description with all earlier ones that look alike. So a
 * process gets slower with everything it compiles: most of the time of a check was that.
 * host.hpp calls it once the bridge is loaded. */
extern "C" void jank2lean_keep_only_lines() {
  /* Line-buffer stdout and unbuffer std::cout even on pipes (CI subprocesses) so log output up to a crash is never lost. */
  std::setvbuf(stdout, nullptr, _IOLBF, 0);
  std::cout << std::unitbuf;
#ifdef JANK2LEAN_CLANG
  auto const interpreter{ jank::runtime::__rt_ctx->jit_prc.interpreter.lock() };
  auto &opts{ const_cast<clang::CodeGenOptions &>(
    (*interpreter)->getCompilerInstance()->getCodeGenOpts()) };
  if(opts.getDebugInfo() > llvm::codegenoptions::DebugLineTablesOnly) {
    opts.setDebugInfo(llvm::codegenoptions::DebugLineTablesOnly);
  }
#endif
}
