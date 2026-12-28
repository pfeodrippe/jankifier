#pragma once

/* What loads the bridge to Lean (jank2lean.bridge) and builds a project's Lean libraries. */

#include <jank_kernel.hpp>
#include <jank/runtime/context.hpp>
#include <jank/runtime/core/make_box.hpp>
#include <jank/runtime/obj/persistent_vector.hpp>
#include <jank/util/cli.hpp>
#include <jank/util/environment.hpp>

#include <cstdio>
#include <cstdlib>
#include <dlfcn.h>
#include <filesystem>
#include <fstream>
#include <sstream>
#include <stdexcept>
#include <string>
#include <sys/wait.h>
#include <unistd.h>
#include <vector>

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

  inline std::string shell_single_quote(std::string const &s)
  {
    std::string out{ "'" };
    for(char const c : s)
    {
      if(c == '\'') { out += "'\\''"; }
      else { out += c; }
    }
    out += "'";
    return out;
  }

  inline std::string jank_and_resources()
  {
    return shell_single_quote(jank::util::process_path().c_str()) + " "
      + shell_single_quote(jank::util::resource_dir().c_str());
  }

  inline std::string jank_resources_and_modules()
  {
    return jank_and_resources() + " "
      + shell_single_quote(jank::util::cli::opts.module_path.c_str());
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
    auto const modules{ run_script("compile-modules.sh", jank_resources_and_modules(), true) };
    if(!modules.empty() && dlopen(modules.c_str(), RTLD_NOW | RTLD_GLOBAL))
    {
      jank::runtime::__rt_ctx->module_loader.add_path(
        std::filesystem::path{ modules }.parent_path().string());
    }
  }

  inline int64_t file_size(std::string const &path)
  {
    std::error_code ec;
    auto const sz{ std::filesystem::file_size(path, ec) };
    if(ec) { return -1; }
    return static_cast<int64_t>(sz);
  }

  inline jank::runtime::object_ref
  read_bytes_range(std::string const &path, int64_t const offset, int64_t const length)
  {
    std::ifstream in(path, std::ios::binary);
    if(!in)
    {
      throw std::runtime_error{ "jank2lean.host: can't open binary file: " + path };
    }
    if(offset > 0)
    {
      in.seekg(offset, std::ios::beg);
    }
    std::vector<unsigned char> buf(length > 0 ? static_cast<size_t>(length) : 0);
    if(length > 0)
    {
      in.read(reinterpret_cast<char *>(buf.data()), static_cast<std::streamsize>(length));
      buf.resize(static_cast<size_t>(in.gcount()));
    }
    auto vec{ jank::runtime::make_box<jank::runtime::obj::persistent_vector>() };
    for(unsigned char const b : buf)
    {
      vec = vec->conj(jank::runtime::make_box(static_cast<jank::i64>(b)));
    }
    return vec;
  }

  inline std::string read_text_file(std::string const &path)
  {
    std::ifstream in(path, std::ios::binary);
    if(!in)
    {
      throw std::runtime_error{ "jank2lean.host: can't open text file: " + path };
    }
    std::ostringstream ss;
    ss << in.rdbuf();
    return ss.str();
  }

  inline bool write_text_file(std::string const &path, std::string const &text)
  {
    std::ofstream out(path, std::ios::binary | std::ios::trunc);
    if(!out)
    {
      throw std::runtime_error{ "jank2lean.host: can't write text file: " + path };
    }
    out.write(text.data(), static_cast<std::streamsize>(text.size()));
    return static_cast<bool>(out);
  }

  inline std::string make_temp_dir(std::string const &prefix)
  {
    std::string tmpl{ "/tmp/" + prefix + "-XXXXXX" };
    std::vector<char> buf(tmpl.begin(), tmpl.end());
    buf.push_back('\0');
    if(!mkdtemp(buf.data()))
    {
      throw std::runtime_error{ "jank2lean.host: mkdtemp failed for prefix: " + prefix };
    }
    return std::string{ buf.data() };
  }

  inline bool remove_path_all(std::string const &path)
  {
    std::error_code ec;
    std::filesystem::remove_all(path, ec);
    return !ec;
  }

  inline std::string edn_escape(std::string const &s)
  {
    std::string out{ "\"" };
    out.reserve(s.size() + 8);
    for(unsigned char const c : s)
    {
      switch(c)
      {
        case '\\': out += "\\\\"; break;
        case '"': out += "\\\""; break;
        case '\n': out += "\\n"; break;
        case '\r': out += "\\r"; break;
        case '\t': out += "\\t"; break;
        default:
          if(c >= 32 && c < 127) { out += static_cast<char>(c); }
          else { out += ' '; }
          break;
      }
    }
    out += "\"";
    return out;
  }

  inline std::string exec_command(std::string const &cmd)
  {
    auto const pipe{ popen(cmd.c_str(), "r") };
    if(!pipe)
    {
      throw std::runtime_error{ "jank2lean.host: popen failed: " + cmd };
    }
    std::string out;
    char chunk[4096];
    while(auto const n{ std::fread(chunk, 1, sizeof(chunk), pipe) })
    {
      out.append(chunk, n);
    }
    int const status{ pclose(pipe) };
    int const code{ WIFEXITED(status) ? WEXITSTATUS(status) : -1 };
    return "{:exit " + std::to_string(code) + " :out " + edn_escape(out) + "}";
  }
}
