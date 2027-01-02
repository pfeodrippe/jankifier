// Qwen3 byte-level BPE tokenizer (tokenizer.json) with exact Qwen3 pre-tokenizer:
//   (?i:'s|'t|'re|'ve|'m|'ll|'d)|[^\r\n\p{L}\p{N}]?\p{L}+|\p{N}| ?[^\s\p{L}\p{N}]+[\r\n]*|\s*[\r\n]+|\s+(?!\S)|\s+
#include "internal.hpp"
#include "json.hpp"

#include <algorithm>
#include <stdexcept>

namespace qwen3
{
  namespace
  {
    struct unicode_range
    {
      uint32_t first;
      uint32_t last;
      uint8_t flags;
    };

#include "unicode_table.inc"

    enum : uint8_t
    {
      LU = 1,
      LL = 2,
      LT = 4,
      LM = 8,
      LO = 16,
      MARK = 32,
      NUM = 64,
      WHITE = 128,
      LETTER = LU | LL | LT | LM | LO
    };

    uint8_t classes(uint32_t const cp)
    {
      auto const *begin{ std::begin(unicode_ranges) };
      auto const *end{ std::end(unicode_ranges) };
      auto const it{ std::upper_bound(begin, end, cp, [](uint32_t c, unicode_range const &r) { return c < r.first; }) };
      if(it == begin) return 0;
      auto const &r{ *(it - 1) };
      return cp <= r.last ? r.flags : 0;
    }

    struct text
    {
      std::vector<uint32_t> cps;
      std::vector<uint8_t> cls;
      std::vector<size_t> offsets;
    };

    text decode_utf8(std::string_view s)
    {
      text t;
      size_t i{};
      while(i < s.size())
      {
        auto const c{ static_cast<unsigned char>(s[i]) };
        uint32_t cp{ c };
        size_t len{ 1 };
        if(c >= 0xf0)      { len = 4; cp = c & 0x07; }
        else if(c >= 0xe0) { len = 3; cp = c & 0x0f; }
        else if(c >= 0xc0) { len = 2; cp = c & 0x1f; }
        if(len > 1)
        {
          if(i + len > s.size()) { len = 1; cp = c; }
          else
          {
            for(size_t k{ 1 }; k < len; ++k)
              cp = (cp << 6) | (static_cast<unsigned char>(s[i + k]) & 0x3f);
          }
        }
        t.cps.push_back(cp);
        t.cls.push_back(classes(cp));
        t.offsets.push_back(i);
        i += len;
      }
      t.offsets.push_back(s.size());
      return t;
    }

    bool is_newline(uint32_t const cp) { return cp == '\r' || cp == '\n'; }

    struct splitter
    {
      text const &t;
      size_t n;

      bool letter(size_t i) const { return (t.cls[i] & LETTER) != 0; }
      bool prefix(size_t i) const { return !is_newline(t.cps[i]) && !(t.cls[i] & (LETTER | NUM)); }
      bool white(size_t i) const { return (t.cls[i] & WHITE) != 0; }
      bool punct(size_t i) const { return !(t.cls[i] & (WHITE | LETTER | NUM)); }

      size_t contraction(size_t i) const
      {
        if(i >= n || t.cps[i] != '\'') return i;
        auto at = [&](size_t k) -> uint32_t {
          if(k >= n) return 0;
          uint32_t c = t.cps[k];
          return (c >= 'A' && c <= 'Z') ? c + 32 : c;
        };
        uint32_t a = at(i + 1);
        uint32_t b = at(i + 2);
        if(a == 's' || a == 't' || a == 'm' || a == 'd') return i + 2;
        if((a == 'r' && b == 'e') || (a == 'v' && b == 'e') || (a == 'l' && b == 'l')) return i + 3;
        return i;
      }

      size_t match(size_t const i) const
      {
        // 1: (?i:'s|'t|'re|'ve|'m|'ll|'d)
        if(size_t c = contraction(i); c > i) return c;

        // 2: [^\r\n\p{L}\p{N}]?\p{L}+
        if(prefix(i) && i + 1 < n && letter(i + 1))
        {
          size_t e = i + 1;
          while(e < n && letter(e)) ++e;
          return e;
        }
        if(letter(i))
        {
          size_t e = i + 1;
          while(e < n && letter(e)) ++e;
          return e;
        }

        // 3: \p{N} (single digit in Qwen3!)
        if(t.cls[i] & NUM) return i + 1;

        // 4: ' '? [^\s\p{L}\p{N}]+ [\r\n]*
        for(int with_space = 1; with_space >= 0; --with_space)
        {
          size_t j = i;
          if(with_space)
          {
            if(t.cps[j] != ' ') continue;
            ++j;
          }
          if(j < n && punct(j))
          {
            size_t e = j;
            while(e < n && punct(e)) ++e;
            while(e < n && is_newline(t.cps[e])) ++e;
            return e;
          }
        }

        // 5..7: \s*[\r\n]+ | \s+(?!\S) | \s+
        if(white(i))
        {
          size_t w_end = i;
          while(w_end < n && white(w_end)) ++w_end;
          for(size_t k = w_end; k-- > i;)
          {
            if(is_newline(t.cps[k])) return k + 1;
          }
          if(w_end == n) return n;
          if(w_end - i >= 2) return w_end - 1;
          return w_end;
        }
        return i + 1;
      }
    };

    struct byte_map
    {
      uint32_t to_char[256]{};
      std::unordered_map<uint32_t, uint8_t> to_byte;

      byte_map()
      {
        std::vector<bool> direct(256);
        for(int b = '!'; b <= '~'; ++b) direct[b] = true;
        for(int b = 0xa1; b <= 0xac; ++b) direct[b] = true;
        for(int b = 0xae; b <= 0xff; ++b) direct[b] = true;
        uint32_t extra = 0;
        for(int b = 0; b < 256; ++b)
        {
          to_char[b] = direct[b] ? static_cast<uint32_t>(b) : 256u + extra++;
          to_byte[to_char[b]] = static_cast<uint8_t>(b);
        }
      }
    };

    byte_map const &bytes()
    {
      static byte_map const map;
      return map;
    }

    void put_utf8(std::string &out, uint32_t cp)
    {
      if(cp < 0x80) out.push_back(static_cast<char>(cp));
      else if(cp < 0x800)
      {
        out.push_back(static_cast<char>(0xc0 | (cp >> 6)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3f)));
      }
      else
      {
        out.push_back(static_cast<char>(0xe0 | (cp >> 12)));
        out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3f)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3f)));
      }
    }

    uint64_t pair_key(int32_t a, int32_t b)
    {
      return (static_cast<uint64_t>(static_cast<uint32_t>(a)) << 32) | static_cast<uint32_t>(b);
    }

    void encode_piece(tokenizer const &tok, std::string_view piece, std::vector<int32_t> &out)
    {
      auto const &bm = bytes();
      std::vector<int32_t> symbols;
      symbols.reserve(piece.size());
      for(unsigned char c : piece)
      {
        std::string one;
        put_utf8(one, bm.to_char[c]);
        auto it = tok.ids.find(one);
        symbols.push_back(it == tok.ids.end() ? -1 : it->second);
      }
      while(symbols.size() > 1)
      {
        uint64_t best_rank = UINT64_MAX;
        size_t at = 0;
        int32_t merged_id = -1;
        for(size_t i = 0; i + 1 < symbols.size(); ++i)
        {
          if(symbols[i] < 0 || symbols[i + 1] < 0) continue;
          auto it = tok.merges.find(pair_key(symbols[i], symbols[i + 1]));
          if(it != tok.merges.end())
          {
            uint64_t rank = it->second >> 32;
            if(rank < best_rank)
            {
              best_rank = rank;
              merged_id = static_cast<int32_t>(it->second & 0xffffffffu);
              at = i;
            }
          }
        }
        if(best_rank == UINT64_MAX) break;
        symbols[at] = merged_id;
        symbols.erase(symbols.begin() + static_cast<ptrdiff_t>(at + 1));
      }
      for(int32_t id : symbols)
      {
        if(id >= 0) out.push_back(id);
      }
    }

    void encode_plain(tokenizer const &tok, std::string_view s, std::vector<int32_t> &out)
    {
      if(s.empty()) return;
      auto t = decode_utf8(s);
      splitter sp{ t, t.cps.size() };
      size_t i = 0;
      while(i < sp.n)
      {
        size_t end = sp.match(i);
        encode_piece(tok, s.substr(t.offsets[i], t.offsets[end] - t.offsets[i]), out);
        i = end;
      }
    }

    std::string decode_piece_bytes(std::string_view piece)
    {
      auto const &bm = bytes();
      auto t = decode_utf8(piece);
      std::string out;
      out.reserve(t.cps.size());
      for(uint32_t cp : t.cps)
      {
        auto it = bm.to_byte.find(cp);
        if(it != bm.to_byte.end()) out.push_back(static_cast<char>(it->second));
        else put_utf8(out, cp);
      }
      return out;
    }
  }

  void load_tokenizer(model &m)
  {
    auto it = m.files.find("tokenizer.json");
    if(it == m.files.end()) throw std::runtime_error("qwen3: tokenizer.json missing from model file");

    auto doc = json::parse(it->second);
    auto const &model_obj = doc.at("model");
    auto const &vocab_obj = model_obj.at("vocab");

    int32_t max_id = m.cfg.vocab - 1;
    for(auto const &[k, v] : vocab_obj.fields())
    {
      int32_t id = static_cast<int32_t>(v.integer());
      if(id > max_id) max_id = id;
    }
    if(auto const *added = doc.get("added_tokens"))
    {
      for(auto const &item : added->items())
      {
        int32_t id = static_cast<int32_t>(item.at("id").integer());
        if(id > max_id) max_id = id;
      }
    }

    m.tok.pieces.assign(static_cast<size_t>(max_id + 1), {});
    m.tok.special.assign(static_cast<size_t>(max_id + 1), false);
    m.tok.ids.clear();
    m.tok.ids.reserve(static_cast<size_t>(max_id + 1) * 2);

    for(auto const &[k, v] : vocab_obj.fields())
    {
      int32_t id = static_cast<int32_t>(v.integer());
      m.tok.pieces[static_cast<size_t>(id)] = k;
      m.tok.ids[k] = id;
    }

    if(auto const *added = doc.get("added_tokens"))
    {
      for(auto const &item : added->items())
      {
        int32_t id = static_cast<int32_t>(item.at("id").integer());
        std::string content = item.at("content").str();
        m.tok.pieces[static_cast<size_t>(id)] = content;
        m.tok.ids[content] = id;
        m.tok.special[static_cast<size_t>(id)] = true;
        m.tok.specials.emplace_back(std::move(content), id);
      }
    }
    // Longest-match first for added/special tokens
    std::sort(m.tok.specials.begin(), m.tok.specials.end(),
              [](auto const &a, auto const &b) { return a.first.size() > b.first.size(); });

    if(auto const *merges = model_obj.get("merges"))
    {
      m.tok.merges.clear();
      m.tok.merges.reserve(merges->items().size() * 2);
      uint64_t rank = 0;
      for(auto const &entry : merges->items())
      {
        std::string a_str, b_str;
        if(entry.is_string())
        {
          auto const &es = entry.str();
          auto pos = es.find(' ');
          if(pos == std::string::npos) { ++rank; continue; }
          a_str = es.substr(0, pos);
          b_str = es.substr(pos + 1);
        }
        else if(entry.is_array() && entry.items().size() == 2)
        {
          a_str = entry.items()[0].str();
          b_str = entry.items()[1].str();
        }
        else { ++rank; continue; }

        auto ita = m.tok.ids.find(a_str);
        auto itb = m.tok.ids.find(b_str);
        auto itab = m.tok.ids.find(a_str + b_str);
        if(ita != m.tok.ids.end() && itb != m.tok.ids.end() && itab != m.tok.ids.end())
        {
          uint64_t val = (rank << 32) | static_cast<uint32_t>(itab->second);
          m.tok.merges.emplace(pair_key(ita->second, itb->second), val);
        }
        ++rank;
      }
    }
  }

  std::vector<int32_t> tokenize(model const &m, std::string_view text, bool special)
  {
    std::vector<int32_t> out;
    if(text.empty()) return out;
    if(!special || m.tok.specials.empty())
    {
      encode_plain(m.tok, text, out);
      return out;
    }
    size_t pos = 0;
    size_t plain_start = 0;
    while(pos < text.size())
    {
      bool matched = false;
      for(auto const &[tok_str, tok_id] : m.tok.specials)
      {
        if(!tok_str.empty() && text.substr(pos).starts_with(tok_str))
        {
          if(pos > plain_start) encode_plain(m.tok, text.substr(plain_start, pos - plain_start), out);
          out.push_back(tok_id);
          pos += tok_str.size();
          plain_start = pos;
          matched = true;
          break;
        }
      }
      if(!matched) ++pos;
    }
    if(plain_start < text.size()) encode_plain(m.tok, text.substr(plain_start), out);
    return out;
  }

  std::string detokenize(model const &m, int32_t const *ids, size_t n)
  {
    std::string out;
    for(size_t i = 0; i < n; ++i)
    {
      int32_t id = ids[i];
      if(id < 0 || static_cast<size_t>(id) >= m.tok.pieces.size()) continue;
      if(m.tok.special[static_cast<size_t>(id)]) out += m.tok.pieces[static_cast<size_t>(id)];
      else out += decode_piece_bytes(m.tok.pieces[static_cast<size_t>(id)]);
    }
    return out;
  }

  std::string detokenize(model const &m, std::vector<int32_t> const &ids)
  {
    return detokenize(m, ids.data(), ids.size());
  }

  int32_t token_id(model const &m, std::string_view piece)
  {
    auto it = m.tok.ids.find(std::string(piece));
    if(it != m.tok.ids.end()) return it->second;
    // Try byte-encoded form
    auto const &bm = bytes();
    std::string mapped;
    for(unsigned char c : piece) put_utf8(mapped, bm.to_char[c]);
    it = m.tok.ids.find(mapped);
    return it == m.tok.ids.end() ? -1 : it->second;
  }
}
