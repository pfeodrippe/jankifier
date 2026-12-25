#include "jank_kernel.hpp"

#include <exception>
#include <clang-c/Index.h>
#include <algorithm>
#include <functional>
#include <condition_variable>
#include <mutex>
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
#include <jank/read/source.hpp>
#include <jank/runtime/obj/persistent_vector.hpp>
#include <jank/runtime/obj/persistent_array_map.hpp>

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

  jank::runtime::object_ref eof_sentinel() {
    static jank::runtime::object_ref sentinel{
      jank::runtime::__rt_ctx->intern_keyword("jank", "def-eof").expect_ok()
    };
    return sentinel;
  }

  jank::runtime::object_ref reader_opts() {
    static jank::runtime::object_ref opts{ [] {
      auto const eof{ jank::runtime::__rt_ctx->intern_keyword("", "eof").expect_ok() };
      return jank::runtime::obj::persistent_array_map::create_unique(eof, eof_sentinel());
    }() };
    return opts;
  }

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

  void capture_code(std::string const &code, std::string const &initial_ns, uint64_t max_forms,
                    std::vector<std::string> *keys, bool const only_missing) {
    std::string tracked_ns{ initial_ns };
    for(uint64_t n{ 1 }; max_forms == 0 || n <= max_forms; ++n) {
      jank::runtime::object_ref form{};
      try {
        form = jank::runtime::__rt_ctx->read_string(
          jtl::immutable_string{ code.data(), code.size() }, reader_opts(), n);
      } catch(...) {
        /* Code that can't be read: jank says why when it evaluates it. */
        break;
      }
      if(form == eof_sentinel()) {
        break;
      }
      capture_form(form, code, tracked_ns, keys, only_missing);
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

  jank::runtime::object_ref module_source_path(jank::runtime::object_ref ns) {
    auto const module{ to_std(ns) };
    if(jank::runtime::module::is_core_module(module)) {
      return jstr("");
    }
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

  jank::runtime::object_ref read_source(jank::runtime::object_ref path) {
    auto const file{ jank::runtime::module::loader::read_file(to_std(path)) };
    if(file.is_err()) {
      throw std::runtime_error("can't read " + to_std(path));
    }
    auto const &view{ file.expect_ok() };
    return jstr({ view.data(), view.size() });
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
          data = assoc(data, make_box("name"), make_box(f->name));
          data = assoc(data, make_box("unique_name"), make_box(f->unique_name));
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
      auto sp{ cxstr(clang_getTypeSpelling(ct)) };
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

    std::string normalize_num_literal(std::string tok) {
      while(!tok.empty() && (tok.back() == 'u' || tok.back() == 'U' ||
                             tok.back() == 'l' || tok.back() == 'L' ||
                             tok.back() == 'f' || tok.back() == 'F')) {
        tok.pop_back();
      }
      if(tok.size() > 2 && tok[0] == '0' && (tok[1] == 'x' || tok[1] == 'X')) {
        try {
          unsigned long long v = std::stoull(tok, nullptr, 16);
          return std::to_string(v);
        } catch(...) {
          return tok;
        }
      }
      return tok;
    }

    bool is_prop_sexp(std::string const &s) {
      return s.rfind("(= ", 0) == 0 || s.rfind("(not= ", 0) == 0 ||
             s.rfind("(< ", 0) == 0 || s.rfind("(<= ", 0) == 0 ||
             s.rfind("(> ", 0) == 0 || s.rfind("(>= ", 0) == 0 ||
             s.rfind("(and ", 0) == 0 || s.rfind("(or ", 0) == 0 ||
             s.rfind("(not ", 0) == 0;
    }

    std::string token_expr(CXTranslationUnit tu, CXCursor expr) {
      auto ts{ range_tokens(tu, clang_getCursorExtent(expr)) };
      if(ts.size() == 3 && ts[0] == "this" && ts[1] == "->") {
        return ts[2];
      }
      if(ts.size() == 1) {
        return normalize_num_literal(ts[0]);
      }
      if(ts.size() == 3) {
        auto const op{ ts[1] };
        if(op == "+" || op == "-" || op == "*" || op == "/" || op == "%" ||
           op == "<" || op == ">" || op == "==" || op == "!=") {
          std::string sop = (op == "==") ? "=" : (op == "!=") ? "not=" : op;
          return "(" + sop + " " + normalize_num_literal(ts[0]) + " " +
                 normalize_num_literal(ts[2]) + ")";
        }
      }
      return "";
    }

    std::string ast_expr(CXTranslationUnit tu, CXCursor c);

    std::string as_cond(CXTranslationUnit tu, CXCursor c) {
      auto s{ ast_expr(tu, c) };
      if(s.empty()) return "";
      if(is_prop_sexp(s)) return s;
      auto ct{ clang_getCanonicalType(clang_getCursorType(c)) };
      if(ct.kind == CXType_Bool || s == "true" || s == "false") {
        return "(= " + s + " true)";
      }
      return "(not= " + s + " 0)";
    }

    std::string ast_expr(CXTranslationUnit tu, CXCursor c) {
      auto const k{ clang_getCursorKind(c) };
      if(k == CXCursor_ParenExpr || k == CXCursor_UnexposedExpr ||
         k == CXCursor_CStyleCastExpr || k == CXCursor_CXXStaticCastExpr ||
         k == CXCursor_CXXFunctionalCastExpr) {
        auto ch{ cursor_children(c) };
        for(auto const &sub : ch) {
          auto sk{ clang_getCursorKind(sub) };
          if(sk == CXCursor_TypeRef || sk == CXCursor_NamespaceRef ||
             sk == CXCursor_TemplateRef) {
            continue;
          }
          auto r{ ast_expr(tu, sub) };
          if(!r.empty()) return r;
        }
        return token_expr(tu, c);
      }
      if(k == CXCursor_IntegerLiteral || k == CXCursor_FloatingLiteral ||
         k == CXCursor_CXXBoolLiteralExpr) {
        auto ts{ range_tokens(tu, clang_getCursorExtent(c)) };
        return ts.empty() ? "" : normalize_num_literal(ts[0]);
      }
      if(k == CXCursor_DeclRefExpr || k == CXCursor_MemberRefExpr) {
        auto sp{ cxstr(clang_getCursorSpelling(c)) };
        if(!sp.empty()) return sp;
        return token_expr(tu, c);
      }
      if(k == CXCursor_UnaryOperator) {
        auto ch{ cursor_children(c) };
        auto ts{ range_tokens(tu, clang_getCursorExtent(c)) };
        if(ch.size() == 1 && !ts.empty()) {
          auto const op{ ts[0] };
          if(op == "!") {
            auto sub{ as_cond(tu, ch[0]) };
            return sub.empty() ? "" : "(not " + sub + ")";
          }
          if(op == "-") {
            auto sub{ ast_expr(tu, ch[0]) };
            if(sub.empty()) return "";
            if(!sub.empty() && std::isdigit(static_cast<unsigned char>(sub[0]))) {
              return "-" + sub;
            }
            return "(- 0 " + sub + ")";
          }
          if(op == "+") {
            return ast_expr(tu, ch[0]);
          }
          if(op == "~") {
            auto sub{ ast_expr(tu, ch[0]) };
            return sub.empty() ? "" : "(bit-not " + sub + ")";
          }
        }
        return token_expr(tu, c);
      }
      if(k == CXCursor_BinaryOperator) {
        auto ch{ cursor_children(c) };
        if(ch.size() == 2) {
          auto gap{ clang_getRange(clang_getRangeEnd(clang_getCursorExtent(ch[0])),
                                   clang_getRangeStart(clang_getCursorExtent(ch[1]))) };
          auto gts{ range_tokens(tu, gap) };
          std::string op;
          for(auto const &t : gts) {
            if(t != "(" && t != ")" && !t.empty()) { op = t; break; }
          }
          if(op == "&&") {
            auto l{ as_cond(tu, ch[0]) };
            auto r{ as_cond(tu, ch[1]) };
            return (l.empty() || r.empty()) ? "" : "(and " + l + " " + r + ")";
          }
          if(op == "||") {
            auto l{ as_cond(tu, ch[0]) };
            auto r{ as_cond(tu, ch[1]) };
            return (l.empty() || r.empty()) ? "" : "(or " + l + " " + r + ")";
          }
          auto l{ ast_expr(tu, ch[0]) };
          auto r{ ast_expr(tu, ch[1]) };
          if(l.empty() || r.empty()) return "";
          if(op == "==") return "(= " + l + " " + r + ")";
          if(op == "!=") return "(not= " + l + " " + r + ")";
          if(op == "+" || op == "-" || op == "*" ||
             op == "<" || op == "<=" || op == ">" || op == ">=") {
            return "(" + op + " " + l + " " + r + ")";
          }
          if(op == "/") {
            auto ct{ clang_getCanonicalType(clang_getCursorType(c)) };
            bool is_fp = (ct.kind == CXType_Float || ct.kind == CXType_Double);
            return (is_fp ? "(/ " : "(quot ") + l + " " + r + ")";
          }
          if(op == "%") return "(mod " + l + " " + r + ")";
          if(op == "&") return "(bit-and " + l + " " + r + ")";
          if(op == "|") return "(bit-or " + l + " " + r + ")";
          if(op == "^") return "(bit-xor " + l + " " + r + ")";
          if(op == "<<") return "(bit-shift-left " + l + " " + r + ")";
          if(op == ">>") {
            auto ct{ clang_getCanonicalType(clang_getCursorType(c)) };
            bool is_unsigned = (ct.kind == CXType_UChar || ct.kind == CXType_UShort ||
                                ct.kind == CXType_UInt || ct.kind == CXType_ULong ||
                                ct.kind == CXType_ULongLong);
            return (is_unsigned ? "(unsigned-bit-shift-right " : "(bit-shift-right ") + l + " " + r + ")";
          }
        }
        return token_expr(tu, c);
      }
      if(k == CXCursor_ConditionalOperator) {
        auto ch{ cursor_children(c) };
        if(ch.size() == 3) {
          auto cond{ as_cond(tu, ch[0]) };
          auto t{ ast_expr(tu, ch[1]) };
          auto e{ ast_expr(tu, ch[2]) };
          if(!cond.empty() && !t.empty() && !e.empty()) {
            return "(if " + cond + " " + t + " " + e + ")";
          }
        }
        return "";
      }
      return token_expr(tu, c);
    }

    std::string ast_stmts(CXTranslationUnit tu, std::vector<CXCursor> const &stmts, size_t idx) {
      while(idx < stmts.size()) {
        auto c{ stmts[idx] };
        auto k{ clang_getCursorKind(c) };
        if(k == CXCursor_CompoundStmt) {
          auto ch{ cursor_children(c) };
          auto r{ ast_stmts(tu, ch, 0) };
          if(!r.empty()) return r;
          ++idx;
          continue;
        }
        if(k == CXCursor_ReturnStmt) {
          auto ch{ cursor_children(c) };
          return ch.empty() ? "" : ast_expr(tu, ch[0]);
        }
        if(k == CXCursor_IfStmt) {
          auto ch{ cursor_children(c) };
          if(ch.size() >= 2) {
            auto cond{ as_cond(tu, ch[0]) };
            auto then_s{ ast_stmts(tu, { ch[1] }, 0) };
            auto else_s{ (ch.size() >= 3) ? ast_stmts(tu, { ch[2] }, 0)
                                          : ast_stmts(tu, stmts, idx + 1) };
            if(!cond.empty() && !then_s.empty() && !else_s.empty()) {
              return "(if " + cond + " " + then_s + " " + else_s + ")";
            }
          }
          return "";
        }
        if(k == CXCursor_DeclStmt) {
          auto ch{ cursor_children(c) };
          if(ch.size() == 1 && clang_getCursorKind(ch[0]) == CXCursor_VarDecl) {
            auto vname{ cxstr(clang_getCursorSpelling(ch[0])) };
            auto vch{ cursor_children(ch[0]) };
            std::string init_s;
            for(auto const &sub : vch) {
              auto sk{ clang_getCursorKind(sub) };
              if(sk == CXCursor_TypeRef || sk == CXCursor_NamespaceRef) continue;
              init_s = ast_expr(tu, sub);
              if(!init_s.empty()) break;
            }
            auto rest{ ast_stmts(tu, stmts, idx + 1) };
            if(!vname.empty() && !init_s.empty() && !rest.empty()) {
              return "(let [" + vname + " " + init_s + "] " + rest + ")";
            }
          }
        }
        ++idx;
      }
      return "";
    }

    struct body_ctx {
      CXTranslationUnit tu;
      std::string body;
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

    std::string extract_method_body(CXTranslationUnit tu, CXCursor method) {
      auto ch{ cursor_children(method) };
      for(auto const &sub : ch) {
        if(clang_getCursorKind(sub) == CXCursor_CompoundStmt) {
          auto r{ ast_stmts(tu, { sub }, 0) };
          if(!r.empty()) return r;
        }
      }
      return "";
    }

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
          auto mbody{ extract_method_body(fc->tu, child) };
          bool throws{ false };
          clang_visitChildren(child, [](CXCursor cc, CXCursor, CXClientData d) {
            auto *out{ static_cast<bool *>(d) };
            if(clang_getCursorKind(cc) == CXCursor_CXXThrowExpr) { *out = true; }
            return CXChildVisit_Recurse;
          }, &throws);
          rs->methods.push_back("{:name " + mname + " :ret " + ret +
                                " :args [" + args + "] :body " +
                                (mbody.empty() ? std::string("nil") : mbody) +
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
        "typedef long ssize_t;\n";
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
            if(cxstr(clang_getCursorSpelling(t)) == cxstr(clang_getCursorSpelling(decl))) {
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

  jank::runtime::object_ref read_forms(jank::runtime::object_ref path) {
    auto const file{ to_std(path) };
    std::ifstream in{ file };
    if(!in) {
      throw std::runtime_error("cannot open " + file);
    }
    std::stringstream buf;
    buf << in.rdbuf();
    auto const code{ buf.str() };
    std::vector<jank::runtime::object_ref> forms;
    for(uint64_t n{ 1 };; ++n) {
      auto const form{ jank::runtime::__rt_ctx->read_string(
        jtl::immutable_string{ code.data(), code.size() }, reader_opts(), n) };
      if(form == eof_sentinel()) {
        break;
      }
      forms.push_back(form);
    }
    jank::runtime::object_ref list{};
    for(auto it{ forms.rbegin() }; it != forms.rend(); ++it) {
      list = jank::runtime::make_box<jank::runtime::obj::cons>(*it, list);
    }
    return list;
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

  /* With all of it, clang describes jank's own classes again for each snippet, and LLVM
   * compares each description with all earlier ones that look alike. So a process gets slower
   * with everything it compiles: most of the time of a check was that. */
  void keep_only_lines() {
#ifdef JANK2LEAN_CLANG
    auto const interpreter{ jank::runtime::__rt_ctx->jit_prc.interpreter.lock() };
    auto &opts{ const_cast<clang::CodeGenOptions &>(
      (*interpreter)->getCompilerInstance()->getCodeGenOpts()) };
    if(opts.getDebugInfo() > llvm::codegenoptions::DebugLineTablesOnly) {
      opts.setDebugInfo(llvm::codegenoptions::DebugLineTablesOnly);
    }
#endif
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
