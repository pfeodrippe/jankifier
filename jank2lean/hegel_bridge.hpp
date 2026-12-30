#pragma once

/* Self-contained C++20 dlopen bridge to libhegel (v0.53.10 C ABI) for jank2lean.hegel.
 * Kept strictly outside kernel.cpp / Lean prover TCB and uses zero jank internal headers
 * so property-based testing and shrinking load cleanly on Linux and macOS with zero Lean overhead. */

#include <cfloat>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <dlfcn.h>
#include <filesystem>
#include <limits>
#include <memory>
#include <mutex>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <vector>

namespace jank2lean::hegel
{
  /* Exact libhegel v0.53.10 C ABI types. */
  enum hegel_result_t : int32_t
  {
    HEGEL_OK = 0,
    HEGEL_E_STOP_TEST = -1,
    HEGEL_E_ASSUME = -2,
    HEGEL_E_BACKEND = -3,
    HEGEL_E_INVALID_HANDLE = -4,
    HEGEL_E_INVALID_ARG = -5,
    HEGEL_E_ALREADY_COMPLETE = -6,
    HEGEL_E_NOT_COMPLETE = -7,
    HEGEL_E_INTERNAL = -8,
    HEGEL_E_CONCURRENT_USE = -9,
    HEGEL_E_RETRY = -10,
    HEGEL_E_NOT_FOUND = -11,
  };

  enum hegel_status_t : uint32_t
  {
    HEGEL_STATUS_VALID = 0,
    HEGEL_STATUS_INVALID = 1,
    HEGEL_STATUS_OVERRUN = 2,
    HEGEL_STATUS_INTERESTING = 3,
  };

  enum hegel_run_status_t : int32_t
  {
    HEGEL_RUN_STATUS_PASSED = 0,
    HEGEL_RUN_STATUS_FAILED = 1,
    HEGEL_RUN_STATUS_ERROR = 2,
  };

  enum hegel_verbosity_t : uint32_t
  {
    HEGEL_VERBOSITY_NORMAL = 0,
    HEGEL_VERBOSITY_QUIET = 1,
    HEGEL_VERBOSITY_VERBOSE = 2,
    HEGEL_VERBOSITY_DEBUG = 3,
  };

  struct hegel_context_t;
  struct hegel_settings_t;
  struct hegel_run_t;
  struct hegel_test_case_t;
  struct hegel_run_result_t;
  struct hegel_failure_t;
  struct hegel_collection_t;
  struct hegel_string_generator_t;

  struct hegel_string_t
  {
    const char *data;
    size_t len;
  };
  using hegel_owned_string_t = hegel_string_t;

  struct hegel_generate_bytes_result_t
  {
    uint8_t *data;
    size_t len;
  };

  using hegel_output_callback_t = void (*)(void *user_data, hegel_string_t line);

  inline hegel_string_t to_hstr(std::string const &s)
  {
    return hegel_string_t{ s.empty() ? nullptr : s.data(), s.size() };
  }

  inline std::string from_hstr(hegel_string_t const s)
  {
    if(!s.data || s.len == 0)
    {
      return {};
    }
    return std::string{ s.data, s.len };
  }

  struct Lib
  {
    void *handle{ nullptr };
    std::string lib_path;
    std::string error;

    hegel_context_t *(*context_new)(){ nullptr };
    hegel_result_t (*context_free)(hegel_context_t *){ nullptr };
    hegel_string_t (*context_last_error)(hegel_context_t const *){ nullptr };

    hegel_result_t (*settings_new)(hegel_context_t *, hegel_settings_t **){ nullptr };
    hegel_result_t (*settings_free)(hegel_context_t *, hegel_settings_t *){ nullptr };
    hegel_result_t (*settings_set_test_cases)(hegel_context_t *, hegel_settings_t *, uint64_t){ nullptr };
    hegel_result_t (*settings_set_verbosity)(hegel_context_t *, hegel_settings_t *, uint32_t){ nullptr };
    hegel_result_t (*settings_set_seed)(hegel_context_t *, hegel_settings_t *, uint64_t, bool){ nullptr };
    hegel_result_t (*settings_set_derandomize)(hegel_context_t *, hegel_settings_t *, bool){ nullptr };
    hegel_result_t (*settings_set_database)(hegel_context_t *, hegel_settings_t *, hegel_string_t const *){ nullptr };
    hegel_result_t (*settings_set_phases)(hegel_context_t *, hegel_settings_t *, uint32_t){ nullptr };
    hegel_result_t (*settings_set_suppress_health_check)(hegel_context_t *, hegel_settings_t *, uint32_t){ nullptr };
    hegel_result_t (*settings_set_stop_on_first_failure)(hegel_context_t *, hegel_settings_t *, bool){ nullptr };
    hegel_result_t (*settings_set_report_multiple_failures)(hegel_context_t *, hegel_settings_t *, bool){ nullptr };

    hegel_result_t (*run_start)(hegel_context_t *, hegel_settings_t const *, hegel_output_callback_t, void *, hegel_run_t **){ nullptr };
    hegel_result_t (*run_start_blob)(hegel_context_t *, hegel_settings_t const *, hegel_string_t, hegel_output_callback_t, void *, hegel_run_t **){ nullptr };
    hegel_result_t (*run_free)(hegel_context_t *, hegel_run_t *){ nullptr };

    hegel_result_t (*next_test_case)(hegel_context_t *, hegel_run_t *, hegel_test_case_t **){ nullptr };
    hegel_result_t (*test_case_free)(hegel_context_t *, hegel_test_case_t *){ nullptr };
    hegel_result_t (*mark_complete)(hegel_context_t *, hegel_test_case_t *, uint32_t, hegel_string_t const *, hegel_string_t const *, hegel_string_t const *){ nullptr };

    hegel_result_t (*run_result)(hegel_context_t *, hegel_run_t *, hegel_run_result_t **){ nullptr };
    hegel_result_t (*run_result_free)(hegel_context_t *, hegel_run_result_t *){ nullptr };
    hegel_result_t (*run_result_status)(hegel_context_t *, hegel_run_result_t const *, hegel_run_status_t *){ nullptr };
    hegel_result_t (*run_result_failure_count)(hegel_context_t *, hegel_run_result_t const *, size_t *){ nullptr };
    hegel_result_t (*run_result_failure)(hegel_context_t *, hegel_run_result_t const *, size_t, hegel_failure_t **){ nullptr };
    hegel_result_t (*run_result_error)(hegel_context_t *, hegel_run_result_t const *, hegel_string_t const **){ nullptr };

    hegel_result_t (*failure_free)(hegel_context_t *, hegel_failure_t *){ nullptr };
    hegel_result_t (*failure_origin)(hegel_context_t *, hegel_failure_t const *, hegel_string_t *){ nullptr };
    hegel_result_t (*failure_reproduction_blob)(hegel_context_t *, hegel_failure_t const *, hegel_string_t const **){ nullptr };
    hegel_result_t (*failure_output)(hegel_context_t *, hegel_failure_t const *, hegel_string_t const **){ nullptr };
    hegel_result_t (*failure_diagnostic)(hegel_context_t *, hegel_failure_t const *, hegel_string_t const **){ nullptr };

    hegel_result_t (*generate_boolean)(hegel_context_t *, hegel_test_case_t *, double, bool, bool, bool *){ nullptr };
    hegel_result_t (*generate_integer)(hegel_context_t *, hegel_test_case_t *, int64_t, int64_t, int64_t *){ nullptr };
    hegel_result_t (*generate_float)(hegel_context_t *, hegel_test_case_t *, uint32_t, double, double, bool, bool, bool, bool, double, double *){ nullptr };
    hegel_result_t (*generate_bytes)(hegel_context_t *, hegel_test_case_t *, uint64_t, uint64_t, hegel_generate_bytes_result_t *){ nullptr };
    hegel_result_t (*generate_bytes_result_free)(hegel_context_t *, hegel_generate_bytes_result_t *){ nullptr };
    hegel_result_t (*string_generator_text)(hegel_context_t *, uint64_t, uint64_t, hegel_string_t const *, uint32_t, uint32_t, hegel_string_t const *, size_t, hegel_string_t const *, size_t, hegel_string_t, hegel_string_t, hegel_string_generator_t **){ nullptr };
    hegel_result_t (*string_generator_free)(hegel_context_t *, hegel_string_generator_t *){ nullptr };
    hegel_result_t (*generate_string)(hegel_context_t *, hegel_test_case_t *, hegel_string_generator_t const *, hegel_owned_string_t *){ nullptr };
    hegel_result_t (*owned_string_free)(hegel_context_t *, hegel_owned_string_t *){ nullptr };

    hegel_result_t (*new_collection)(hegel_context_t *, hegel_test_case_t *, uint64_t, uint64_t, hegel_collection_t **){ nullptr };
    hegel_result_t (*collection_more)(hegel_context_t *, hegel_test_case_t *, hegel_collection_t *, bool *){ nullptr };
    hegel_result_t (*collection_reject)(hegel_context_t *, hegel_test_case_t *, hegel_collection_t *, hegel_string_t const *){ nullptr };
    hegel_result_t (*collection_free)(hegel_context_t *, hegel_collection_t *){ nullptr };

    hegel_result_t (*start_span)(hegel_context_t *, hegel_test_case_t *, uint64_t){ nullptr };
    hegel_result_t (*stop_span)(hegel_context_t *, hegel_test_case_t *, bool){ nullptr };
    hegel_result_t (*target)(hegel_context_t *, hegel_test_case_t *, double, hegel_string_t){ nullptr };
    hegel_result_t (*note)(hegel_context_t *, hegel_test_case_t *, hegel_string_t){ nullptr };
    hegel_result_t (*event)(hegel_context_t *, hegel_test_case_t *, hegel_string_t){ nullptr };
  };

  inline std::string run_ensure_hegel_script()
  {
    namespace fs = std::filesystem;
    if(auto const *override_lib{ std::getenv("JANK2LEAN_HEGEL_LIB") })
    {
      if(override_lib[0] != '\0')
      {
        return std::string{ override_lib };
      }
    }
    auto const dir{ fs::absolute(fs::path{ __FILE__ }).parent_path() };
    auto const script{ dir / "ensure-hegel.sh" };
    std::string const cmd{ "bash '" + script.string() + "'" };
    auto *pipe{ popen(cmd.c_str(), "r") };
    if(!pipe)
    {
      throw std::runtime_error{ "jank2lean.hegel: failed to launch " + cmd };
    }
    std::string out;
    for(int c; (c = std::fgetc(pipe)) != EOF;)
    {
      out += static_cast<char>(c);
    }
    int const st{ pclose(pipe) };
    while(!out.empty() && (out.back() == '\n' || out.back() == '\r'))
    {
      out.pop_back();
    }
    if(st != 0 || out.empty())
    {
      throw std::runtime_error{ "jank2lean.hegel: ensure-hegel.sh failed (exit=" + std::to_string(st) + ")" };
    }
    return out;
  }

  template <typename T>
  inline bool load_sym(void *handle, char const *name, T &out, std::string &err)
  {
    void *sym{ dlsym(handle, name) };
    if(!sym)
    {
      err = std::string{ "missing symbol " } + name + ": " + (dlerror() ? dlerror() : "unknown");
      return false;
    }
    out = reinterpret_cast<T>(sym);
    return true;
  }

  inline Lib &get_lib()
  {
    static Lib lib;
    static std::once_flag once;
    std::call_once(once, []() {
      try
      {
        lib.lib_path = run_ensure_hegel_script();
        lib.handle = dlopen(lib.lib_path.c_str(), RTLD_NOW | RTLD_LOCAL);
        if(!lib.handle)
        {
          lib.error = std::string{ "dlopen failed for " } + lib.lib_path + ": " + (dlerror() ? dlerror() : "unknown");
          return;
        }
        bool ok{ true };
        ok = ok && load_sym(lib.handle, "hegel_context_new", lib.context_new, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_context_free", lib.context_free, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_context_last_error", lib.context_last_error, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_settings_new", lib.settings_new, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_settings_free", lib.settings_free, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_settings_set_test_cases", lib.settings_set_test_cases, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_settings_set_verbosity", lib.settings_set_verbosity, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_settings_set_seed", lib.settings_set_seed, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_settings_set_derandomize", lib.settings_set_derandomize, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_settings_set_database", lib.settings_set_database, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_settings_set_phases", lib.settings_set_phases, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_settings_set_suppress_health_check", lib.settings_set_suppress_health_check, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_settings_set_stop_on_first_failure", lib.settings_set_stop_on_first_failure, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_settings_set_report_multiple_failures", lib.settings_set_report_multiple_failures, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_run_start", lib.run_start, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_run_start_blob", lib.run_start_blob, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_run_free", lib.run_free, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_next_test_case", lib.next_test_case, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_test_case_free", lib.test_case_free, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_mark_complete", lib.mark_complete, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_run_result", lib.run_result, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_run_result_free", lib.run_result_free, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_run_result_status", lib.run_result_status, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_run_result_failure_count", lib.run_result_failure_count, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_run_result_failure", lib.run_result_failure, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_run_result_error", lib.run_result_error, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_failure_free", lib.failure_free, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_failure_origin", lib.failure_origin, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_failure_reproduction_blob", lib.failure_reproduction_blob, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_failure_output", lib.failure_output, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_failure_diagnostic", lib.failure_diagnostic, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_generate_boolean", lib.generate_boolean, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_generate_integer", lib.generate_integer, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_generate_float", lib.generate_float, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_generate_bytes", lib.generate_bytes, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_generate_bytes_result_free", lib.generate_bytes_result_free, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_string_generator_text", lib.string_generator_text, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_string_generator_free", lib.string_generator_free, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_generate_string", lib.generate_string, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_owned_string_free", lib.owned_string_free, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_new_collection", lib.new_collection, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_collection_more", lib.collection_more, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_collection_reject", lib.collection_reject, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_collection_free", lib.collection_free, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_start_span", lib.start_span, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_stop_span", lib.stop_span, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_target", lib.target, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_note", lib.note, lib.error);
        ok = ok && load_sym(lib.handle, "hegel_event", lib.event, lib.error);
        if(!ok)
        {
          dlclose(lib.handle);
          lib.handle = nullptr;
        }
      }
      catch(std::exception const &e)
      {
        lib.error = e.what();
        lib.handle = nullptr;
      }
    });
    return lib;
  }

  inline bool available()
  {
    return get_lib().handle != nullptr;
  }

  inline std::string init_error()
  {
    return get_lib().error;
  }

  inline std::string library_path()
  {
    return get_lib().lib_path;
  }

  struct Session
  {
    hegel_context_t *ctx{ nullptr };
    hegel_settings_t *settings{ nullptr };
    hegel_run_t *run{ nullptr };
    hegel_test_case_t *tc{ nullptr };
    hegel_run_result_t *result{ nullptr };
    std::vector<hegel_failure_t *> failures;
    std::unordered_map<int64_t, hegel_collection_t *> collections;
    int64_t next_coll_id{ 1 };
    std::unordered_map<std::string, hegel_string_generator_t *> str_gens;

    bool last_bool{ false };
    int64_t last_i64{ 0 };
    double last_f64{ 0.0 };
    std::string last_str;
    std::vector<uint8_t> last_bytes;

    ~Session()
    {
      auto &lib{ get_lib() };
      if(lib.handle)
      {
        cleanup(lib);
      }
    }

    void clear_collections(Lib &lib)
    {
      for(auto &kv : collections)
      {
        if(kv.second)
        {
          lib.collection_free(ctx, kv.second);
        }
      }
      collections.clear();
    }

    void cleanup(Lib &lib)
    {
      clear_collections(lib);
      for(auto &kv : str_gens)
      {
        if(kv.second)
        {
          lib.string_generator_free(ctx, kv.second);
        }
      }
      str_gens.clear();
      for(auto *f : failures)
      {
        if(f)
        {
          lib.failure_free(ctx, f);
        }
      }
      failures.clear();
      if(tc)
      {
        lib.test_case_free(ctx, tc);
        tc = nullptr;
      }
      if(result)
      {
        lib.run_result_free(ctx, result);
        result = nullptr;
      }
      if(run)
      {
        lib.run_free(ctx, run);
        run = nullptr;
      }
      if(settings)
      {
        lib.settings_free(ctx, settings);
        settings = nullptr;
      }
      if(ctx)
      {
        lib.context_free(ctx);
        ctx = nullptr;
      }
    }
  };

  inline std::mutex &sessions_mutex()
  {
    static std::mutex m;
    return m;
  }

  inline std::unordered_map<int64_t, std::shared_ptr<Session>> &sessions_map()
  {
    static std::unordered_map<int64_t, std::shared_ptr<Session>> m;
    return m;
  }

  inline int64_t &next_session_id()
  {
    static int64_t id{ 1 };
    return id;
  }

  inline std::shared_ptr<Session> get_session_ptr(int64_t const sid)
  {
    std::lock_guard<std::mutex> lk{ sessions_mutex() };
    auto &m{ sessions_map() };
    auto it{ m.find(sid) };
    if(it == m.end() || !it->second)
    {
      throw std::runtime_error{ "jank2lean.hegel: invalid session id " + std::to_string(sid) };
    }
    return it->second;
  }

  inline std::string ctx_err(Lib &lib, hegel_context_t *ctx)
  {
    if(!ctx)
    {
      return {};
    }
    return from_hstr(lib.context_last_error(ctx));
  }

  inline void check_ok(Lib &lib, hegel_context_t *ctx, hegel_result_t const rc, char const *what)
  {
    if(rc != HEGEL_OK)
    {
      throw std::runtime_error{
        std::string{ "jank2lean.hegel: " } + what + " failed (rc=" + std::to_string(static_cast<int>(rc))
        + "): " + ctx_err(lib, ctx)
      };
    }
  }

  inline int64_t session_start(int64_t const test_cases,
                               int64_t const seed,
                               bool const has_seed,
                               bool const derandomize,
                               std::string const &database,
                               int64_t const phases_mask,
                               int64_t const suppress_hc_mask,
                               bool const stop_on_first,
                               std::string const &replay_blob)
  {
    auto &lib{ get_lib() };
    if(!lib.handle)
    {
      throw std::runtime_error{ "jank2lean.hegel: libhegel unavailable: " + lib.error };
    }
    auto sess{ std::make_shared<Session>() };
    sess->ctx = lib.context_new();
    try
    {
      check_ok(lib, sess->ctx, lib.settings_new(sess->ctx, &sess->settings), "settings_new");
      if(test_cases > 0)
      {
        check_ok(lib, sess->ctx, lib.settings_set_test_cases(sess->ctx, sess->settings, static_cast<uint64_t>(test_cases)), "set_test_cases");
      }
      check_ok(lib, sess->ctx, lib.settings_set_verbosity(sess->ctx, sess->settings, HEGEL_VERBOSITY_QUIET), "set_verbosity");
      if(has_seed)
      {
        check_ok(lib, sess->ctx, lib.settings_set_seed(sess->ctx, sess->settings, static_cast<uint64_t>(seed), true), "set_seed");
      }
      if(derandomize)
      {
        check_ok(lib, sess->ctx, lib.settings_set_derandomize(sess->ctx, sess->settings, true), "set_derandomize");
      }
      if(database.empty())
      {
        check_ok(lib, sess->ctx, lib.settings_set_database(sess->ctx, sess->settings, nullptr), "set_database(null)");
      }
      else
      {
        auto db_s{ to_hstr(database) };
        check_ok(lib, sess->ctx, lib.settings_set_database(sess->ctx, sess->settings, &db_s), "set_database");
      }
      if(phases_mask >= 0)
      {
        check_ok(lib, sess->ctx, lib.settings_set_phases(sess->ctx, sess->settings, static_cast<uint32_t>(phases_mask)), "set_phases");
      }
      if(suppress_hc_mask > 0)
      {
        check_ok(lib, sess->ctx, lib.settings_set_suppress_health_check(sess->ctx, sess->settings, static_cast<uint32_t>(suppress_hc_mask)), "set_suppress_health_check");
      }
      check_ok(lib, sess->ctx, lib.settings_set_stop_on_first_failure(sess->ctx, sess->settings, stop_on_first), "set_stop_on_first_failure");
      check_ok(lib, sess->ctx, lib.settings_set_report_multiple_failures(sess->ctx, sess->settings, !stop_on_first), "set_report_multiple_failures");

      if(replay_blob.empty())
      {
        check_ok(lib, sess->ctx, lib.run_start(sess->ctx, sess->settings, nullptr, nullptr, &sess->run), "run_start");
      }
      else
      {
        check_ok(lib, sess->ctx, lib.run_start_blob(sess->ctx, sess->settings, to_hstr(replay_blob), nullptr, nullptr, &sess->run), "run_start_blob");
      }
    }
    catch(...)
    {
      sess->cleanup(lib);
      throw;
    }

    std::lock_guard<std::mutex> lk{ sessions_mutex() };
    int64_t const sid{ next_session_id()++ };
    sessions_map()[sid] = std::move(sess);
    return sid;
  }

  inline bool session_next_case(int64_t const sid)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    auto &s{ *sp };
    if(s.tc)
    {
      lib.test_case_free(s.ctx, s.tc);
      s.tc = nullptr;
    }
    s.clear_collections(lib);
    hegel_test_case_t *tc{ nullptr };
    check_ok(lib, s.ctx, lib.next_test_case(s.ctx, s.run, &tc), "next_test_case");
    s.tc = tc;
    return tc != nullptr;
  }

  inline void session_mark_complete(int64_t const sid,
                                    int64_t const status,
                                    std::string const &origin,
                                    std::string const &summary,
                                    std::string const &detail)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    auto &s{ *sp };
    s.clear_collections(lib);
    if(!s.tc)
    {
      return;
    }
    hegel_result_t rc{ HEGEL_OK };
    if(static_cast<uint32_t>(status) == HEGEL_STATUS_INTERESTING)
    {
      std::string const orig{ origin.empty() ? "property-failed" : origin };
      std::string summ{ summary.empty() ? orig : summary };
      for(char &c : summ)
      {
        if(c == '\n' || c == '\r')
        {
          c = ' ';
        }
      }
      std::string const det{ detail.empty() ? summ : detail };
      auto h_orig{ to_hstr(orig) };
      auto h_summ{ to_hstr(summ) };
      auto h_det{ to_hstr(det) };
      rc = lib.mark_complete(s.ctx, s.tc, HEGEL_STATUS_INTERESTING, &h_orig, &h_summ, &h_det);
    }
    else
    {
      rc = lib.mark_complete(s.ctx, s.tc, static_cast<uint32_t>(status), nullptr, nullptr, nullptr);
    }
    lib.test_case_free(s.ctx, s.tc);
    s.tc = nullptr;
    check_ok(lib, s.ctx, rc, "mark_complete");
  }

  inline int64_t session_finish(int64_t const sid)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    auto &s{ *sp };
    if(!s.result)
    {
      check_ok(lib, s.ctx, lib.run_result(s.ctx, s.run, &s.result), "run_result");
      size_t nfail{ 0 };
      check_ok(lib, s.ctx, lib.run_result_failure_count(s.ctx, s.result, &nfail), "run_result_failure_count");
      s.failures.reserve(nfail);
      for(size_t i = 0; i < nfail; ++i)
      {
        hegel_failure_t *f{ nullptr };
        check_ok(lib, s.ctx, lib.run_result_failure(s.ctx, s.result, i, &f), "run_result_failure");
        s.failures.push_back(f);
      }
    }
    hegel_run_status_t st{ HEGEL_RUN_STATUS_ERROR };
    check_ok(lib, s.ctx, lib.run_result_status(s.ctx, s.result, &st), "run_result_status");
    return static_cast<int64_t>(st);
  }

  inline int64_t result_failure_count(int64_t const sid)
  {
    auto sp{ get_session_ptr(sid) };
    return static_cast<int64_t>(sp->failures.size());
  }

  inline std::string result_error(int64_t const sid)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    auto &s{ *sp };
    if(!s.result)
    {
      return {};
    }
    hegel_string_t const *err{ nullptr };
    if(lib.run_result_error(s.ctx, s.result, &err) == HEGEL_OK && err)
    {
      return from_hstr(*err);
    }
    return {};
  }

  inline std::string failure_origin(int64_t const sid, int64_t const idx)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    auto &s{ *sp };
    if(idx < 0 || static_cast<size_t>(idx) >= s.failures.size())
    {
      return {};
    }
    hegel_string_t out{ nullptr, 0 };
    if(lib.failure_origin(s.ctx, s.failures[static_cast<size_t>(idx)], &out) == HEGEL_OK)
    {
      return from_hstr(out);
    }
    return {};
  }

  inline std::string failure_blob(int64_t const sid, int64_t const idx)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    auto &s{ *sp };
    if(idx < 0 || static_cast<size_t>(idx) >= s.failures.size())
    {
      return {};
    }
    hegel_string_t const *out{ nullptr };
    if(lib.failure_reproduction_blob(s.ctx, s.failures[static_cast<size_t>(idx)], &out) == HEGEL_OK && out)
    {
      return from_hstr(*out);
    }
    return {};
  }

  inline std::string failure_diagnostic(int64_t const sid, int64_t const idx)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    auto &s{ *sp };
    if(idx < 0 || static_cast<size_t>(idx) >= s.failures.size())
    {
      return {};
    }
    hegel_string_t const *out{ nullptr };
    if(lib.failure_diagnostic(s.ctx, s.failures[static_cast<size_t>(idx)], &out) == HEGEL_OK && out)
    {
      return from_hstr(*out);
    }
    return {};
  }

  inline void session_close(int64_t const sid)
  {
    std::shared_ptr<Session> sess;
    {
      std::lock_guard<std::mutex> lk{ sessions_mutex() };
      auto &m{ sessions_map() };
      auto it{ m.find(sid) };
      if(it != m.end())
      {
        sess = std::move(it->second);
        m.erase(it);
      }
    }
    /* Destructor of last shared_ptr cleans up libhegel handles safely. */
  }

  inline std::string last_error(int64_t const sid)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    return ctx_err(lib, sp->ctx);
  }

  /* ---- Draw primitives ---- */

  inline int64_t draw_bool(int64_t const sid, double const p)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    auto &s{ *sp };
    bool out{ false };
    auto const rc{ lib.generate_boolean(s.ctx, s.tc, p, false, false, &out) };
    if(rc == HEGEL_OK)
    {
      s.last_bool = out;
    }
    return static_cast<int64_t>(rc);
  }

  inline bool last_bool(int64_t const sid)
  {
    return get_session_ptr(sid)->last_bool;
  }

  inline int64_t draw_int(int64_t const sid, int64_t const min_v, int64_t const max_v)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    auto &s{ *sp };
    int64_t out{ 0 };
    auto const rc{ lib.generate_integer(s.ctx, s.tc, min_v, max_v, &out) };
    if(rc == HEGEL_OK)
    {
      s.last_i64 = out;
    }
    return static_cast<int64_t>(rc);
  }

  inline int64_t last_i64(int64_t const sid)
  {
    return get_session_ptr(sid)->last_i64;
  }

  inline int64_t draw_float(int64_t const sid,
                            int64_t const width,
                            double const min_v,
                            double const max_v,
                            bool const unbounded_min,
                            bool const unbounded_max,
                            bool const allow_nan,
                            bool const allow_inf)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    auto &s{ *sp };
    uint32_t const w{ width == 32 ? 32u : 64u };
    double const lo{ unbounded_min ? -std::numeric_limits<double>::infinity() : min_v };
    double const hi{ unbounded_max ? std::numeric_limits<double>::infinity() : max_v };
    double const min_nz{ w == 32 ? static_cast<double>(std::numeric_limits<float>::denorm_min())
                                 : std::numeric_limits<double>::denorm_min() };
    double out{ 0.0 };
    auto const rc{ lib.generate_float(s.ctx, s.tc, w, lo, hi, allow_nan, allow_inf, false, false, min_nz, &out) };
    if(rc == HEGEL_OK)
    {
      s.last_f64 = out;
    }
    return static_cast<int64_t>(rc);
  }

  inline double last_f64(int64_t const sid)
  {
    return get_session_ptr(sid)->last_f64;
  }

  inline int64_t draw_bytes(int64_t const sid, int64_t const min_sz, int64_t const max_sz)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    auto &s{ *sp };
    hegel_generate_bytes_result_t res{ nullptr, 0 };
    uint64_t const hi{ max_sz < 0 ? (UINT64_MAX - 1) : static_cast<uint64_t>(max_sz) };
    auto const rc{ lib.generate_bytes(s.ctx, s.tc, static_cast<uint64_t>(min_sz < 0 ? 0 : min_sz), hi, &res) };
    if(rc == HEGEL_OK)
    {
      s.last_bytes.assign(res.data, res.data + res.len);
      lib.generate_bytes_result_free(s.ctx, &res);
    }
    return static_cast<int64_t>(rc);
  }

  inline int64_t last_bytes_len(int64_t const sid)
  {
    return static_cast<int64_t>(get_session_ptr(sid)->last_bytes.size());
  }

  inline int64_t last_byte_at(int64_t const sid, int64_t const idx)
  {
    auto sp{ get_session_ptr(sid) };
    if(idx < 0 || static_cast<size_t>(idx) >= sp->last_bytes.size())
    {
      return -1;
    }
    return static_cast<int64_t>(sp->last_bytes[static_cast<size_t>(idx)]);
  }

  inline int64_t draw_string(int64_t const sid,
                             int64_t const min_sz,
                             int64_t const max_sz,
                             std::string const &codec,
                             int64_t const min_cp,
                             int64_t const max_cp,
                             std::string const &include_chars,
                             std::string const &exclude_chars)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    auto &s{ *sp };
    /* P5-09 fix: collision-free length-prefixed cache key. */
    std::string const key{
      std::to_string(min_sz) + "|" + std::to_string(max_sz) + "|"
      + std::to_string(min_cp) + "|" + std::to_string(max_cp) + "|"
      + std::to_string(codec.size()) + ":" + codec + "|"
      + std::to_string(include_chars.size()) + ":" + include_chars + "|"
      + std::to_string(exclude_chars.size()) + ":" + exclude_chars
    };
    hegel_string_generator_t *gen{ nullptr };
    auto it{ s.str_gens.find(key) };
    if(it != s.str_gens.end())
    {
      gen = it->second;
    }
    else
    {
      uint64_t const lo{ static_cast<uint64_t>(min_sz < 0 ? 0 : min_sz) };
      uint64_t const hi{ max_sz < 0 ? (UINT64_MAX - 1) : static_cast<uint64_t>(max_sz) };
      uint32_t const lo_cp{ static_cast<uint32_t>(min_cp < 0 ? 0 : min_cp) };
      uint32_t const hi_cp{ max_cp < 0 ? UINT32_MAX : static_cast<uint32_t>(max_cp) };
      hegel_string_t codec_h{ to_hstr(codec) };
      hegel_string_t const *codec_ptr{ codec.empty() ? nullptr : &codec_h };
      auto const grc{ lib.string_generator_text(s.ctx, lo, hi, codec_ptr, lo_cp, hi_cp,
                                                nullptr, 0, nullptr, 0,
                                                to_hstr(include_chars), to_hstr(exclude_chars),
                                                &gen) };
      if(grc != HEGEL_OK)
      {
        return static_cast<int64_t>(grc);
      }
      s.str_gens[key] = gen;
    }
    hegel_owned_string_t out{ nullptr, 0 };
    auto const rc{ lib.generate_string(s.ctx, s.tc, gen, &out) };
    if(rc == HEGEL_OK)
    {
      s.last_str = from_hstr(out);
      lib.owned_string_free(s.ctx, &out);
    }
    return static_cast<int64_t>(rc);
  }

  inline std::string last_str(int64_t const sid)
  {
    return get_session_ptr(sid)->last_str;
  }

  inline int64_t collection_new(int64_t const sid, int64_t const min_sz, int64_t const max_sz)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    auto &s{ *sp };
    hegel_collection_t *coll{ nullptr };
    uint64_t const lo{ static_cast<uint64_t>(min_sz < 0 ? 0 : min_sz) };
    uint64_t const hi{ max_sz < 0 ? (UINT64_MAX - 1) : static_cast<uint64_t>(max_sz) };
    auto const rc{ lib.new_collection(s.ctx, s.tc, lo, hi, &coll) };
    if(rc != HEGEL_OK)
    {
      return static_cast<int64_t>(rc);
    }
    int64_t const cid{ s.next_coll_id++ };
    s.collections[cid] = coll;
    return cid;
  }

  inline int64_t collection_more(int64_t const sid, int64_t const cid)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    auto &s{ *sp };
    auto it{ s.collections.find(cid) };
    if(it == s.collections.end() || !it->second)
    {
      return static_cast<int64_t>(HEGEL_E_INVALID_HANDLE);
    }
    bool more{ false };
    auto const rc{ lib.collection_more(s.ctx, s.tc, it->second, &more) };
    if(rc == HEGEL_OK)
    {
      s.last_bool = more;
    }
    return static_cast<int64_t>(rc);
  }

  inline int64_t collection_reject(int64_t const sid, int64_t const cid, std::string const &why)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    auto &s{ *sp };
    auto it{ s.collections.find(cid) };
    if(it == s.collections.end() || !it->second)
    {
      return static_cast<int64_t>(HEGEL_E_INVALID_HANDLE);
    }
    hegel_string_t w{ to_hstr(why) };
    return static_cast<int64_t>(lib.collection_reject(s.ctx, s.tc, it->second, why.empty() ? nullptr : &w));
  }

  inline void collection_free(int64_t const sid, int64_t const cid)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    auto &s{ *sp };
    auto it{ s.collections.find(cid) };
    if(it != s.collections.end())
    {
      if(it->second)
      {
        lib.collection_free(s.ctx, it->second);
      }
      s.collections.erase(it);
    }
  }

  inline int64_t span_start(int64_t const sid, int64_t const label)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    return static_cast<int64_t>(lib.start_span(sp->ctx, sp->tc, static_cast<uint64_t>(label)));
  }

  inline int64_t span_stop(int64_t const sid, bool const discard)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    return static_cast<int64_t>(lib.stop_span(sp->ctx, sp->tc, discard));
  }

  inline int64_t target(int64_t const sid, double const value, std::string const &label)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    return static_cast<int64_t>(lib.target(sp->ctx, sp->tc, value, to_hstr(label)));
  }

  inline int64_t note(int64_t const sid, std::string const &text)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    return static_cast<int64_t>(lib.note(sp->ctx, sp->tc, to_hstr(text)));
  }

  inline int64_t event(int64_t const sid, std::string const &label)
  {
    auto &lib{ get_lib() };
    auto sp{ get_session_ptr(sid) };
    return static_cast<int64_t>(lib.event(sp->ctx, sp->tc, to_hstr(label)));
  }

  /* ---- Dynamic shared-library C-ABI caller for fast in-process Zig differential fuzzing ---- */

  struct DynLib
  {
    void *handle{ nullptr };
    using fn6_t = int64_t (*)(int64_t, int64_t, int64_t, int64_t, int64_t, int64_t);
    fn6_t entry{ nullptr };

    ~DynLib()
    {
      if(handle)
      {
        dlclose(handle);
        handle = nullptr;
      }
    }
  };

  inline std::mutex &dyn_mutex()
  {
    static std::mutex m;
    return m;
  }

  inline std::unordered_map<int64_t, std::shared_ptr<DynLib>> &dyn_map()
  {
    static std::unordered_map<int64_t, std::shared_ptr<DynLib>> m;
    return m;
  }

  inline int64_t &next_dyn_id()
  {
    static int64_t id{ 1 };
    return id;
  }

  inline int64_t dyn_open(std::string const &path, std::string const &sym_name)
  {
    void *h{ dlopen(path.c_str(), RTLD_NOW | RTLD_LOCAL) };
    if(!h)
    {
      throw std::runtime_error{ "jank2lean.hegel: dyn_open dlopen failed for " + path + ": "
                                + (dlerror() ? dlerror() : "unknown") };
    }
    void *sym{ dlsym(h, sym_name.c_str()) };
    if(!sym)
    {
      dlclose(h);
      throw std::runtime_error{ "jank2lean.hegel: dyn_open dlsym failed for " + sym_name + ": "
                                + (dlerror() ? dlerror() : "unknown") };
    }
    auto dl{ std::make_shared<DynLib>() };
    dl->handle = h;
    dl->entry = reinterpret_cast<DynLib::fn6_t>(sym);
    std::lock_guard<std::mutex> lk{ dyn_mutex() };
    int64_t const did{ next_dyn_id()++ };
    dyn_map()[did] = std::move(dl);
    return did;
  }

  inline int64_t dyn_call_i64_6(int64_t const did,
                                int64_t const a0,
                                int64_t const a1,
                                int64_t const a2,
                                int64_t const a3,
                                int64_t const a4,
                                int64_t const a5)
  {
    std::shared_ptr<DynLib> dl;
    {
      std::lock_guard<std::mutex> lk{ dyn_mutex() };
      auto it{ dyn_map().find(did) };
      if(it == dyn_map().end() || !it->second || !it->second->entry)
      {
        throw std::runtime_error{ "jank2lean.hegel: invalid dyn handle " + std::to_string(did) };
      }
      dl = it->second;
    }
    return dl->entry(a0, a1, a2, a3, a4, a5);
  }

  inline void dyn_close(int64_t const did)
  {
    std::shared_ptr<DynLib> dl;
    {
      std::lock_guard<std::mutex> lk{ dyn_mutex() };
      auto it{ dyn_map().find(did) };
      if(it != dyn_map().end())
      {
        dl = std::move(it->second);
        dyn_map().erase(it);
      }
    }
  }
}
