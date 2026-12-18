#include "model.hpp"

#include <algorithm>
#include <cstring>
#include <fstream>
#include <iterator>
#include <limits>
#include <map>
#include <numeric>
#include <stdexcept>
#include <utility>

#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#endif

namespace kf {
namespace {
constexpr size_t MaxFileSize = 64 * 1024 * 1024;
constexpr size_t MaxEvents = 2'000'000;
constexpr size_t MaxParts = 4096;
constexpr size_t MaxBeats = 250'000;
using Tick = uint64_t;

[[noreturn]] void fail(const char* message) {
    throw std::runtime_error(message);
}

#ifdef _WIN32
std::wstring decodeText(const char* data, int length) {
    if (!length) return {};
    // SMF track names do not specify an encoding. Prefer Unicode, then try
    // older Japanese sequencers and the machine's native ANSI codepage.
    for (UINT cp : {UINT(CP_UTF8), UINT(932), UINT(CP_ACP)}) {
        int n = MultiByteToWideChar(cp, MB_ERR_INVALID_CHARS, data, length, nullptr, 0);
        if (!n) continue;
        std::wstring name(n, L' ');
        if (MultiByteToWideChar(cp, MB_ERR_INVALID_CHARS, data, length, name.data(), n) == n)
            return name;
    }
    return {};
}
#else
std::wstring decodeText(const char* data, int length) {
    // Non-Windows test hosts use UTF-8 filenames and 32-bit wchar_t.
    std::wstring text;
    auto bytes = reinterpret_cast<const uint8_t*>(data);
    for (int i = 0; i < length;) {
        uint32_t c = bytes[i++];
        if (c >= 128) {
            if (c < 0xc2 || c > 0xf4) return {};
            int extra = c < 0xe0 ? 1 : (c < 0xf0 ? 2 : 3);
            if (extra > length - i) return {};
            c &= 0x7f >> (extra + 1);
            for (int j = 0; j < extra; ++j) {
                uint8_t tail = bytes[i++];
                if ((tail & 0xc0) != 0x80) return {};
                c = (c << 6) | (tail & 0x3f);
            }
            if ((extra == 2 && c < 0x800) || (extra == 3 && c < 0x10000) ||
                (c >= 0xd800 && c <= 0xdfff) || c > 0x10ffff) return {};
        }
        text.push_back(static_cast<wchar_t>(c));
    }
    return text;
}
#endif

std::wstring trackTitle(const uint8_t* bytes, size_t count) {
    if (!count || count >= 4096) return {};
    auto name = decodeText(reinterpret_cast<const char*>(bytes), int(count));
    for (auto& ch : name)
        if (ch < 32 || (ch >= 127 && ch < 160) || ch == 0xfeff) ch = L' ';
    const auto begin = name.find_first_not_of(L' ');
    if (begin == std::wstring::npos) return {};
    name = name.substr(begin, name.find_last_not_of(L' ') - begin + 1);
    if (name.size() > 80) {
        name.resize(80);
        if (name.back() >= 0xd800 && name.back() <= 0xdbff) name.pop_back();
    }
    return name;
}

// Every chunk, track and meta-event has its own bounds. No input-controlled
// lengths are added to an offset before checking how many bytes remain.
struct Reader {
    const uint8_t* ptr;
    size_t left;
    bool starts(const char (&id)[5]) const {
        return left >= 4 && std::memcmp(ptr, id, 4) == 0;
    }
    uint8_t byte() {
        if (!left) fail("MIDI 数据提前结束，文件可能不完整。");
        --left;
        return *ptr++;
    }
    uint32_t number(int length) {
        uint32_t n = 0;
        while (length--) n = n * 256 + byte();
        return n;
    }
    uint32_t little32() {
        uint32_t n = 0;
        for (int i = 0; i < 32; i += 8) n |= uint32_t(byte()) << i;
        return n;
    }
    uint32_t variable() {
        uint32_t n = 0;
        for (int i = 0; i < 4; ++i) {
            uint8_t x = byte();
            n = (n << 7) | (x & 127);
            if (!(x & 128)) return n;
        }
        fail("MIDI 中的变长数据格式无效。");
    }
    Reader take(size_t n) {
        if (n > left) fail("MIDI 区块长度超出文件。");
        Reader part{ptr, n};
        if (n) ptr += n;
        left -= n;
        return part;
    }
};

Reader unwrap(Reader in) {
    if (!in.starts("RIFF")) return in;
    in.take(4);
    auto riff = in.take(in.little32());
    if (!riff.starts("RMID")) fail("RIFF 文件中没有 MIDI 数据。");
    riff.take(4);
    while (riff.left >= 8) {
        const bool data = riff.starts("data");
        riff.take(4);
        const auto size = riff.little32();
        auto chunk = riff.take(size);
        if (data) return chunk;
        if (size & 1) riff.take(1); // RIFF subchunks align to 16 bits.
    }
    fail("RIFF MIDI 文件缺少乐曲数据。");
}

// Metadata tags below 0x80 cannot collide with MIDI status bytes.
constexpr uint8_t TempoTag = 0x51, MeterTag = 0x58;
struct Event {
    Tick tick;
    uint32_t order;
    uint16_t track;
    uint8_t status;
    uint8_t a, b;
    uint32_t micros;
};

struct Smf {
    std::vector<std::wstring> names;
    std::vector<Event> events;
    Tick lastTick = 0;
    int division = 0;

    void track(Reader r, uint16_t index) {
        Tick tick = 0;
        uint8_t running = 0;
        while (r.left) {
            tick += r.variable();
            lastTick = std::max(lastTick, tick);
            uint8_t status = r.byte();
            const auto append = [&](uint8_t code, uint8_t a = 0, uint8_t b = 0, uint32_t us = 0) {
                if (events.size() >= MaxEvents) fail("MIDI 事件过多，无法载入。");
                events.push_back({tick, uint32_t(events.size()), index, code, a, b, us});
            };
            if (status == 0xff) {
                auto tag = r.byte();
                auto m = r.take(r.variable());
                if (tag == 0x2f) break;
                if (tag == TempoTag && m.left == 3) {
                    const auto us = m.number(3);
                    if (us) append(tag, 0, 0, us);
                } else if (tag == MeterTag && m.left >= 2) {
                    const auto n = m.byte(), d = m.byte();
                    if (n && d <= 7) append(tag, n, d);
                } else if (tag == 3) {
                    auto name = trackTitle(m.ptr, m.left);
                    if (!name.empty()) names[index] = std::move(name);
                }
            } else if (status == 0xf0 || status == 0xf7) {
                r.take(r.variable());
                running = 0;
            } else if (status < 0xf0) {
                uint8_t a;
                if (status < 128) {
                    if (!running) fail("音轨缺少 MIDI 状态字节。");
                    a = status;
                    status = running;
                } else {
                    running = status;
                    a = r.byte();
                }
                const int code = status & 0xf0;
                uint8_t b = (code == 0xc0 || code == 0xd0) ? 0 : r.byte();
                // Legacy files sometimes encode maximum channel volume as FF.
                if (code == 0xb0 && a == 7 && b == 255) b = 127;
                if (a >= 128 || b >= 128) fail("音轨包含无效的 MIDI 数据。");
                if (code != 0xa0 && code != 0xd0) append(status, a, b);
            } else {
                fail("MIDI 包含无法解析的系统事件。");
            }
        }
    }

    explicit Smf(Reader input) {
        auto r = unwrap(input);
        if (!r.starts("MThd")) fail("请选择有效的 .mid、.midi 或 .rmi 文件。");
        r.take(4);
        auto h = r.take(r.number(4));
        if (h.left < 6) fail("MIDI 文件头不完整。");
        const auto format = h.number(2), tracks = h.number(2);
        division = int(h.number(2));
        if (format > 1) fail("请导出为标准 MIDI 格式 0 或 1。");
        if (!tracks) fail("文件没有音轨。");
        names.resize(tracks);
        for (unsigned index = 0; index < tracks;) {
            if (r.left < 8) fail("部分 MIDI 音轨缺失。");
            const bool isTrack = r.starts("MTrk");
            r.take(4);
            auto chunk = r.take(r.number(4));
            if (isTrack) track(chunk, uint16_t(index++));
        }
        std::sort(events.begin(), events.end(), [](const Event& a, const Event& b) {
            return a.tick == b.tick ? a.order < b.order : a.tick < b.tick;
        });
    }
};

struct TempoClock {
    struct Segment { Tick tick; double time; uint32_t micros; };
    std::vector<Segment> points{{0, 0, 500000}};
    int division;
    double fixedStep = 0; // SMPTE ticks have a fixed duration independent of tempo.

    explicit TempoClock(const Smf& file, Score& score) : division(file.division) {
        if (!division) fail("MIDI 的时间分辨率无效。");
        if (division & 0x8000) {
            int frames = 256 - (division >> 8), sub = division & 0xff;
            if ((frames != 24 && frames != 25 && frames != 29 && frames != 30) || !sub)
                fail("SMPTE 帧率无效。");
            fixedStep = 1.0 / (sub * (frames == 29 ? 30000.0 / 1001.0 : frames));
        }
        for (const auto& e : file.events) {
            if (e.status != TempoTag) continue;
            const auto& last = points.back();
            if (e.tick == last.tick) points.back().micros = e.micros;
            else points.push_back({e.tick, seconds(last, double(e.tick)), e.micros});
        }
        score.tempos.reserve(points.size());
        for (const auto& p : points) score.tempos.push_back({p.time, 60000000.0 / p.micros});
    }
    double seconds(const Segment& p, double tick) const {
        if (fixedStep) return tick * fixedStep;
        return p.time + (tick - p.tick) * p.micros / 1e6 / division;
    }
    double at(double tick) const {
        if (fixedStep) return tick * fixedStep;
        auto it = std::upper_bound(points.begin(), points.end(), tick,
            [](double t, const Segment& p){return t < p.tick;});
        return seconds(*std::prev(it), tick);
    }
    void grid(const Smf& file, Score& score) const {
        int measure = 1, numerator = 4, denominator = 4;
        double tick = 0;
        const auto addBeats = [&](double limit) {
            int n = 0;
            while (tick < limit - 0.00001) {
                double time = at(tick);
                if (time > score.duration + 0.001 || score.beats.size() >= MaxBeats) return false;
                score.beats.push_back({time, measure, n == 0});
                n = (n + 1) % numerator;
                if (!n) ++measure;
                double quarter = fixedStep ? 60.0 / score.bpmAt(time) / fixedStep : double(division);
                tick += quarter * 4 / denominator;
            }
            if (n) ++measure;
            return true;
        };
        for (const auto& e : file.events) {
            if (e.status != MeterTag) continue;
            if (!addBeats(double(e.tick))) return;
            tick = double(e.tick);
            numerator = e.a;
            denominator = 1 << e.b;
        }
        addBeats(std::numeric_limits<double>::infinity());
    }
};

void layout(Score& score) {
    score.low = 127;
    score.high = 0;
    score.maxEnd.reserve(score.notes.size());
    score.maxRelease.reserve(score.notes.size());
    double lastEnd = 0, lastRelease = 0;
    for (const auto& n : score.notes) {
        lastEnd = std::max(lastEnd, n.end);
        lastRelease = std::max(lastRelease, n.release);
        score.maxEnd.push_back(lastEnd);
        score.maxRelease.push_back(lastRelease);
        auto& p = score.parts[n.part];
        ++p.count;
        p.center += n.pitch;
        p.low = std::min(p.low, n.pitch);
        p.high = std::max(p.high, n.pitch);
    }
    std::vector<int> order(score.parts.size());
    std::iota(order.begin(), order.end(), 0);
    for (auto i : order) {
        auto& p = score.parts[i];
        p.center /= p.count;
        p.color = (i + 1) % 8;
        score.low = std::min(score.low, p.low);
        score.high = std::max(score.high, p.high);
    }
    std::stable_sort(order.begin(), order.end(), [&](int a, int b) {
        auto& x = score.parts[a];
        auto& y = score.parts[b];
        return x.keyboard() != y.keyboard() ? x.keyboard() : x.center < y.center;
    });
    for (int i : order) if (score.parts[i].keyboard()) score.keyboardParts.push_back(i);
    if (order.size() > 2 || score.keyboardParts.size() == 2) {
        int color = score.split() ? 2 : 0;
        for (int i : order) {
            if (score.split() && score.parts[i].keyboard()) continue;
            score.parts[i].color = color++ % 8;
        }
    }
}

void resolve(const Smf& file, const TempoClock& clock, Score& score) {
    double until = clock.at(double(file.lastTick));
    if (until > 24 * 3600) fail("MIDI 时间超出可播放范围。");
    std::array<int, 16> programs{};
    std::vector<int16_t> trackPrograms(file.names.size() * 16, -1);
    std::map<int, int> lanes;
    std::array<bool, 16> pedal{};
    std::array<std::vector<int>, 16> pending;
    // Keep distinct queues for the same pitch on different tracks. Controller
    // 120/123 can then drain exactly one MIDI channel without scanning the rest.
    std::array<std::map<int, std::vector<int>>, 16> held;
    bool ignored = false;
    auto release = [&](int ch, double time) {
        for (int i : pending[ch]) {
            auto& note = score.notes[i];
            note.release = std::max(time, note.end);
        }
        pending[ch].clear();
        pedal[ch] = false;
    };
    auto end = [&](int i, int ch, double time) {
        if (i < 0) return; // Filtered FX still consume their corresponding note-off.
        auto& n = score.notes[i];
        n.end = n.release = std::max(n.start + 0.012, time);
        if (pedal[ch] && ch != 9) pending[ch].push_back(i);
    };
    for (const auto& e : file.events) {
        if (e.status < 128) continue;
        int ch = e.status & 15, code = e.status & 0xf0;
        int source = e.track * 16 + ch, key = e.track * 128 + e.a;
        double t = clock.at(double(e.tick));
        if (code == 0xc0) {
            trackPrograms[source] = e.a;
            programs[ch] = e.a;
        } else if (code == 0x90 && e.b) {
            int program = trackPrograms[source] >= 0 ? trackPrograms[source] : programs[ch];
            if (ch == 9) program = 128;
            auto& keys = held[ch][key];
            if (keys.size() >= 128) {
                end(keys.front(), ch, t);
                keys.erase(keys.begin());
            }
            if ((program >= 96 && program <= 103) || (program >= 120 && program <= 127)) {
                ignored = true;
                keys.push_back(-1);
                continue;
            }
            auto entry = lanes.emplace(source * 129 + program, int(score.parts.size()));
            if (entry.second) {
                if (score.parts.size() >= MaxParts) fail("文件包含过多独立声部。");
                auto name = file.names[e.track];
                if (name.empty()) name = L"音轨 " + std::to_wstring(e.track + 1);
                score.parts.push_back({e.track, ch, program, std::move(name), 0, 127, 0});
            }
            keys.push_back(int(score.notes.size()));
            score.notes.push_back({t, 0, 0, e.a, e.b, entry.first->second});
        } else if (code == 0x80 || code == 0x90) {
            auto it = held[ch].find(key);
            if (it != held[ch].end()) {
                auto& keys = it->second;
                end(keys.front(), ch, t);
                keys.erase(keys.begin());
                if (keys.empty()) held[ch].erase(it);
            }
        } else if (code == 0xb0) {
            if (e.a == 64) {
                if (e.b < 64) release(ch, t);
                else pedal[ch] = true;
            } else if (e.a == 120 || e.a == 123) {
                if (e.a == 120) release(ch, t);
                for (auto& pair : held[ch]) for (int id : pair.second) end(id, ch, t);
                held[ch].clear();
            } else if (e.a == 7 || e.a == 10 || e.a == 11 || e.a == 121) {
                if (e.a == 121) release(ch, t);
                score.controls.push_back({t, ch, e.a, e.b});
            }
        } else if (code == 0xe0) {
            score.controls.push_back({t, ch, 128, e.b * 128 + e.a});
        }
    }
    if (score.notes.empty()) fail(ignored ? "这份 MIDI 只有音效声部，没有可演奏的通用乐器。"
                                          : "文件里没有可演奏的音符。");
    for (int ch = 0; ch < 16; ++ch) {
        for (auto& pair : held[ch]) for (int id : pair.second)
            if (id >= 0) end(id, ch, std::max(until, score.notes[id].start + 0.25));
        release(ch, until);
    }
    layout(score);
    double tail = score.maxRelease.back();
    score.duration = std::max(tail + 0.65, std::min(tail + 3, until));
}
} // namespace

double Score::bpmAt(double time) const {
    if (tempos.empty()) return 120;
    auto it = std::upper_bound(tempos.begin(), tempos.end(), time,
        [](double t, const Tempo& p){return t < p.time;});
    return it == tempos.begin() ? tempos.front().bpm : std::prev(it)->bpm;
}

Score parseMidi(const std::vector<uint8_t>& data, const std::wstring& title) {
    if (data.size() > MaxFileSize) fail("文件超过 64 MB，无法载入。");
    Smf file({data.data(), data.size()});
    Score score;
    score.title = title;
    TempoClock clock(file, score);
    resolve(file, clock, score);
    clock.grid(file, score);
    return score;
}

Score readMidi(const fs::path& file) {
    std::ifstream input(file, std::ios::binary | std::ios::ate);
    if (!input) fail("无法打开 MIDI 文件，请确认文件存在且可读取。");
    const std::streamoff size = input.tellg();
    if (size < 0) fail("无法读取 MIDI 文件大小。");
    if (size > std::streamoff(MaxFileSize)) fail("文件超过 64 MB，无法载入。");
    std::vector<uint8_t> data(static_cast<size_t>(size));
    input.seekg(0);
    if (size && !input.read(reinterpret_cast<char*>(data.data()), size))
        fail("无法读取完整的 MIDI 文件。");
#ifdef _WIN32
    return parseMidi(data, file.stem().native());
#else
    auto name = file.stem().native();
    return parseMidi(data, decodeText(name.data(), int(name.size())));
#endif
}
} // namespace kf
