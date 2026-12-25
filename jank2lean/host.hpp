#pragma once

/* What loads the bridge to Lean (jank2lean.bridge) and builds a project's Lean libraries. */

#include <jank_kernel.hpp>
#include <jank/runtime/context.hpp>
#include <jank/util/environment.hpp>

#include <cstdio>
#include <cstdlib>
#include <dlfcn.h>
#include <filesystem>
#include <stdexcept>
#include <string>
#include <sys/wait.h>

namespace jank2lean::host
{
  /* Runs the script `name` of jank2lean, and returns the last line it prints, which only an
   * `optional` one can leave out. What it says while it works goes to stderr. */
  inline std::string
  run_script(std::string const &name, std::string const &args, bool const optional = false)
  {
    namespace fs = std::filesystem;
    auto const dir{ fs::absolute(fs::path{ jank2lean_header_path }).parent_path() };
    std::string const command{ "bash '" + (dir / name).string() + "' " + args };
    auto const pipe{ popen(command.c_str(), "r") };
    if(!pipe)
    {
      throw std::runtime_error{ "jank2lean: can't run " + command };
    }
    std::string out;
    for(int c; (c = std::fgetc(pipe)) != EOF;)
    {
      out += static_cast<char>(c);
    }
    auto const status{ pclose(pipe) };
    while(!out.empty() && out.back() == '\n')
    {
      out.pop_back();
    }
    if(status != 0 || (out.empty() && !optional))
    {
      throw std::runtime_error{ "jank2lean: this didn't work (see above): " + command };
    }
    return out;
  }

  inline std::string jank_and_resources()
  {
    return std::string{ "'" } + jank::util::process_path().c_str() + "' '"
      + jank::util::resource_dir().c_str() + "'";
  }

  /* Whether the project that this process runs in uses Lean libraries. */
  inline bool has_libraries()
  {
    return std::filesystem::exists("lean/lakefile.toml");
  }

  inline void build_modules(std::string const &modules)
  {
    if(has_libraries())
    {
      run_script("lean-libraries.sh", "lean " + modules);
    }
  }

  inline void load_bridge()
  {
    auto const library{ run_script("build-bridge.sh", jank_and_resources()) };
    if(has_libraries())
    {
      /* Lean reads it when it starts. */
      auto const had{ std::getenv("LEAN_PATH") };
      auto const path{ run_script("lean-libraries.sh", "lean") };
      setenv("LEAN_PATH", (had ? path + ":" + had : path).c_str(), 1);
    }
    auto const bridge{ dlopen(library.c_str(), RTLD_NOW | RTLD_GLOBAL) };
    if(!bridge)
    {
      throw std::runtime_error{ std::string{ "jank2lean: can't load the bridge to Lean: " } + dlerror() };
    }
    /* Looked up, as this code is linked before the bridge is loaded. */
    if(auto const keep_only_lines{ dlsym(bridge, "jank2lean_keep_only_lines") })
    {
      reinterpret_cast<void (*)()>(keep_only_lines)();
    }
    /* The rest of jank2lean is loaded from its compiled modules, unless the source is asked
     * for (:reload). jank finds a module by its object file and then uses what is in the
     * process, which is what the library is for. */
    auto const modules{ run_script("compile-modules.sh", jank_and_resources(), true) };
    if(!modules.empty() && dlopen(modules.c_str(), RTLD_NOW | RTLD_GLOBAL))
    {
      jank::runtime::__rt_ctx->module_loader.add_path(
        std::filesystem::path{ modules }.parent_path().string());
    }
  }
}
