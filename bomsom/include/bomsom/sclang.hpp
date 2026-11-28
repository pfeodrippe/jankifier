#pragma once

// sclang, SuperCollider's language, as a process of bomsom's: started with pipes for its input
// and output, the output kept as it comes by a thread of its own (plain C++, no jank objects, so
// jank's collector needn't know it). bomsom.sclang writes code to its input and waits for what
// it posts.

#include <bomsom/server.hpp>

#include <chrono>
#include <condition_variable>
#include <csignal>
#include <cstring>
#include <filesystem>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include <fcntl.h>
#include <spawn.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

namespace bomsom::sclang
{
  /* supercollider-sys's sclang and class library: next to a packaged program, else where they
   * were built. */
  inline char const *executable() { return supercollider_sys::sclang(); }

  inline jank::runtime::object_ref class_library_path() { return to_jank(supercollider_sys::class_library()); }

  inline void ensure_dir(jank::runtime::object_ref const path)
  {
    std::error_code e;
    std::filesystem::create_directories(to_std(path), e);
  }

  inline bool exists(jank::runtime::object_ref const path) { return std::filesystem::exists(to_std(path)); }

  inline void remove_file(jank::runtime::object_ref const path)
  {
    std::error_code e;
    std::filesystem::remove(to_std(path), e);
  }

  inline jank::runtime::object_ref temp_dir() { return to_jank(std::filesystem::temp_directory_path().string()); }

  struct process
  {
    pid_t pid{ -1 };
    int in{ -1 };
    int out{ -1 };
    std::mutex lock;
    std::condition_variable changed;
    std::string text;
    bool ended{};
    int status{};
  };

  inline std::shared_ptr<process> &current()
  {
    static std::shared_ptr<process> p;
    return p;
  }

  inline bool running()
  {
    auto const p{ current() };
    if(!p)
    {
      return false;
    }
    std::lock_guard<std::mutex> const l{ p->lock };
    return !p->ended;
  }

  /* What it writes, kept until it closes its output (it ended), then its exit status. */
  inline void read_output(std::shared_ptr<process> const p)
  {
    std::vector<char> buffer(65536);
    while(true)
    {
      auto const got{ ::read(p->out, buffer.data(), buffer.size()) };
      if(got < 0 && errno == EINTR)
      {
        continue;
      }
      if(got <= 0)
      {
        break;
      }
      std::lock_guard<std::mutex> const l{ p->lock };
      p->text.append(buffer.data(), static_cast<size_t>(got));
      p->changed.notify_all();
    }
    int status{};
    ::waitpid(p->pid, &status, 0);
    ::close(p->out);
    std::lock_guard<std::mutex> const l{ p->lock };
    p->ended = true;
    p->status = status;
    p->changed.notify_all();
  }

  /* Starts sclang on the class library and the config file `config` (-a -l), with its own UDP
   * port (-u 0, the system's choice), XDG_DATA_HOME and XDG_CONFIG_HOME set to `home` (where
   * it looks for a person's startup file, extensions and quarks), stdin a pipe from here and
   * stdout and stderr one to here. An empty string when it started, else why not. */
  inline jank::runtime::object_ref start(jank::runtime::object_ref const home_o, jank::runtime::object_ref const config_o)
  {
    if(running())
    {
      return to_jank("sclang is running already");
    }
    auto const home{ to_std(home_o) };
    auto const config{ to_std(config_o) };
    int in[2], out[2];
    if(::pipe(in) != 0)
    {
      return to_jank(std::string{ "no pipe: " } + std::strerror(errno));
    }
    if(::pipe(out) != 0)
    {
      ::close(in[0]);
      ::close(in[1]);
      return to_jank(std::string{ "no pipe: " } + std::strerror(errno));
    }
    /* Ours: not given to sclang (nor to anything else started later). */
    fcntl(in[1], F_SETFD, FD_CLOEXEC);
    fcntl(out[0], F_SETFD, FD_CLOEXEC);
#ifdef F_SETNOSIGPIPE
    /* Writing after it ended fails (EPIPE) instead of ending this process with SIGPIPE. */
    fcntl(in[1], F_SETNOSIGPIPE, 1);
#endif

    posix_spawn_file_actions_t files;
    posix_spawn_file_actions_init(&files);
    posix_spawn_file_actions_adddup2(&files, in[0], 0);
    posix_spawn_file_actions_adddup2(&files, out[1], 1);
    posix_spawn_file_actions_adddup2(&files, out[1], 2);
    posix_spawn_file_actions_addclose(&files, in[0]);
    posix_spawn_file_actions_addclose(&files, out[1]);
    /* Its own process group (a Ctrl-C in the terminal is the program's), the signals' default
     * actions and none blocked, whatever this process has. */
    posix_spawnattr_t attributes;
    posix_spawnattr_init(&attributes);
    sigset_t none, all;
    sigemptyset(&none);
    sigfillset(&all);
    posix_spawnattr_setsigmask(&attributes, &none);
    posix_spawnattr_setsigdefault(&attributes, &all);
    posix_spawnattr_setpgroup(&attributes, 0);
    posix_spawnattr_setflags(&attributes, POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETPGROUP);

    std::vector<std::string> args{ executable(), "-a", "-l", config, "-u", "0" };
    std::vector<char *> argv;
    for(auto &a : args)
    {
      argv.push_back(a.data());
    }
    argv.push_back(nullptr);
    std::vector<std::string> env{ "XDG_DATA_HOME=" + home, "XDG_CONFIG_HOME=" + home };
    for(char **e{ environ }; *e; ++e)
    {
      if(std::strncmp(*e, "XDG_DATA_HOME=", 14) != 0 && std::strncmp(*e, "XDG_CONFIG_HOME=", 16) != 0)
      {
        env.emplace_back(*e);
      }
    }
    std::vector<char *> envp;
    for(auto &e : env)
    {
      envp.push_back(e.data());
    }
    envp.push_back(nullptr);

    auto const p{ std::make_shared<process>() };
    int const spawned{ posix_spawn(&p->pid, executable(), &files, &attributes, argv.data(), envp.data()) };
    posix_spawn_file_actions_destroy(&files);
    posix_spawnattr_destroy(&attributes);
    ::close(in[0]);
    ::close(out[1]);
    if(spawned != 0)
    {
      ::close(in[1]);
      ::close(out[0]);
      return to_jank(std::string{ "sclang didn't start: " } + std::strerror(spawned));
    }
    p->in = in[1];
    p->out = out[0];
    current() = p;
    std::thread{ read_output, p }.detach();
    return to_jank("");
  }

  /* `code` written to its input; false when it isn't running. */
  inline bool write(jank::runtime::object_ref const code_o)
  {
    auto const p{ current() };
    if(!p || !running())
    {
      return false;
    }
    auto const code{ to_std(code_o) };
#ifndef F_SETNOSIGPIPE
    /* (Linux: SIGPIPE held back on this thread while writing, and taken if it came.) */
    sigset_t pipe_signal, before;
    sigemptyset(&pipe_signal);
    sigaddset(&pipe_signal, SIGPIPE);
    pthread_sigmask(SIG_BLOCK, &pipe_signal, &before);
#endif
    size_t done{};
    bool ok{ true };
    while(done < code.size())
    {
      auto const n{ ::write(p->in, code.data() + done, code.size() - done) };
      if(n < 0 && errno == EINTR)
      {
        continue;
      }
      if(n <= 0)
      {
        ok = false;
        break;
      }
      done += static_cast<size_t>(n);
    }
#ifndef F_SETNOSIGPIPE
    if(!ok)
    {
      timespec const now{};
      sigtimedwait(&pipe_signal, nullptr, &now);
    }
    pthread_sigmask(SIG_SETMASK, &before, nullptr);
#endif
    return ok;
  }

  /* How many bytes it has written so far. */
  inline int64_t size()
  {
    auto const p{ current() };
    if(!p)
    {
      return 0;
    }
    std::lock_guard<std::mutex> const l{ p->lock };
    return static_cast<int64_t>(p->text.size());
  }

  /* Where `marker` is in what it wrote, from `from` on, waited for up to `ms`: -1 when it
   * didn't come in time, -2 when sclang ended without it. */
  inline int64_t wait_for(jank::runtime::object_ref const marker_o, int64_t const from, int64_t const ms)
  {
    auto const p{ current() };
    if(!p)
    {
      return -2;
    }
    auto const marker{ to_std(marker_o) };
    std::unique_lock<std::mutex> l{ p->lock };
    size_t at{ std::string::npos };
    bool const came{ p->changed.wait_for(l, std::chrono::milliseconds{ ms }, [&] {
      at = p->text.find(marker, static_cast<size_t>(from));
      return at != std::string::npos || p->ended;
    }) };
    if(at != std::string::npos)
    {
      return static_cast<int64_t>(at);
    }
    return came ? -2 : -1;
  }

  /* What it wrote from `from` to `to` (-1: to the end). */
  inline jank::runtime::object_ref text(int64_t const from, int64_t const to)
  {
    auto const p{ current() };
    if(!p)
    {
      return to_jank("");
    }
    std::lock_guard<std::mutex> const l{ p->lock };
    auto const end{ to < 0 ? p->text.size() : std::min(static_cast<size_t>(to), p->text.size()) };
    auto const start{ std::min(static_cast<size_t>(from), end) };
    return to_jank(p->text.substr(start, end - start));
  }

  /* Its input closed and `ms` waited for it to end, then SIGTERM, then SIGKILL. True when it
   * ended. */
  inline bool stop(int64_t const ms)
  {
    auto const p{ current() };
    if(!p)
    {
      return true;
    }
    if(p->in != -1)
    {
      ::close(p->in);
      p->in = -1;
    }
    for(int const signal : { 0, SIGTERM, SIGKILL })
    {
      if(signal)
      {
        ::kill(p->pid, signal);
      }
      std::unique_lock<std::mutex> l{ p->lock };
      if(p->changed.wait_for(l, std::chrono::milliseconds{ ms }, [&] { return p->ended; }))
      {
        return true;
      }
    }
    return false;
  }

  /* A file's bytes (a SynthDef sclang wrote) into `out`; false when it can't be read. */
  inline bool file_bytes(jank::runtime::object_ref const path_o, std::vector<char> &out)
  {
    std::FILE *const f{ std::fopen(to_std(path_o).c_str(), "rb") };
    if(!f)
    {
      return false;
    }
    int c;
    while((c = std::fgetc(f)) != EOF)
    {
      out.push_back(static_cast<char>(c));
    }
    std::fclose(f);
    return true;
  }
}
