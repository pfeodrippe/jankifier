// Qwen3 model container ("QWEN3Q4\0"), 16 KiB-aligned mmap loader,
// and multi-threaded Hugging Face BF16 safetensors -> affine Q4 (group=64) converter.
#include "internal.hpp"
#include "json.hpp"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <fcntl.h>
#include <filesystem>
#include <fstream>
#include <stdexcept>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

namespace qwen3
{
  namespace
  {
    constexpr char const k_magic[8] = { 'Q', 'W', 'E', 'N', '3', 'Q', '4', '\0' };
    constexpr uint64_t k_align = 16384; // 16 KiB page alignment for Apple Silicon Metal zero-copy!

    uint64_t align_up(uint64_t v, uint64_t a) { return (v + a - 1) & ~(a - 1); }

    std::string read_file_str(std::filesystem::path const &p)
    {
      std::ifstream in(p, std::ios::binary);
      if(!in) throw std::runtime_error("qwen3: cannot open " + p.string());
      in.seekg(0, std::ios::end);
      size_t sz = static_cast<size_t>(in.tellg());
      in.seekg(0, std::ios::beg);
      std::string buf(sz, '\0');
      in.read(buf.data(), static_cast<std::streamsize>(sz));
      return buf;
    }

    struct sf_file
    {
      int fd{ -1 };
      void const *map{};
      size_t size{};
      size_t data_base{};
      json::value header;

      explicit sf_file(std::filesystem::path const &p)
      {
        fd = ::open(p.c_str(), O_RDONLY);
        if(fd < 0) throw std::runtime_error("qwen3: cannot open safetensors " + p.string());
        struct stat st{};
        if(fstat(fd, &st) != 0) { ::close(fd); throw std::runtime_error("qwen3: fstat failed"); }
        size = static_cast<size_t>(st.st_size);
        map = mmap(nullptr, size, PROT_READ, MAP_PRIVATE, fd, 0);
        if(map == MAP_FAILED) { ::close(fd); throw std::runtime_error("qwen3: mmap failed"); }
        uint64_t hlen = 0;
        std::memcpy(&hlen, map, 8);
        data_base = 8 + static_cast<size_t>(hlen);
        header = json::parse(std::string_view(static_cast<char const *>(map) + 8, static_cast<size_t>(hlen)));
      }
      ~sf_file()
      {
        if(map && map != MAP_FAILED) munmap(const_cast<void *>(map), size);
        if(fd >= 0) ::close(fd);
      }
      sf_file(sf_file const &) = delete;
      sf_file &operator=(sf_file const &) = delete;
    };

    // Quantize a single BF16 2D matrix [rows, cols] into affine Q4 (group_size=64):
    //   w_out: [rows, cols/2] u8  (low nibble = even col, high nibble = odd col)
    //   p_out: [rows, cols/64, 2] f16 (pairs of [scale, bias])
    void quantize_bf16_to_q4_64(uint16_t const *src, int64_t rows, int64_t cols,
                                std::vector<uint8_t> &w_out, std::vector<uint16_t> &p_out,
                                pool &workers)
    {
      if((cols % Q4_GROUP) != 0)
        throw std::runtime_error("qwen3: cols must be divisible by 64 for Q4 quantization");
      int64_t const groups = cols / Q4_GROUP;
      w_out.resize(static_cast<size_t>(rows * (cols / 2)));
      p_out.resize(static_cast<size_t>(rows * groups * 2));

      workers.run(static_cast<int32_t>(rows), [&](int32_t r0, int32_t r1) {
        for(int64_t r = r0; r < r1; ++r)
        {
          uint16_t const *sr = src + r * cols;
          uint8_t *wr = w_out.data() + r * (cols / 2);
          uint16_t *pr = p_out.data() + r * groups * 2;
          for(int64_t g = 0; g < groups; ++g)
          {
            uint16_t const *sg = sr + g * Q4_GROUP;
            float vals[Q4_GROUP];
            float mn = 1e30f, mx = -1e30f;
            for(int i = 0; i < Q4_GROUP; ++i)
            {
              float v = bf16_to_f32(sg[i]);
              vals[i] = v;
              if(v < mn) mn = v;
              if(v > mx) mx = v;
            }
            float scale = (mx - mn) / 15.0f;
            float inv_scale = (scale > 1e-12f) ? (1.0f / scale) : 0.0f;
            uint16_t h_scale = f32_to_f16(scale);
            uint16_t h_bias  = f32_to_f16(mn);
            // Quantize using the exact rounded f16 scale & bias for minimum reconstruction error
            float r_scale = f16_to_f32(h_scale);
            float r_bias  = f16_to_f32(h_bias);
            float r_inv   = (r_scale > 1e-12f) ? (1.0f / r_scale) : 0.0f;
            pr[2 * g]     = h_scale;
            pr[2 * g + 1] = h_bias;

            uint8_t *wg = wr + g * (Q4_GROUP / 2);
            for(int i = 0; i < Q4_GROUP; i += 2)
            {
              int q0 = static_cast<int>(std::lround((vals[i]     - r_bias) * r_inv));
              int q1 = static_cast<int>(std::lround((vals[i + 1] - r_bias) * r_inv));
              if(q0 < 0) q0 = 0; else if(q0 > 15) q0 = 15;
              if(q1 < 0) q1 = 0; else if(q1 > 15) q1 = 15;
              wg[i / 2] = static_cast<uint8_t>((q0 & 0xf) | ((q1 & 0xf) << 4));
            }
            (void)inv_scale;
          }
        }
      });
    }

    dtype parse_dtype_str(std::string_view s)
    {
      if(s == "f32")  return dtype::f32;
      if(s == "bf16") return dtype::bf16;
      if(s == "f16")  return dtype::f16;
      if(s == "u8")   return dtype::u8;
      if(s == "u32")  return dtype::u32;
      if(s == "i32")  return dtype::i32;
      if(s == "i64")  return dtype::i64;
      throw std::runtime_error("qwen3: unknown dtype " + std::string(s));
    }

    std::string escape_json_str(std::string_view s)
    {
      std::string out;
      out.reserve(s.size() + 8);
      for(char c : s)
      {
        if(c == '\\') out += "\\\\";
        else if(c == '"') out += "\\\"";
        else out.push_back(c);
      }
      return out;
    }
  }

  char const *dtype_name(dtype t)
  {
    switch(t)
    {
      case dtype::f32:  return "f32";
      case dtype::bf16: return "bf16";
      case dtype::f16:  return "f16";
      case dtype::u8:   return "u8";
      case dtype::u32:  return "u32";
      case dtype::i32:  return "i32";
      case dtype::i64:  return "i64";
    }
    return "unknown";
  }

  size_t dtype_size(dtype t)
  {
    switch(t)
    {
      case dtype::f32:  return 4;
      case dtype::bf16: return 2;
      case dtype::f16:  return 2;
      case dtype::u8:   return 1;
      case dtype::u32:  return 4;
      case dtype::i32:  return 4;
      case dtype::i64:  return 8;
    }
    return 0;
  }

  int64_t tensor::numel() const
  {
    int64_t n = 1;
    for(int64_t d : shape) n *= d;
    return n;
  }

  float tensor::get(int64_t i) const
  {
    switch(type)
    {
      case dtype::f32:  return static_cast<float const *>(data)[i];
      case dtype::bf16: return bf16_to_f32(static_cast<uint16_t const *>(data)[i]);
      case dtype::f16:  return f16_to_f32(static_cast<uint16_t const *>(data)[i]);
      case dtype::u8:   return static_cast<float>(static_cast<uint8_t const *>(data)[i]);
      case dtype::u32:  return static_cast<float>(static_cast<uint32_t const *>(data)[i]);
      case dtype::i32:  return static_cast<float>(static_cast<int32_t const *>(data)[i]);
      case dtype::i64:  return static_cast<float>(static_cast<int64_t const *>(data)[i]);
    }
    return 0.0f;
  }

  pool::pool(int32_t n)
  {
    int32_t count = std::max(1, n);
    workers.reserve(static_cast<size_t>(count));
    for(int32_t id = 0; id < count; ++id)
    {
      workers.emplace_back([this] {
        uint64_t my_gen = 0;
        while(true)
        {
          std::function<void(int32_t, int32_t)> fn;
          int32_t tot = 0;
          {
            std::unique_lock lk(mu);
            cv_work.wait(lk, [&] { return stop || gen != my_gen; });
            if(stop) return;
            my_gen = gen;
            fn = task;
            tot = total;
          }
          while(true)
          {
            int32_t a, b;
            {
              std::lock_guard lk(mu);
              if(next >= tot) break;
              int32_t rem = tot - next;
              int32_t chunk = std::max(1, rem / static_cast<int32_t>(workers.size() * 4));
              a = next;
              b = std::min(tot, a + chunk);
              next = b;
            }
            fn(a, b);
          }
          {
            std::lock_guard lk(mu);
            if(--active == 0) cv_done.notify_one();
          }
        }
      });
    }
  }

  pool::~pool()
  {
    {
      std::lock_guard lk(mu);
      stop = true;
    }
    cv_work.notify_all();
    for(auto &t : workers) t.join();
  }

  void pool::run(int32_t n, std::function<void(int32_t, int32_t)> fn)
  {
    if(n <= 0) return;
    if(workers.size() <= 1 || n < 4)
    {
      fn(0, n);
      return;
    }
    {
      std::lock_guard lk(mu);
      task = std::move(fn);
      total = n;
      next = 0;
      active = static_cast<int32_t>(workers.size());
      ++gen;
    }
    cv_work.notify_all();
    {
      std::unique_lock lk(mu);
      cv_done.wait(lk, [&] { return active == 0; });
    }
  }

  model::model() = default;

  model::~model()
  {
    free_gpu(*this);
    if(map && map != MAP_FAILED) munmap(const_cast<void *>(map), map_size);
  }

  bool model::ablated() const
  {
    for(uint8_t b : ablate) if(b != 0) return true;
    return false;
  }

  tensor const *model::find(std::string_view name) const
  {
    auto it = index.find(std::string(name));
    return it == index.end() ? nullptr : &tensors[it->second];
  }

  tensor const &model::at(std::string_view name) const
  {
    auto const *t = find(name);
    if(!t) throw std::runtime_error("qwen3: missing tensor " + std::string(name));
    return *t;
  }

  float const *model::f32(tensor const *t) const
  {
    if(!t) return nullptr;
    if(t->type == dtype::f32) return static_cast<float const *>(t->data);
    auto it = f32_copies.find(t);
    if(it != f32_copies.end()) return it->second.data();
    int64_t n = t->numel();
    std::vector<float> buf(static_cast<size_t>(n));
    for(int64_t i = 0; i < n; ++i) buf[static_cast<size_t>(i)] = t->get(i);
    auto [ins, _] = f32_copies.emplace(t, std::move(buf));
    return ins->second.data();
  }

  void set_threads(model &m, int32_t n)
  {
    int32_t clamped = std::max(1, n);
    if(m.threads == clamped && m.workers) return;
    m.threads = clamped;
    m.workers = std::make_unique<pool>(clamped);
  }

  void convert(std::string const &source, std::string const &out_path)
  {
    namespace fs = std::filesystem;
    fs::path src_dir(source);
    if(!fs::is_directory(src_dir))
      throw std::runtime_error("qwen3::convert: source is not a directory: " + source);

    std::string cfg_str = read_file_str(src_dir / "config.json");
    std::string tok_str = read_file_str(src_dir / "tokenizer.json");
    std::string tok_cfg_str = fs::exists(src_dir / "tokenizer_config.json")
                              ? read_file_str(src_dir / "tokenizer_config.json") : "{}";

    auto cfg_json = json::parse(cfg_str);
    bool tie_embed = cfg_json.get("tie_word_embeddings") && cfg_json.at("tie_word_embeddings").boolean_or(false);

    // Collect safetensors shards
    std::vector<fs::path> shard_paths;
    for(auto const &ent : fs::directory_iterator(src_dir))
    {
      if(ent.is_regular_file() && ent.path().extension() == ".safetensors")
        shard_paths.push_back(ent.path());
    }
    std::sort(shard_paths.begin(), shard_paths.end());
    if(shard_paths.empty())
      throw std::runtime_error("qwen3::convert: no .safetensors files found in " + source);

    std::vector<std::unique_ptr<sf_file>> shards;
    struct src_tensor
    {
      sf_file const *file;
      std::string dtype_str;
      std::vector<int64_t> shape;
      size_t begin;
      size_t end;
    };
    std::map<std::string, src_tensor> src_map;
    for(auto const &sp : shard_paths)
    {
      shards.push_back(std::make_unique<sf_file>(sp));
      auto const *sf = shards.back().get();
      for(auto const &[name, val] : sf->header.fields())
      {
        if(name == "__metadata__") continue;
        src_tensor st{};
        st.file = sf;
        st.dtype_str = val.at("dtype").str();
        for(auto const &d : val.at("shape").items()) st.shape.push_back(d.integer());
        st.begin = static_cast<size_t>(val.at("data_offsets").items()[0].integer());
        st.end   = static_cast<size_t>(val.at("data_offsets").items()[1].integer());
        src_map.emplace(name, std::move(st));
      }
    }

    int32_t hw = std::max(1, static_cast<int32_t>(std::thread::hardware_concurrency()));
    pool workers(hw);

    // Prepare output records (quantize 2D BF16 projections -> Q4 group-64; keep 1D norms in BF16)
    struct out_entry
    {
      std::string name;
      std::string dtype_str;
      std::vector<int64_t> shape;
      uint64_t offset{};
      uint64_t nbytes{};
      std::vector<uint8_t> owned_bytes; // for quantized tensors
      void const *raw_ptr{};            // for direct copy (norms)
    };
    std::vector<out_entry> entries;

    struct out_file
    {
      std::string name;
      std::string content;
      uint64_t offset{};
    };
    std::vector<out_file> files;
    files.push_back({ "config.json", cfg_str, 0 });
    files.push_back({ "tokenizer.json", tok_str, 0 });
    files.push_back({ "tokenizer_config.json", tok_cfg_str, 0 });

    std::fprintf(stderr, "qwen3::convert: reading %zu tensors from %zu shards (%d threads)...\n",
                 src_map.size(), shards.size(), hw);

    for(auto const &[name, st] : src_map)
    {
      if(tie_embed && name == "lm_head.weight") continue; // share embed_tokens
      bool is_2d_weight = (st.shape.size() == 2 && st.dtype_str == "BF16" && (st.shape[1] % Q4_GROUP) == 0);
      void const *src_ptr = static_cast<uint8_t const *>(st.file->map) + st.file->data_base + st.begin;

      if(is_2d_weight)
      {
        int64_t rows = st.shape[0];
        int64_t cols = st.shape[1];
        std::vector<uint8_t> qw;
        std::vector<uint16_t> qp;
        quantize_bf16_to_q4_64(static_cast<uint16_t const *>(src_ptr), rows, cols, qw, qp, workers);

        out_entry ew;
        ew.name = name + ".q4";
        ew.dtype_str = "u8";
        ew.shape = { rows, cols / 2 };
        ew.nbytes = qw.size();
        ew.owned_bytes = std::move(qw);
        entries.push_back(std::move(ew));

        out_entry ep;
        ep.name = name + ".q4_params";
        ep.dtype_str = "f16";
        ep.shape = { rows, cols / Q4_GROUP, 2 };
        ep.nbytes = qp.size() * sizeof(uint16_t);
        ep.owned_bytes.resize(ep.nbytes);
        std::memcpy(ep.owned_bytes.data(), qp.data(), ep.nbytes);
        entries.push_back(std::move(ep));
      }
      else if(st.dtype_str == "BF16")
      {
        out_entry e;
        e.name = name;
        e.dtype_str = "bf16";
        e.shape = st.shape;
        e.nbytes = st.end - st.begin;
        e.raw_ptr = src_ptr;
        entries.push_back(std::move(e));
      }
      else if(st.dtype_str == "F32")
      {
        out_entry e;
        e.name = name;
        e.dtype_str = "f32";
        e.shape = st.shape;
        e.nbytes = st.end - st.begin;
        e.raw_ptr = src_ptr;
        entries.push_back(std::move(e));
      }
      else
      {
        throw std::runtime_error("qwen3::convert: unsupported tensor dtype " + st.dtype_str + " for " + name);
      }
    }

    // Build header JSON twice (first pass to compute exact header size, second pass with exact offsets)
    auto build_header = [&](uint64_t data_start) -> std::string {
      uint64_t cur = data_start;
      for(auto &f : files)
      {
        cur = align_up(cur, 64);
        f.offset = cur;
        cur += f.content.size();
      }
      for(auto &e : entries)
      {
        cur = align_up(cur, k_align);
        e.offset = cur;
        cur += e.nbytes;
      }

      std::string h = "{\"format\":\"QWEN3Q4\",\"group_size\":64,\"files\":{";
      for(size_t i = 0; i < files.size(); ++i)
      {
        if(i) h += ",";
        h += "\"" + escape_json_str(files[i].name) + "\":[" + std::to_string(files[i].offset)
           + "," + std::to_string(files[i].content.size()) + "]";
      }
      h += "},\"tensors\":[";
      for(size_t i = 0; i < entries.size(); ++i)
      {
        if(i) h += ",";
        auto const &e = entries[i];
        h += "{\"name\":\"" + escape_json_str(e.name) + "\",\"dtype\":\"" + e.dtype_str + "\",\"shape\":[";
        for(size_t j = 0; j < e.shape.size(); ++j)
        {
          if(j) h += ",";
          h += std::to_string(e.shape[j]);
        }
        h += "],\"offset\":" + std::to_string(e.offset) + ",\"nbytes\":" + std::to_string(e.nbytes) + "}";
      }
      h += "]}";
      return h;
    };

    std::string h_probe = build_header(1ULL << 20);
    uint64_t data_start = align_up(16 + h_probe.size() + 4096, k_align);
    std::string header = build_header(data_start);
    if(16 + header.size() > data_start)
    {
      data_start = align_up(16 + header.size() + 4096, k_align);
      header = build_header(data_start);
    }

    // Write output file
    std::string tmp_path = out_path + ".tmp";
    std::ofstream out(tmp_path, std::ios::binary | std::ios::trunc);
    if(!out) throw std::runtime_error("qwen3::convert: cannot create " + tmp_path);

    out.write(k_magic, 8);
    uint64_t hlen = header.size();
    out.write(reinterpret_cast<char const *>(&hlen), 8);
    out.write(header.data(), static_cast<std::streamsize>(header.size()));

    auto pad_to = [&](uint64_t target) {
      uint64_t cur = static_cast<uint64_t>(out.tellp());
      if(target > cur)
      {
        static char const zeros[16384]{};
        uint64_t rem = target - cur;
        while(rem > 0)
        {
          size_t chunk = static_cast<size_t>(std::min<uint64_t>(rem, sizeof(zeros)));
          out.write(zeros, static_cast<std::streamsize>(chunk));
          rem -= chunk;
        }
      }
    };

    for(auto const &f : files)
    {
      pad_to(f.offset);
      out.write(f.content.data(), static_cast<std::streamsize>(f.content.size()));
    }
    for(auto const &e : entries)
    {
      pad_to(e.offset);
      void const *ptr = e.owned_bytes.empty() ? e.raw_ptr : e.owned_bytes.data();
      out.write(static_cast<char const *>(ptr), static_cast<std::streamsize>(e.nbytes));
    }
    // Pad tail to 16 KiB boundary so Metal newBufferWithBytesNoCopy covers the last tensor cleanly
    uint64_t final_end = align_up(static_cast<uint64_t>(out.tellp()), k_align);
    pad_to(final_end);
    out.flush();
    if(!out) throw std::runtime_error("qwen3::convert: write failed");
    out.close();

    fs::rename(tmp_path, out_path);
    std::fprintf(stderr, "qwen3::convert: wrote %s (%.2f GiB, %zu tensors)\n",
                 out_path.c_str(), static_cast<double>(final_end) / (1024.0 * 1024.0 * 1024.0), entries.size());
  }

  model *open(std::string const &path)
  {
    int fd = ::open(path.c_str(), O_RDONLY);
    if(fd < 0) throw std::runtime_error("qwen3::open: cannot open " + path);
    struct stat st{};
    if(fstat(fd, &st) != 0) { ::close(fd); throw std::runtime_error("qwen3::open: fstat failed"); }
    size_t sz = static_cast<size_t>(st.st_size);
    if(sz < 16) { ::close(fd); throw std::runtime_error("qwen3::open: truncated file"); }
    void *mapped = mmap(nullptr, sz, PROT_READ, MAP_PRIVATE, fd, 0);
    ::close(fd);
    if(mapped == MAP_FAILED) throw std::runtime_error("qwen3::open: mmap failed");

    if(std::memcmp(mapped, k_magic, 8) != 0)
    {
      munmap(mapped, sz);
      throw std::runtime_error("qwen3::open: invalid magic (expected QWEN3Q4): " + path);
    }

    auto m = std::make_unique<model>();
    m->path = path;
    m->map = mapped;
    m->map_size = sz;

    uint64_t hlen = 0;
    std::memcpy(&hlen, static_cast<uint8_t const *>(mapped) + 8, 8);
    if(16 + hlen > sz) throw std::runtime_error("qwen3::open: corrupt header length");

    auto doc = json::parse(std::string_view(static_cast<char const *>(mapped) + 16, static_cast<size_t>(hlen)));

    for(auto const &[fname, arr] : doc.at("files").fields())
    {
      uint64_t off = static_cast<uint64_t>(arr.items()[0].integer());
      uint64_t len = static_cast<uint64_t>(arr.items()[1].integer());
      m->files[fname] = std::string_view(static_cast<char const *>(mapped) + off, static_cast<size_t>(len));
    }

    auto cfg_doc = json::parse(m->files.at("config.json"));
    auto &c = m->cfg;
    c.layers       = static_cast<int32_t>(cfg_doc.at("num_hidden_layers").integer());
    c.hidden       = static_cast<int32_t>(cfg_doc.at("hidden_size").integer());
    c.intermediate = static_cast<int32_t>(cfg_doc.at("intermediate_size").integer());
    c.vocab        = static_cast<int32_t>(cfg_doc.at("vocab_size").integer());
    c.heads        = static_cast<int32_t>(cfg_doc.at("num_attention_heads").integer());
    c.kv_heads     = static_cast<int32_t>(cfg_doc.at("num_key_value_heads").integer());
    c.head_dim     = cfg_doc.get("head_dim") ? static_cast<int32_t>(cfg_doc.at("head_dim").integer()) : (c.hidden / c.heads);
    c.context      = cfg_doc.get("max_position_embeddings") ? static_cast<int32_t>(cfg_doc.at("max_position_embeddings").integer()) : 40960;
    c.rms_norm_eps = static_cast<float>(cfg_doc.at("rms_norm_eps").num());
    c.rope_theta   = static_cast<float>(cfg_doc.at("rope_theta").num());
    c.tie_word_embeddings = cfg_doc.get("tie_word_embeddings") && cfg_doc.at("tie_word_embeddings").boolean_or(false);
    if(cfg_doc.get("bos_token_id")) c.bos_token = static_cast<int32_t>(cfg_doc.at("bos_token_id").integer());
    if(cfg_doc.get("eos_token_id"))
    {
      auto const &ev = cfg_doc.at("eos_token_id");
      if(ev.is_array() && !ev.items().empty()) c.eos_token = static_cast<int32_t>(ev.items()[0].integer());
      else c.eos_token = static_cast<int32_t>(ev.integer());
    }

    auto const &tarr = doc.at("tensors").items();
    m->tensors.reserve(tarr.size());
    for(auto const &tv : tarr)
    {
      tensor t;
      t.name = tv.at("name").str();
      t.type = parse_dtype_str(tv.at("dtype").str());
      for(auto const &d : tv.at("shape").items()) t.shape.push_back(d.integer());
      uint64_t off = static_cast<uint64_t>(tv.at("offset").integer());
      t.nbytes = static_cast<uint64_t>(tv.at("nbytes").integer());
      t.data = static_cast<uint8_t const *>(mapped) + off;
      m->index[t.name] = m->tensors.size();
      m->tensors.push_back(std::move(t));
    }

    auto load_q4 = [&](std::string const &base) -> q4_linear {
      q4_linear q;
      q.weight = &m->at(base + ".q4");
      q.params = &m->at(base + ".q4_params");
      q.out_features = static_cast<int32_t>(q.weight->dim(0));
      q.in_features  = static_cast<int32_t>(q.weight->dim(1) * 2);
      return q;
    };

    m->embed    = load_q4("model.embed_tokens.weight");
    m->out_norm = &m->at("model.norm.weight");
    m->lm_head  = c.tie_word_embeddings ? m->embed : load_q4("lm_head.weight");

    m->layers.resize(static_cast<size_t>(c.layers));
    m->ablate.assign(static_cast<size_t>(c.layers), 0);
    for(int32_t i = 0; i < c.layers; ++i)
    {
      std::string p = "model.layers." + std::to_string(i) + ".";
      auto &lw = m->layers[static_cast<size_t>(i)];
      lw.index = i;
      lw.input_layernorm          = &m->at(p + "input_layernorm.weight");
      lw.post_attention_layernorm = &m->at(p + "post_attention_layernorm.weight");
      lw.q_norm                   = &m->at(p + "self_attn.q_norm.weight");
      lw.k_norm                   = &m->at(p + "self_attn.k_norm.weight");
      lw.q_proj   = load_q4(p + "self_attn.q_proj.weight");
      lw.k_proj   = load_q4(p + "self_attn.k_proj.weight");
      lw.v_proj   = load_q4(p + "self_attn.v_proj.weight");
      lw.o_proj   = load_q4(p + "self_attn.o_proj.weight");
      lw.mlp_gate = load_q4(p + "mlp.gate_proj.weight");
      lw.mlp_up   = load_q4(p + "mlp.up_proj.weight");
      lw.mlp_down = load_q4(p + "mlp.down_proj.weight");
    }

    int32_t hw = std::max(1, static_cast<int32_t>(std::thread::hardware_concurrency()));
    set_threads(*m, hw);
    load_tokenizer(*m);
    init_gpu(*m);
    return m.release();
  }

  void close(model *m)
  {
    delete m;
  }
}
