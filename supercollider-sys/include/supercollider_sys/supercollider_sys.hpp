// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

// Where SuperCollider's files are while the program runs: its UGen plugins, sclang and the class
// library sclang compiles. A program packaged with bundle.bb has them next to it; one run where
// it was built uses the build's.

#include <cstdlib>
#include <filesystem>
#include <string>
#include <system_error>
#include <vector>

#ifdef __APPLE__
#  include <mach-o/dyld.h>
#else
#  include <unistd.h>
#endif

namespace supercollider_sys
{
  /* The folder of the running program's executable (links followed), or empty. */
  inline std::filesystem::path executable_dir()
  {
    std::string path;
#ifdef __APPLE__
    uint32_t size{};
    _NSGetExecutablePath(nullptr, &size);
    std::vector<char> buffer(size + 1);
    if(_NSGetExecutablePath(buffer.data(), &size) == 0)
    {
      path = buffer.data();
    }
#else
    std::vector<char> buffer(4096);
    auto const n{ ::readlink("/proc/self/exe", buffer.data(), buffer.size() - 1) };
    if(n > 0)
    {
      path.assign(buffer.data(), static_cast<size_t>(n));
    }
#endif
    std::error_code e;
    auto const real{ std::filesystem::canonical(path, e) };
    return e ? std::filesystem::path{} : real.parent_path();
  }

  /* The folder with SuperCollider's files (plugins/, bin/sclang, share/SCClassLibrary), the first
   * of: $SUPERCOLLIDER_SYS_DIR; supercollider/ next to the executable; Resources/supercollider in
   * the macOS app the executable is in (Contents/MacOS/program); the folder it was built in. */
  inline std::filesystem::path const &dir()
  {
    static std::filesystem::path const found{ [] {
      auto const has_plugins{ [](std::filesystem::path const &d) {
        std::error_code e;
        return !d.empty() && std::filesystem::is_directory(d / "plugins", e);
      } };
      if(char const *const env{ std::getenv("SUPERCOLLIDER_SYS_DIR") }; env && *env)
      {
        return std::filesystem::path{ env };
      }
      auto const exe{ executable_dir() };
      for(auto const &d : { exe / "supercollider", exe.parent_path() / "Resources" / "supercollider" })
      {
        if(has_plugins(d))
        {
          return d;
        }
      }
      return std::filesystem::path{ SUPERCOLLIDER_SYS_BUILT_DIR };
    }() };
    return found;
  }

  /* For WorldOptions::mUGensPluginPath. */
  inline char const *plugin_dir()
  {
    static std::string const s{ (dir() / "plugins").string() };
    return s.c_str();
  }

  inline char const *sclang()
  {
    static std::string const s{ (dir() / "bin" / "sclang").string() };
    return s.c_str();
  }

  inline char const *class_library()
  {
    static std::string const s{ (dir() / "share" / "SCClassLibrary").string() };
    return s.c_str();
  }
}
