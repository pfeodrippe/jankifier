#include "jank_kernel.hpp"

#include <jank/runtime/core/make_box.hpp>
#include <jank/runtime/obj/cons.hpp>
#include <jank/runtime/obj/persistent_string.hpp>
#include <jank/runtime/obj/symbol.hpp>
#include <jank/runtime/rtti.hpp>
#include <jank/runtime/context.hpp>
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
#include <kernel/declaration.h>
#include <kernel/environment.h>

#include <cstdlib>
#include <fstream>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <vector>

extern "C" lean_object *l_String_toName(lean_object *);
extern "C" lean_object *l_Lean_Environment_evalConst(lean_object *, lean_object *, lean_object *, lean_object *, uint8_t);
extern lean_object *l_Lean_Options_empty;
extern "C" lean_object *lean_expr_mk_const(lean_object *, lean_object *);
extern "C" lean_object *lean_expr_mk_app(lean_object *, lean_object *);
extern "C" lean_object *lean_expr_mk_bvar(lean_object *);
extern "C" lean_object *lean_expr_mk_sort(lean_object *);
extern "C" lean_object *lean_expr_mk_lambda(lean_object *, lean_object *, lean_object *, uint8_t);
extern "C" lean_object *lean_expr_mk_forall(lean_object *, lean_object *, lean_object *, uint8_t);
extern "C" lean_object *lean_level_mk_zero(lean_object *);
extern "C" lean_object *lean_level_mk_succ(lean_object *);
extern "C" lean_object *lean_level_mk_param(lean_object *);
extern "C" lean_object *
lean_mk_definition_val(lean_object *, lean_object *, lean_object *, lean_object *, lean_object *,
                       uint8_t, lean_object *);

namespace {
  lean_object *g_env{ nullptr };
  lean_object *g_host_env{ nullptr };
  std::vector<lean_object *> g_exprs;

  /* Keep the source of every top-level def the host has seen, keyed by
   * "ns/name". The model builder walks this at theorem-call time, so
   * redefining a function in the REPL automatically changes the model. */
  std::unordered_map<std::string, std::string> g_defs;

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

  void capture_form(jank::runtime::object_ref const form, std::string const &code,
                    std::string &tracked_ns, std::vector<std::string> *keys = nullptr) {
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

  lean_object *mk_true_or_error(jank::runtime::object_ref const &type,
                                jank::runtime::object_ref const &proof,
                                std::string const &name) {
    if(!g_env) {
      throw std::runtime_error("no Lean environment; call jankSetEnv first");
    }
    auto const n{ mk_name(name) };
    auto const all{ lean_alloc_ctor(1, 2, 0) };
    lean_inc(n);
    lean_ctor_set(all, 0, n);
    lean_ctor_set(all, 1, lean_box(0));
    auto const te{ expr_at(to_std(type)) };
    auto const pe{ expr_at(to_std(proof)) };
    lean_inc(te);
    lean_inc(pe);
    auto const def{ lean_mk_definition_val(n, lean_box(0), te, pe, lean_box(0), 0, all) };
    auto const decl{ lean_alloc_ctor(static_cast<unsigned>(lean::declaration_kind::Definition), 1, 0) };
    lean_ctor_set(decl, 0, def);
    lean::declaration const d{ decl };
    lean::environment const env{ g_env, true };
    /* Check the declaration against the kernel environment handed over by Lean. The
       resulting environment is not kept: the demo proofs are independent, and swapping it
       in for later checks is not stable. */
    auto const new_env{ env.add(d, true) };
    (void)new_env;
    return nullptr;
  }
}

extern "C" LEAN_EXPORT lean_object *l_jankSetEnv(lean_object *env, lean_object *) {
  lean_inc(env);
  if(g_env) {
    lean_dec(g_env);
  }
  g_env = env;
  return lean_io_result_mk_ok(lean_box(0));
}

extern "C" LEAN_EXPORT lean_object *jankSetEnv(lean_object *env, lean_object *world) {
  return l_jankSetEnv(env, world);
}

extern "C" LEAN_EXPORT lean_object *l_jankSetHostEnv(lean_object *env, lean_object *) {
  lean_inc(env);
  if(g_host_env) {
    lean_dec(g_host_env);
  }
  g_host_env = env;
  return lean_io_result_mk_ok(lean_box(0));
}

extern "C" LEAN_EXPORT lean_object *jankSetHostEnv(lean_object *env, lean_object *world) {
  return l_jankSetHostEnv(env, world);
}

namespace lean_kernel {
  std::string current_ns_name() {
    return current_ns();
  }

  void capture_code(std::string const &code, std::string const &initial_ns, uint64_t max_forms,
                    std::vector<std::string> *keys) {
    std::string tracked_ns{ initial_ns };
    for(uint64_t n{ 1 }; max_forms == 0 || n <= max_forms; ++n) {
      auto const form{ jank::runtime::__rt_ctx->read_string(
        jtl::immutable_string{ code.data(), code.size() }, reader_opts(), n) };
      if(form == eof_sentinel()) {
        break;
      }
      capture_form(form, code, tracked_ns, keys);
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

  jank::runtime::object_ref capture_code_obj(jank::runtime::object_ref code,
                                             jank::runtime::object_ref ns) {
    try {
      std::vector<std::string> keys;
      capture_code(to_std(code), to_std(ns), 0, &keys);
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

  jank::runtime::object_ref mk_const(jank::runtime::object_ref name,
                                     jank::runtime::object_ref levels) {
    try {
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
      auto const idx{ static_cast<unsigned>(std::stoul(to_std(n))) };
      return store(lean_expr_mk_bvar(lean_unsigned_to_nat(idx)));
    } catch(std::exception const &e) {
      return jstr(std::string("error: ") + e.what());
    }
  }

  jank::runtime::object_ref mk_sort(jank::runtime::object_ref level) {
    try {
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
      if(!g_host_env) {
        return jstr("error: no host environment");
      }
      lean::name const fn{ mk_name("jankElabHost") };
      lean_object *r{ l_Lean_Environment_evalConst(
        lean_box(0), g_host_env, l_Lean_Options_empty, fn.raw(), 0) };
      if(lean_obj_tag(r) == 0) {
        lean_dec(r);
        return jstr("error: jankElabHost not found");
      }
      lean_object *f{ lean_ctor_get(r, 0) };
      lean_inc(f);
      lean_dec(r);
      lean_object *s{ lean_mk_string(to_std(code).c_str()) };
      lean_object *action{ lean_apply_1(f, s) };
      lean_object *res{ lean_apply_1(action, lean_io_mk_world()) };
      std::string out;
      if(lean_io_result_is_ok(res)) {
        lean_object *v{ lean_io_result_get_value(res) };
        out.assign(lean_string_cstr(v));
      } else {
        out = "error";
      }
      lean_dec(res);
      return jstr(out);
    } catch(std::exception const &e) {
      return jstr(std::string("error: ") + e.what());
    } catch(...) {
      return jstr("error");
    }
  }

  jank::runtime::object_ref check_constant(jank::runtime::object_ref name_obj) {
    try {
      if(!g_env) {
        return jstr("error: no Lean environment");
      }
      lean::name const name{ mk_name(to_std(name_obj)) };
      lean::environment const env{ g_env, true };
      auto const ci{ env.find(name) };
      if(!ci) {
        return jstr("error: unknown constant");
      }
      if(!ci->is_theorem() && !ci->is_definition()) {
        return jstr("error: not a theorem or definition");
      }
      auto const type{ ci->get_type() };
      auto const value{ ci->get_value() };
      static uint64_t counter{ 0 };
      auto const new_name{ mk_name(to_std(name_obj) + "-jank-check-" + std::to_string(counter++)) };
      auto const all{ lean_alloc_ctor(1, 2, 0) };
      lean_inc(new_name);
      lean_ctor_set(all, 0, new_name);
      lean_ctor_set(all, 1, lean_box(0));
      lean_inc(type.raw());
      lean_inc(value.raw());
      auto const def{ lean_mk_definition_val(new_name, lean_box(0), type.raw(), value.raw(),
                                             lean_box(0), 0, all) };
      auto const decl{ lean_alloc_ctor(static_cast<unsigned>(lean::declaration_kind::Definition), 1, 0) };
      lean_ctor_set(decl, 0, def);
      lean::declaration const d{ decl };
      auto const new_env{ env.add(d, true) };
      (void)new_env;
      return jstr("ok");
    } catch(std::exception const &e) {
      return jstr(std::string("error: ") + e.what());
    } catch(...) {
      return jstr("error");
    }
  }

  jank::runtime::object_ref add_theorem(jank::runtime::object_ref name,
                                        jank::runtime::object_ref type,
                                        jank::runtime::object_ref proof) {
    try {
      mk_true_or_error(type, proof, to_std(name));
      return jstr("ok");
    } catch(std::exception const &e) {
      return jstr(std::string("error: ") + e.what());
    }
  }
}
