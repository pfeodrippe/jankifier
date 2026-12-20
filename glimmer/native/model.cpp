// Glimmer model file: conversion from Hugging Face safetensors (text-only NVFP4
// ~16.2 GB), zero-copy mmap loading, configuration parsing, per-layer weight
// binding, and FP4 E2M1 / FP8 E4M3FN exact lookup tables.
//
// Model file layout: "GLIMMER1", a u64 header length, a JSON header, then the
// data from the next multiple of 16 KiB. Tensors are 16 KiB-aligned.
#include "internal.hpp"
#include "json.hpp"

#include <algorithm>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <thread>

#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

namespace fs = std::filesystem;

namespace glimmer
{
  // Exact FP4 E2M1 table (bits: s e1 e0 m0; bias=1):
  //   0..7:  0.0, 0.5, 1.0, 1.5, 2.0, 3.0, 4.0, 6.0
  //   8..15: -0.0, -0.5, -1.0, -1.5, -2.0, -3.0, -4.0, -6.0
  float const fp4_e2m1_lut[16] = {
    0.0f,  0.5f,  1.0f,  1.5f,  2.0f,  3.0f,  4.0f,  6.0f,
    -0.0f, -0.5f, -1.0f, -1.5f, -2.0f, -3.0f, -4.0f, -6.0f
  };

  static constexpr std::array<float, 256> make_fp8_e4m3_lut()
  {
    std::array<float, 256> t{};
    for(int i = 0; i < 256; ++i)
    {
      int const sign = (i >> 7) & 1;
      int const exp = (i >> 3) & 0xF;
      int const mant = i & 0x7;
      float val = 0.0f;
      if(exp == 15 && mant == 7)
      {
        val = 0.0f; // NaN in E4M3FN -> 0 safely for lookup
      }
      else if(exp == 0)
      {
        // Subnormal: mant * 2^-9
        val = static_cast<float>(mant) * (1.0f / 512.0f);
      }
      else
      {
        // Normal: (1 + mant/8) * 2^(exp - 7)
        float const m = 1.0f + static_cast<float>(mant) * 0.125f;
        int const e = exp - 7;
        float scale = 1.0f;
        if(e > 0)
        {
          for(int k = 0; k < e; ++k) scale *= 2.0f;
        }
        else if(e < 0)
        {
          for(int k = 0; k < -e; ++k) scale *= 0.5f;
        }
        val = m * scale;
      }
      t[static_cast<size_t>(i)] = sign ? -val : val;
    }
    return t;
  }

  static constexpr auto fp8_table_storage = make_fp8_e4m3_lut();
  float const fp8_e4m3_lut[256] = {
    fp8_table_storage[0],   fp8_table_storage[1],   fp8_table_storage[2],   fp8_table_storage[3],
    fp8_table_storage[4],   fp8_table_storage[5],   fp8_table_storage[6],   fp8_table_storage[7],
    fp8_table_storage[8],   fp8_table_storage[9],   fp8_table_storage[10],  fp8_table_storage[11],
    fp8_table_storage[12],  fp8_table_storage[13],  fp8_table_storage[14],  fp8_table_storage[15],
    fp8_table_storage[16],  fp8_table_storage[17],  fp8_table_storage[18],  fp8_table_storage[19],
    fp8_table_storage[20],  fp8_table_storage[21],  fp8_table_storage[22],  fp8_table_storage[23],
    fp8_table_storage[24],  fp8_table_storage[25],  fp8_table_storage[26],  fp8_table_storage[27],
    fp8_table_storage[28],  fp8_table_storage[29],  fp8_table_storage[30],  fp8_table_storage[31],
    fp8_table_storage[32],  fp8_table_storage[33],  fp8_table_storage[34],  fp8_table_storage[35],
    fp8_table_storage[36],  fp8_table_storage[37],  fp8_table_storage[38],  fp8_table_storage[39],
    fp8_table_storage[40],  fp8_table_storage[41],  fp8_table_storage[42],  fp8_table_storage[43],
    fp8_table_storage[44],  fp8_table_storage[45],  fp8_table_storage[46],  fp8_table_storage[47],
    fp8_table_storage[48],  fp8_table_storage[49],  fp8_table_storage[50],  fp8_table_storage[51],
    fp8_table_storage[52],  fp8_table_storage[53],  fp8_table_storage[54],  fp8_table_storage[55],
    fp8_table_storage[56],  fp8_table_storage[57],  fp8_table_storage[58],  fp8_table_storage[59],
    fp8_table_storage[60],  fp8_table_storage[61],  fp8_table_storage[62],  fp8_table_storage[63],
    fp8_table_storage[64],  fp8_table_storage[65],  fp8_table_storage[66],  fp8_table_storage[67],
    fp8_table_storage[68],  fp8_table_storage[69],  fp8_table_storage[70],  fp8_table_storage[71],
    fp8_table_storage[72],  fp8_table_storage[73],  fp8_table_storage[74],  fp8_table_storage[75],
    fp8_table_storage[76],  fp8_table_storage[77],  fp8_table_storage[78],  fp8_table_storage[79],
    fp8_table_storage[80],  fp8_table_storage[81],  fp8_table_storage[82],  fp8_table_storage[83],
    fp8_table_storage[84],  fp8_table_storage[85],  fp8_table_storage[86],  fp8_table_storage[87],
    fp8_table_storage[88],  fp8_table_storage[89],  fp8_table_storage[90],  fp8_table_storage[91],
    fp8_table_storage[92],  fp8_table_storage[93],  fp8_table_storage[94],  fp8_table_storage[95],
    fp8_table_storage[96],  fp8_table_storage[97],  fp8_table_storage[98],  fp8_table_storage[99],
    fp8_table_storage[100], fp8_table_storage[101], fp8_table_storage[102], fp8_table_storage[103],
    fp8_table_storage[104], fp8_table_storage[105], fp8_table_storage[106], fp8_table_storage[107],
    fp8_table_storage[108], fp8_table_storage[109], fp8_table_storage[110], fp8_table_storage[111],
    fp8_table_storage[112], fp8_table_storage[113], fp8_table_storage[114], fp8_table_storage[115],
    fp8_table_storage[116], fp8_table_storage[117], fp8_table_storage[118], fp8_table_storage[119],
    fp8_table_storage[120], fp8_table_storage[121], fp8_table_storage[122], fp8_table_storage[123],
    fp8_table_storage[124], fp8_table_storage[125], fp8_table_storage[126], fp8_table_storage[127],
    fp8_table_storage[128], fp8_table_storage[129], fp8_table_storage[130], fp8_table_storage[131],
    fp8_table_storage[132], fp8_table_storage[133], fp8_table_storage[134], fp8_table_storage[135],
    fp8_table_storage[136], fp8_table_storage[137], fp8_table_storage[138], fp8_table_storage[139],
    fp8_table_storage[140], fp8_table_storage[141], fp8_table_storage[142], fp8_table_storage[143],
    fp8_table_storage[144], fp8_table_storage[145], fp8_table_storage[146], fp8_table_storage[147],
    fp8_table_storage[148], fp8_table_storage[149], fp8_table_storage[150], fp8_table_storage[151],
    fp8_table_storage[152], fp8_table_storage[153], fp8_table_storage[154], fp8_table_storage[155],
    fp8_table_storage[156], fp8_table_storage[157], fp8_table_storage[158], fp8_table_storage[159],
    fp8_table_storage[160], fp8_table_storage[161], fp8_table_storage[162], fp8_table_storage[163],
    fp8_table_storage[164], fp8_table_storage[165], fp8_table_storage[166], fp8_table_storage[167],
    fp8_table_storage[168], fp8_table_storage[169], fp8_table_storage[170], fp8_table_storage[171],
    fp8_table_storage[172], fp8_table_storage[173], fp8_table_storage[174], fp8_table_storage[175],
    fp8_table_storage[176], fp8_table_storage[177], fp8_table_storage[178], fp8_table_storage[179],
    fp8_table_storage[180], fp8_table_storage[181], fp8_table_storage[182], fp8_table_storage[183],
    fp8_table_storage[184], fp8_table_storage[185], fp8_table_storage[186], fp8_table_storage[187],
    fp8_table_storage[188], fp8_table_storage[189], fp8_table_storage[190], fp8_table_storage[191],
    fp8_table_storage[192], fp8_table_storage[193], fp8_table_storage[194], fp8_table_storage[195],
    fp8_table_storage[196], fp8_table_storage[197], fp8_table_storage[198], fp8_table_storage[199],
    fp8_table_storage[200], fp8_table_storage[201], fp8_table_storage[202], fp8_table_storage[203],
    fp8_table_storage[204], fp8_table_storage[205], fp8_table_storage[206], fp8_table_storage[207],
    fp8_table_storage[208], fp8_table_storage[209], fp8_table_storage[210], fp8_table_storage[211],
    fp8_table_storage[212], fp8_table_storage[213], fp8_table_storage[214], fp8_table_storage[215],
    fp8_table_storage[216], fp8_table_storage[217], fp8_table_storage[218], fp8_table_storage[219],
    fp8_table_storage[220], fp8_table_storage[221], fp8_table_storage[222], fp8_table_storage[223],
    fp8_table_storage[224], fp8_table_storage[225], fp8_table_storage[226], fp8_table_storage[227],
    fp8_table_storage[228], fp8_table_storage[229], fp8_table_storage[230], fp8_table_storage[231],
    fp8_table_storage[232], fp8_table_storage[233], fp8_table_storage[234], fp8_table_storage[235],
    fp8_table_storage[236], fp8_table_storage[237], fp8_table_storage[238], fp8_table_storage[239],
    fp8_table_storage[240], fp8_table_storage[241], fp8_table_storage[242], fp8_table_storage[243],
    fp8_table_storage[244], fp8_table_storage[245], fp8_table_storage[246], fp8_table_storage[247],
    fp8_table_storage[248], fp8_table_storage[249], fp8_table_storage[250], fp8_table_storage[251],
    fp8_table_storage[252], fp8_table_storage[253], fp8_table_storage[254], fp8_table_storage[255]
  };

  namespace
  {
    constexpr char magic[8]{ 'G', 'L', 'I', 'M', 'M', 'E', 'R', '1' };
    constexpr uint64_t alignment{ 16384 };

    uint64_t align_up(uint64_t const x)
    {
      return (x + alignment - 1) / alignment * alignment;
    }

    dtype parse_dtype(std::string const &s)
    {
      if(s == "F32") return dtype::f32;
      if(s == "BF16") return dtype::bf16;
      if(s == "F16") return dtype::f16;
      if(s == "F8_E4M3") return dtype::f8_e4m3;
      if(s == "U8") return dtype::u8;
      if(s == "U32") return dtype::u32;
      if(s == "I32") return dtype::i32;
      if(s == "I64") return dtype::i64;
      fail("unsupported dtype " + s);
    }

    bool keep_text_tensor(std::string const &name)
    {
      return name.rfind("model.language_model.", 0) == 0 || name.rfind("lm_head.", 0) == 0;
    }

    std::string read_file_bytes(fs::path const &p)
    {
      std::ifstream in{ p, std::ios::binary };
      if(!in) fail("can't read " + p.string());
      return { std::istreambuf_iterator<char>{ in }, std::istreambuf_iterator<char>{} };
    }

    struct source_tensor
    {
      std::string name;
      std::string dtype;
      std::vector<int64_t> shape;
      std::string file;
      uint64_t offset{};
      uint64_t size{};
    };

    void read_safetensors(std::string const &path, std::vector<source_tensor> &out)
    {
      std::ifstream in{ path, std::ios::binary };
      if(!in) fail("can't read " + path);
      uint64_t n{};
      in.read(reinterpret_cast<char *>(&n), 8);
      if(!in || n > (1ull << 30)) fail("bad safetensors header in " + path);
      std::string header(n, '\0');
      in.read(header.data(), static_cast<std::streamsize>(n));
      auto const h{ json::parse(header) };
      for(auto const &[name, v] : h.fields())
      {
        if(name == "__metadata__") continue;
        if(!keep_text_tensor(name)) continue;
        source_tensor t;
        t.name = name;
        t.dtype = v.at("dtype").str();
        for(auto const &d : v.at("shape").items())
        {
          t.shape.push_back(d.integer());
        }
        auto const &offsets{ v.at("data_offsets").items() };
        t.file = path;
        t.offset = 8 + n + static_cast<uint64_t>(offsets.at(0).integer());
        t.size = static_cast<uint64_t>(offsets.at(1).integer() - offsets.at(0).integer());
        out.push_back(std::move(t));
      }
    }

    void json_escape(std::string &out, std::string_view s)
    {
      out.push_back('"');
      for(char c : s)
      {
        if(c == '"' || c == '\\')
        {
          out.push_back('\\');
          out.push_back(c);
        }
        else if(c == '\n') out += "\\n";
        else if(c == '\r') out += "\\r";
        else if(c == '\t') out += "\\t";
        else out.push_back(c);
      }
      out.push_back('"');
    }

    nvfp4_linear bind_nvfp4(model const &m, std::string const &prefix, int32_t out_f, int32_t in_f)
    {
      nvfp4_linear lin;
      lin.weight = &m.at(prefix + ".weight");
      lin.weight_scale = &m.at(prefix + ".weight_scale");
      lin.weight_scale_2 = &m.at(prefix + ".weight_scale_2");
      lin.input_scale = m.find(prefix + ".input_scale");
      lin.out_features = out_f;
      lin.in_features = in_f;
      if(lin.weight->type != dtype::u8)
      {
        fail(prefix + ".weight: expected U8 NVFP4");
      }
      if(lin.weight->shape.size() != 2 || lin.weight->shape[0] != out_f || lin.weight->shape[1] != in_f / 2)
      {
        fail(prefix + ".weight: unexpected shape");
      }
      if(lin.weight_scale->type != dtype::f8_e4m3 || lin.weight_scale->shape.size() != 2 ||
         lin.weight_scale->shape[0] != out_f || lin.weight_scale->shape[1] != in_f / 16)
      {
        fail(prefix + ".weight_scale: unexpected shape/dtype");
      }
      lin.scale2 = lin.weight_scale_2->get(0);
      if(lin.input_scale)
      {
        lin.act_scale = lin.input_scale->get(0);
      }
      return lin;
    }

    int32_t default_threads()
    {
      auto const hc = std::thread::hardware_concurrency();
      return hc > 0 ? static_cast<int32_t>(hc) : 4;
    }
  }

  char const *dtype_name(dtype const t)
  {
    switch(t)
    {
      case dtype::f32: return "f32";
      case dtype::bf16: return "bf16";
      case dtype::f16: return "f16";
      case dtype::f8_e4m3: return "f8_e4m3";
      case dtype::u8: return "u8";
      case dtype::u32: return "u32";
      case dtype::i32: return "i32";
      case dtype::i64: return "i64";
    }
    return "?";
  }

  size_t dtype_size(dtype const t)
  {
    switch(t)
    {
      case dtype::f32:
      case dtype::u32:
      case dtype::i32: return 4;
      case dtype::bf16:
      case dtype::f16: return 2;
      case dtype::f8_e4m3:
      case dtype::u8: return 1;
      case dtype::i64: return 8;
    }
    return 0;
  }

  int64_t tensor::numel() const
  {
    int64_t n = 1;
    for(auto d : shape) n *= d;
    return n;
  }

  float tensor::get(int64_t const i) const
  {
    auto const n = numel();
    if(i < 0 || i >= n) fail("tensor index out of bounds: " + name);
    switch(type)
    {
      case dtype::f32: return static_cast<float const *>(data)[i];
      case dtype::bf16: return bf16_to_f32(static_cast<uint16_t const *>(data)[i]);
      case dtype::f16: return f16_to_f32(static_cast<uint16_t const *>(data)[i]);
      case dtype::f8_e4m3: return fp8_e4m3_lut[static_cast<uint8_t const *>(data)[i]];
      case dtype::u8: return static_cast<float>(static_cast<uint8_t const *>(data)[i]);
      case dtype::u32: return static_cast<float>(static_cast<uint32_t const *>(data)[i]);
      case dtype::i32: return static_cast<float>(static_cast<int32_t const *>(data)[i]);
      case dtype::i64: return static_cast<float>(static_cast<int64_t const *>(data)[i]);
    }
    return 0.0f;
  }

  model::model() = default;

  model::~model()
  {
    if(gpu)
    {
      cuda_close(gpu);
      gpu = nullptr;
    }
    if(map && map != MAP_FAILED)
    {
      munmap(const_cast<void *>(map), map_size);
      map = nullptr;
    }
  }

  bool model::ablated() const
  {
    for(auto b : ablate)
    {
      if(b != 0) return true;
    }
    return false;
  }

  tensor const *model::find(std::string_view const name) const
  {
    auto const it = index.find(std::string{ name });
    return it == index.end() ? nullptr : &tensors[it->second];
  }

  tensor const &model::at(std::string_view const name) const
  {
    auto const *t = find(name);
    if(!t) fail("missing tensor " + std::string{ name });
    return *t;
  }

  float const *model::f32(tensor const *t) const
  {
    if(!t) fail("null tensor");
    if(t->type == dtype::f32) return static_cast<float const *>(t->data);
    auto const it = f32_copies.find(t);
    if(it != f32_copies.end()) return it->second.data();
    auto const n = static_cast<size_t>(t->numel());
    std::vector<float> buf(n);
    for(size_t i = 0; i < n; ++i)
    {
      buf[i] = t->get(static_cast<int64_t>(i));
    }
    auto [ins, _] = f32_copies.emplace(t, std::move(buf));
    return ins->second.data();
  }

  void convert(std::string const &source, std::string const &out_path)
  {
    fs::path const dir{ source };
    if(!fs::is_directory(dir)) fail("convert source is not a directory: " + source);

    std::vector<std::string> shards;
    for(auto const &entry : fs::directory_iterator(dir))
    {
      if(entry.is_regular_file() && entry.path().extension() == ".safetensors")
      {
        shards.push_back(entry.path().string());
      }
    }
    std::sort(shards.begin(), shards.end());
    if(shards.empty()) fail("no .safetensors files in " + source);

    std::vector<source_tensor> tensors;
    for(auto const &shard : shards)
    {
      read_safetensors(shard, tensors);
    }
    if(tensors.empty()) fail("no text model tensors found in " + source);
    std::sort(tensors.begin(), tensors.end(), [](auto const &a, auto const &b) {
      return a.name < b.name;
    });

    // Embedded metadata & tokenizer files.
    static char const *const meta_names[] = {
      "config.json",
      "tokenizer.json",
      "tokenizer_config.json",
      "chat_template.jinja",
      "generation_config.json",
      "hf_quant_config.json",
      "qat_quantization_spec.json"
    };
    struct embedded_file
    {
      std::string name;
      std::string content;
      uint64_t offset{};
    };
    std::vector<embedded_file> embedded;
    for(char const *fn : meta_names)
    {
      auto const p = dir / fn;
      if(fs::exists(p))
      {
        embedded.push_back({ fn, read_file_bytes(p), 0 });
      }
    }
    bool has_config = false;
    bool has_tokenizer = false;
    for(auto const &f : embedded)
    {
      if(f.name == "config.json") has_config = true;
      if(f.name == "tokenizer.json") has_tokenizer = true;
    }
    if(!has_config || !has_tokenizer)
    {
      fail("source directory must contain config.json and tokenizer.json");
    }

    // Compute aligned offsets relative to data_start.
    uint64_t cursor = 0;
    std::vector<uint64_t> tensor_offsets(tensors.size());
    for(size_t i = 0; i < tensors.size(); ++i)
    {
      cursor = align_up(cursor);
      tensor_offsets[i] = cursor;
      cursor += tensors[i].size;
    }
    for(auto &f : embedded)
    {
      cursor = align_up(cursor);
      f.offset = cursor;
      cursor += f.content.size();
    }

    // Build JSON header.
    std::string hdr = "{\"format\":\"glimmer1\",\"tensors\":[";
    for(size_t i = 0; i < tensors.size(); ++i)
    {
      if(i > 0) hdr.push_back(',');
      hdr += "{\"name\":";
      json_escape(hdr, tensors[i].name);
      hdr += ",\"dtype\":";
      json_escape(hdr, tensors[i].dtype);
      hdr += ",\"shape\":[";
      for(size_t d = 0; d < tensors[i].shape.size(); ++d)
      {
        if(d > 0) hdr.push_back(',');
        hdr += std::to_string(tensors[i].shape[d]);
      }
      hdr += "],\"offset\":" + std::to_string(tensor_offsets[i]);
      hdr += ",\"size\":" + std::to_string(tensors[i].size) + "}";
    }
    hdr += "],\"files\":[";
    for(size_t i = 0; i < embedded.size(); ++i)
    {
      if(i > 0) hdr.push_back(',');
      hdr += "{\"name\":";
      json_escape(hdr, embedded[i].name);
      hdr += ",\"offset\":" + std::to_string(embedded[i].offset);
      hdr += ",\"size\":" + std::to_string(embedded[i].content.size()) + "}";
    }
    hdr += "]}";

    fs::path const out_p{ out_path };
    if(out_p.has_parent_path()) fs::create_directories(out_p.parent_path());
    std::ofstream out{ out_path, std::ios::binary | std::ios::trunc };
    if(!out) fail("can't create " + out_path);

    uint64_t const hdr_len = hdr.size();
    out.write(magic, 8);
    out.write(reinterpret_cast<char const *>(&hdr_len), 8);
    out.write(hdr.data(), static_cast<std::streamsize>(hdr_len));

    uint64_t const data_start = align_up(16 + hdr_len);
    std::vector<char> zeros(alignment, 0);
    auto pad_to = [&](uint64_t target) {
      auto pos = static_cast<uint64_t>(out.tellp());
      while(pos < target)
      {
        auto const chunk = std::min<uint64_t>(target - pos, zeros.size());
        out.write(zeros.data(), static_cast<std::streamsize>(chunk));
        pos += chunk;
      }
    };

    // Group copy by shard file to minimize open/close overhead.
    std::vector<char> buf(4 * 1024 * 1024);
    std::string open_shard;
    std::ifstream shard_in;
    uint64_t total_bytes = 0;
    for(size_t i = 0; i < tensors.size(); ++i)
    {
      auto const &t = tensors[i];
      pad_to(data_start + tensor_offsets[i]);
      if(t.file != open_shard)
      {
        shard_in.close();
        shard_in.open(t.file, std::ios::binary);
        if(!shard_in) fail("can't reopen shard " + t.file);
        open_shard = t.file;
      }
      shard_in.seekg(static_cast<std::streamoff>(t.offset));
      uint64_t rem = t.size;
      while(rem > 0)
      {
        auto const chunk = std::min<uint64_t>(rem, buf.size());
        shard_in.read(buf.data(), static_cast<std::streamsize>(chunk));
        if(!shard_in) fail("short read on tensor " + t.name);
        out.write(buf.data(), static_cast<std::streamsize>(chunk));
        rem -= chunk;
      }
      total_bytes += t.size;
    }
    for(auto const &f : embedded)
    {
      pad_to(data_start + f.offset);
      out.write(f.content.data(), static_cast<std::streamsize>(f.content.size()));
    }
    out.flush();
    if(!out) fail("write failed on " + out_path);
    std::fprintf(stderr, "glimmer: converted %zu text tensors (%.2f GiB) -> %s\n",
                 tensors.size(), static_cast<double>(total_bytes) / (1024.0 * 1024.0 * 1024.0),
                 out_path.c_str());
  }

  model *open(std::string const &path)
  {
    int const fd = ::open(path.c_str(), O_RDONLY);
    if(fd < 0) fail("can't open " + path);
    struct stat st{};
    if(fstat(fd, &st) != 0 || st.st_size < 16)
    {
      ::close(fd);
      fail("bad model file " + path);
    }
    size_t const size = static_cast<size_t>(st.st_size);
    void *mapped = mmap(nullptr, size, PROT_READ, MAP_PRIVATE, fd, 0);
    ::close(fd);
    if(mapped == MAP_FAILED) fail("mmap failed on " + path);

    auto m = std::make_unique<model>();
    m->path = path;
    m->map = mapped;
    m->map_size = size;

    auto const *bytes = static_cast<uint8_t const *>(mapped);
    if(std::memcmp(bytes, magic, 8) != 0) fail("not a GLIMMER1 file: " + path);
    uint64_t hdr_len{};
    std::memcpy(&hdr_len, bytes + 8, 8);
    if(16 + hdr_len > size) fail("corrupt header in " + path);
    uint64_t const data_start = align_up(16 + hdr_len);
    if(data_start > size) fail("corrupt data offset in " + path);

    auto const hdr = json::parse(std::string_view{ reinterpret_cast<char const *>(bytes + 16), hdr_len });
    for(auto const &tv : hdr.at("tensors").items())
    {
      tensor t;
      t.name = tv.at("name").str();
      t.type = parse_dtype(tv.at("dtype").str());
      for(auto const &d : tv.at("shape").items())
      {
        t.shape.push_back(d.integer());
      }
      uint64_t const off = static_cast<uint64_t>(tv.at("offset").integer());
      uint64_t const sz = static_cast<uint64_t>(tv.at("size").integer());
      if(data_start + off + sz > size) fail("tensor out of bounds: " + t.name);
      t.data = bytes + data_start + off;
      t.nbytes = sz;
      m->index.emplace(t.name, m->tensors.size());
      m->tensors.push_back(std::move(t));
    }
    for(auto const &fv : hdr.at("files").items())
    {
      auto const &name = fv.at("name").str();
      uint64_t const off = static_cast<uint64_t>(fv.at("offset").integer());
      uint64_t const sz = static_cast<uint64_t>(fv.at("size").integer());
      if(data_start + off + sz > size) fail("file out of bounds: " + name);
      m->files.emplace(name, std::string_view{ reinterpret_cast<char const *>(bytes + data_start + off), sz });
    }

    // Parse config.json (text_config).
    auto const cfg_it = m->files.find("config.json");
    if(cfg_it == m->files.end()) fail("missing config.json in model");
    auto const root_cfg = json::parse(cfg_it->second);
    auto const &tc = root_cfg.get("text_config") ? root_cfg.at("text_config") : root_cfg;
    auto &c = m->cfg;
    c.layers = static_cast<int32_t>(tc.at("num_hidden_layers").integer());
    c.hidden = static_cast<int32_t>(tc.at("hidden_size").integer());
    c.intermediate = static_cast<int32_t>(tc.at("intermediate_size").integer());
    c.vocab = static_cast<int32_t>(tc.at("vocab_size").integer());
    if(tc.get("max_position_embeddings")) c.context = static_cast<int32_t>(tc.at("max_position_embeddings").integer());
    c.heads = static_cast<int32_t>(tc.at("num_attention_heads").integer());
    c.kv_heads = static_cast<int32_t>(tc.at("num_key_value_heads").integer());
    c.head_dim = tc.get("head_dim") ? static_cast<int32_t>(tc.at("head_dim").integer()) : (c.hidden / c.heads);
    if(tc.get("sliding_window")) c.window = static_cast<int32_t>(tc.at("sliding_window").integer());
    if(tc.get("rms_norm_eps")) c.rms_norm_eps = static_cast<float>(tc.at("rms_norm_eps").num());
    if(tc.get("post_norm_eps")) c.post_norm_eps = static_cast<float>(tc.at("post_norm_eps").num());
    if(tc.get("qk_scale_factor")) c.qk_scale_factor = static_cast<float>(tc.at("qk_scale_factor").num());
    if(tc.get("output_multiplier")) c.output_multiplier = static_cast<float>(tc.at("output_multiplier").num());
    if(tc.get("final_logit_softcapping")) c.final_logit_softcapping = static_cast<float>(tc.at("final_logit_softcapping").num());
    if(tc.get("rope_parameters") && tc.at("rope_parameters").get("rope_theta"))
    {
      c.rope_theta = static_cast<float>(tc.at("rope_parameters").at("rope_theta").num());
    }
    if(tc.get("bos_token_id")) c.bos_token = static_cast<int32_t>(tc.at("bos_token_id").integer());
    if(tc.get("eos_token_id")) c.eos_token = static_cast<int32_t>(tc.at("eos_token_id").integer());
    if(tc.get("pad_token_id")) c.pad_token = static_cast<int32_t>(tc.at("pad_token_id").integer());

    c.sliding_layers.assign(static_cast<size_t>(c.layers), false);
    if(tc.get("layer_types"))
    {
      auto const &lt = tc.at("layer_types").items();
      for(int32_t l = 0; l < c.layers && l < static_cast<int32_t>(lt.size()); ++l)
      {
        c.sliding_layers[static_cast<size_t>(l)] = (lt[static_cast<size_t>(l)].str() == "sliding_attention");
      }
    }
    c.layer_rope_theta.assign(static_cast<size_t>(c.layers), c.rope_theta);
    if(tc.get("layer_rope_theta"))
    {
      auto const &rt = tc.at("layer_rope_theta").items();
      for(int32_t l = 0; l < c.layers && l < static_cast<int32_t>(rt.size()); ++l)
      {
        c.layer_rope_theta[static_cast<size_t>(l)] = static_cast<float>(rt[static_cast<size_t>(l)].num());
      }
    }

    // Load tokenizer.
    load_tokenizer(*m);
    if(auto const id = token_id(*m, "<|eom|>"); id >= 0) c.eom_token = id;
    if(auto const id = token_id(*m, "<|eot|>"); id >= 0) c.eot_token = id;

    // Bind text model tensors.
    m->embed = bind_nvfp4(*m, "model.language_model.embed_tokens", c.vocab, c.hidden);
    m->out_norm = &m->at("model.language_model.norm.weight");
    m->lm_head = bind_nvfp4(*m, "lm_head", c.vocab, c.hidden);

    int32_t const q_dim = c.heads * c.head_dim;
    int32_t const kv_dim = c.kv_heads * c.head_dim;
    m->layers.resize(static_cast<size_t>(c.layers));
    m->ablate.assign(static_cast<size_t>(c.layers), 0);
    for(int32_t l = 0; l < c.layers; ++l)
    {
      auto &lw = m->layers[static_cast<size_t>(l)];
      lw.index = l;
      lw.sliding = c.sliding_layers[static_cast<size_t>(l)];
      lw.rope_theta = c.layer_rope_theta[static_cast<size_t>(l)];
      std::string const p = "model.language_model.layers." + std::to_string(l) + ".";
      lw.input_layernorm = &m->at(p + "input_layernorm.weight");
      lw.post_attention_layernorm = &m->at(p + "post_attention_layernorm.weight");
      lw.pre_feedforward_layernorm = &m->at(p + "pre_feedforward_layernorm.weight");
      lw.post_feedforward_layernorm = &m->at(p + "post_feedforward_layernorm.weight");

      lw.q_proj = bind_nvfp4(*m, p + "self_attn.q_proj", q_dim, c.hidden);
      lw.k_proj = bind_nvfp4(*m, p + "self_attn.k_proj", kv_dim, c.hidden);
      lw.v_proj = bind_nvfp4(*m, p + "self_attn.v_proj", kv_dim, c.hidden);
      lw.gate_proj = bind_nvfp4(*m, p + "self_attn.gate_proj", q_dim, c.hidden);
      lw.o_proj = bind_nvfp4(*m, p + "self_attn.o_proj", c.hidden, q_dim);

      lw.mlp_gate = bind_nvfp4(*m, p + "mlp.gate_proj", c.intermediate, c.hidden);
      lw.mlp_up = bind_nvfp4(*m, p + "mlp.up_proj", c.intermediate, c.hidden);
      lw.mlp_down = bind_nvfp4(*m, p + "mlp.down_proj", c.hidden, c.intermediate);
    }

    set_threads(*m, default_threads());
    m->gpu = cuda_open(*m);
    m->use_gpu = (m->gpu != nullptr);
    return m.release();
  }

  void close(model *m)
  {
    delete m;
  }

  void set_threads(model &m, int32_t const n)
  {
    int32_t const count = std::max(1, n);
    m.threads = count;
    m.workers = std::make_unique<pool>(count);
  }

  std::string gpu_name(model const &m)
  {
    return m.gpu ? cuda_device_name(m.gpu) : "none";
  }

  size_t gpu_vram_bytes(model const &m)
  {
    return m.gpu ? cuda_device_vram(m.gpu) : 0;
  }
}
