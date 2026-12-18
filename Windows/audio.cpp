#include "audio.hpp"
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <fstream>
#include <mutex>
#include <stdexcept>
#include <tuple>

#if defined(_WIN32) && !defined(KEYFALL_OFFLINE)
#define KEYFALL_WAVEOUT
#include <windows.h>
#include <mmsystem.h>
#include <thread>
#include <chrono>
#endif

#define TSF_NO_STDIO
#define TSF_IMPLEMENTATION
#include "vendor/tsf.h"

namespace kf {
namespace sound {
constexpr int rate = 44100;
constexpr int block = 256;
constexpr int quantum = 64;
constexpr int polyphony = 256; // Per loaded family, including release tails.
struct Close { void operator()(tsf* f) const { tsf_close(f); } };
using Font = std::unique_ptr<tsf, Close>;

struct Banks {
    fs::path directory;
    std::array<Font,18> fonts;
    explicit Banks(const fs::path& path) : directory(path) {}

    tsf* get(int program) {
        if (!((program >= 0 && program < 96) || (program >= 104 && program < 120) || program == 128))
            throw std::runtime_error("该乐器不在内置通用音色库中。");
        const int family = program >= 4 && program <= 7 ? 17 : program / 8;
        auto& font = fonts[family];
        if (!font) {
            char filename[16] = "GM00b.sf2";
            if (family != 17) std::snprintf(filename, sizeof filename, "GM%02d.sf2", family);
            // filesystem::path keeps non-ASCII installation paths intact on Windows.
            std::ifstream input(directory / filename, std::ios::binary | std::ios::ate);
            auto length = input.tellg();
            uint32_t header[3] = {};
            if (length < 12 || length > 128*1024*1024 ||
                !input.seekg(0).read(reinterpret_cast<char*>(header),12) ||
                header[0] != 0x46464952 || header[2] != 0x6B626673 || header[1] != length - std::streamoff(8))
                throw std::runtime_error(std::string("缺少内置乐器文件或文件不完整，请重新解压安装包。\n") + filename);
            input.seekg(0);
            tsf_stream stream {
                &input,
                [](void* data, void* dst, unsigned n) -> int {
                    auto& in = *static_cast<std::ifstream*>(data);
                    return in.read(static_cast<char*>(dst), n) ? int(n) : 0;
                },
                [](void* data, unsigned n) -> int {
                    return static_cast<std::ifstream*>(data)->seekg(n,std::ios::cur) ? 1 : 0;
                }
            };
            Font temp(tsf_load(&stream));
            if (!temp) throw std::runtime_error(std::string("无法读取内置乐器文件。\n") + filename);
            tsf_set_output(temp.get(), TSF_STEREO_INTERLEAVED, rate, 0);
            if (!tsf_set_max_voices(temp.get(), polyphony)) throw std::bad_alloc();
            font = std::move(temp);
        }
        return font.get();
    }
};

struct Channel {
    float level=1, expression=1, pan=.5f;
    int bend=8192;

    void change(const Control& e) {
        switch (e.kind) {
            case 7: level = e.value / 127.f; break;
            case 11: expression = e.value / 127.f; break;
            case 10: pan = .5f + (e.value - 64) / (e.value >= 64 ? 126.f : 128.f); break;
            case 128: bend = e.value; break;
            case 121: expression = 1; bend = 8192; break;
        }
    }
};

enum Kind { up, control, down };
struct Edge { double time; Kind kind; int index; };
struct Change { double time; Channel state; };
struct Group { double time; Keys keys; };

struct Timeline {
    std::shared_ptr<const Score> score;
    std::vector<Edge> edges;
    std::array<std::vector<Change>,16> history;
    std::array<std::vector<int>,16> parts;
    explicit Timeline(std::shared_ptr<const Score> s) : score(std::move(s)) {
        if (!score || !(score->duration > 0) || !std::isfinite(score->duration))
            throw std::runtime_error("没有可播放的乐曲。");
        for (int i=0; i<int(score->parts.size()); ++i)
            parts.at(score->parts[i].channel).push_back(i);
        edges.reserve(score->notes.size()*2 + score->controls.size());
        for (int i=0; i<int(score->notes.size()); ++i) {
            const auto& n = score->notes[i];
            if (n.part < 0 || n.part >= int(score->parts.size()) || n.pitch < 0 || n.pitch > 127)
                throw std::runtime_error("音轨或音符编号无效。");
            edges.push_back({n.start, down, i});
            edges.push_back({n.release, up, i}); // Includes the MIDI damper pedal.
        }
        for (int i=0; i<int(score->controls.size()); ++i) {
            const auto& e = score->controls[i];
            auto& chain = history.at(e.channel);
            Channel state = chain.empty() ? Channel{} : chain.back().state;
            state.change(e);
            chain.push_back({e.time,state});
            edges.push_back({e.time,control,i});
        }
        std::sort(edges.begin(),edges.end(),[](auto& a,auto& b){
            return std::tie(a.time,a.kind,a.index) < std::tie(b.time,b.kind,b.index);
        });
    }
};

struct PartVoice {
    tsf* font;
    int preset;
    std::array<int,128> owner; // Ignore an older note-off after the same pitch retriggers.
};

struct Rack {
    Mix mix;
    bool solo;
    std::vector<PartVoice> parts;
    std::vector<tsf*> used;
    std::vector<Group> groups;

    Rack(Banks& banks, const Score& score, const Mix& value) : mix(value), solo(mix.solos()) {
        if (mix.parts.size() != score.parts.size()) throw std::runtime_error("音轨数量不匹配。");
        parts.reserve(mix.parts.size());
        for (int i=0; i<int(mix.parts.size()); ++i) {
            int p = mix.parts[i].program;
            auto* font = banks.get(p);
            int preset = tsf_get_presetindex(font, p==128 ? 128 : 0, p%128);
            if (preset < 0) throw std::runtime_error("内置乐器缺少预设。");
            // Allocate an independent live channel, so releasing a piano key
            // cannot interrupt an overlapping sequencer note on the same part.
            if (!tsf_channel_init(font,2*i+1)) throw std::bad_alloc();
            parts.push_back({font,preset,{}});
            if (std::find(used.begin(),used.end(),font)==used.end()) used.push_back(font);
        }
        for (const auto& n : score.notes) {
            if (score.parts[n.part].drums() || mix.parts[n.part].program==128 || !mix.includes(score,n,solo)) continue;
            if (groups.empty() || n.start - groups.back().time >= .035) groups.push_back({n.start,{}});
            groups.back().keys.set(n.pitch);
        }
    }

    void select() {
        for (int i=0; i<int(parts.size()); ++i) {
            const auto& p = parts[i];
            tsf_channel_set_presetindex(p.font,2*i,p.preset);
            tsf_channel_set_presetindex(p.font,2*i+1,p.preset);
        }
    }
};

struct Renderer {
    Banks banks;
    std::unique_ptr<Timeline> timeline;
    std::unique_ptr<Rack> rack;
    Playback state;
    Loop loop;
    double speed=1;
    float volume=.8f;
    bool practice=false;
    size_t cursor=0, nextGroup=0;
    std::array<int,128> live;
    std::array<Channel,16> channels;

    explicit Renderer(const fs::path& path) : banks(path) { live.fill(-1); }
    double duration() const { return timeline ? timeline->score->duration : 0; }

    void load(std::shared_ptr<const Score> score, const Mix& mix) {
        // Finish allocations and validate all presets before retiring the old song.
        auto song = std::make_unique<Timeline>(std::move(score));
        auto voices = std::make_unique<Rack>(banks, *song->score, mix);
        silence();
        timeline = std::move(song);
        rack = std::move(voices);
        rack->select();
        loop = {};
        speed = 1;
        practice = false;
        state = {};
        jump(0);
    }

    void setMix(const Mix& value) {
        if (!timeline) return;
        // A fader drag must not restart held samples on every mouse move.
        // Rebuild practice groups only when a track actually enters/leaves
        // the mix or its preset changes.
        auto& current = rack->mix;
        if (value.low==current.low && value.high==current.high &&
            value.parts.size()==current.parts.size() &&
            std::equal(current.parts.begin(),current.parts.end(),value.parts.begin(),
                [](const PartMix& a, const PartMix& b) {
                    return a.program==b.program && a.mute==b.mute && a.solo==b.solo &&
                           (a.volume>0)==(b.volume>0);
                })) {
            std::bitset<16> changed;
            for (size_t i=0; i<value.parts.size(); ++i) {
                if (current.parts[i].volume!=value.parts[i].volume) {
                    current.parts[i].volume=value.parts[i].volume;
                    changed.set(timeline->score->parts[i].channel);
                }
            }
            for (int c=0; c<16; ++c) if (changed[c]) apply(c);
            return;
        }
        auto voices = std::make_unique<Rack>(banks,*timeline->score,value);
        silence();
        rack = std::move(voices);
        rack->select();
        jump(state.position);
        advance(0);
    }

    void silence() {
        if (rack) {
            for (auto* f : rack->used)
                for (int i=0; i<f->voiceNum; ++i) tsf_voice_kill(&f->voices[i]);
            for (auto& p : rack->parts) p.owner.fill(-1);
        }
        live.fill(-1);
        state.pressed.reset();
        state.waiting.reset();
    }

    void apply(int channel) {
        const auto& c = channels[channel];
        for (int i : timeline->parts[channel]) {
            auto* f = rack->parts[i].font;
            float gain = c.level * c.expression * rack->mix.parts[i].volume;
            for (int k : {2*i,2*i+1}) {
                tsf_channel_set_volume(f,k,gain);
                tsf_channel_set_pan(f,k,c.pan);
                tsf_channel_set_pitchwheel(f,k,c.bend);
            }
        }
    }

    void playNote(int index, bool held=false) {
        const auto& score = *timeline->score;
        const auto& n = score.notes[index];
        if (!rack->mix.includes(score,n,rack->solo)) return;
        auto& p = rack->parts[n.part];
        auto& owner = p.owner[n.pitch];
        if (owner >= 0) tsf_channel_note_off(p.font,2*n.part,n.pitch);
        owner = index;
        tsf_channel_note_on(p.font,2*n.part,n.pitch,n.velocity*(held ? .65f : 1.f)/127.f);
    }

    void dispatch(double time, bool inclusive=true) {
        const auto& s = *timeline->score;
        while (cursor < timeline->edges.size()) {
            const Edge& e = timeline->edges[cursor];
            if (e.time > time || (!inclusive && e.time == time)) break;
            ++cursor;
            if (e.kind == down) playNote(e.index);
            else if (e.kind == up) {
                const auto& n = s.notes[e.index];
                auto& p = rack->parts[n.part];
                if (p.owner[n.pitch] == e.index) {
                    p.owner[n.pitch] = -1;
                    tsf_channel_note_off(p.font,2*n.part,n.pitch);
                }
            } else {
                const auto& cc = s.controls[e.index];
                channels[cc.channel].change(cc);
                apply(cc.channel);
            }
        }
    }

    void resetPractice() {
        state.waiting.reset();
        if (!rack) return;
        nextGroup = std::lower_bound(rack->groups.begin(),rack->groups.end(),state.position-1e-7,
            [](const Group& group,double t){ return group.time<t; }) - rack->groups.begin();
    }

    void jump(double time) {
        silence();
        state.position = time;
        resetPractice();
        if (!timeline) return;
        const auto& s = *timeline->score;
        for (int c=0; c<16; ++c) {
            const auto& changes = timeline->history[c];
            auto it = std::lower_bound(changes.begin(),changes.end(),time,
                [](const Change& change,double t){ return change.time<t; });
            channels[c] = it==changes.begin() ? Channel{} : std::prev(it)->state;
            apply(c);
        }
        cursor = std::lower_bound(timeline->edges.begin(),timeline->edges.end(),time,
            [](const Edge& e,double t){ return e.time<t; }) - timeline->edges.begin();
        if (!state.playing) return;
        // Chase only notes whose sustain has not ended. Percussion must not retrigger.
        size_t first = std::upper_bound(s.maxRelease.begin(),s.maxRelease.end(),time) - s.maxRelease.begin();
        for (size_t i=first; i<s.notes.size() && s.notes[i].start < time; ++i) {
            const auto& n = s.notes[i];
            if (n.release > time && !s.parts[n.part].drums() && rack->mix.parts[n.part].program != 128)
                playNote(int(i),true);
        }
    }

    void setLoop(Loop value) {
        loop = value.enabled && value.a>=0 && value.b<=duration() && value.b-value.a>=.15 ? value : Loop{};
        if (loop.enabled && state.playing && (state.position < loop.a || state.position >= loop.b)) seek(loop.a);
    }

    void setPractice(bool value) {
        practice = value;
        resetPractice();
        advance(0);
    }

    void seek(double pos) {
        if (!std::isfinite(pos)) pos=0;
        if (loop.enabled && state.playing && (pos<loop.a || pos>=loop.b)) pos=loop.a;
        jump(std::clamp(pos,0.,duration()));
        advance(0);
    }

    void play() {
        if (!timeline || state.playing) return;
        state.playing = true;
        seek(state.position>=duration()-.001 ? 0 : state.position);
    }

    void pause() {
        state.playing = false;
        silence();
    }

    bool wait(double time, double end) {
        if (!practice || nextGroup >= rack->groups.size()) return false;
        const auto& g = rack->groups[nextGroup];
        if (g.time>time+1e-9 || g.time>=end) return false;
        ++nextGroup;
        state.position = g.time;
        state.waiting = g.keys;
        dispatch(g.time,false);
        return true;
    }

    void advance(int frames) {
        if (!state.playing || state.waiting.any()) return;
        double t = state.position + frames*speed/rate;
        double end = loop.enabled ? loop.b : duration();
        if (wait(t,end)) return;
        if (t >= end-1e-9) {
            if (!loop.enabled) {
                state.position = end;
                pause();
                return;
            }
            t = loop.a + (practice ? 0 : std::max(0.,t-end));
            jump(t);
            if (wait(t,end)) return;
        }
        state.position = t;
        dispatch(t+1e-10);
    }

    void key(int pitch, int velocity, int part) {
        if (!rack || pitch<0 || pitch>127) return;
        int previous = live[pitch];
        if (previous>=0) {
            tsf_channel_note_off(rack->parts[previous].font,2*previous+1,pitch);
            live[pitch] = -1;
        }
        state.pressed.set(pitch,velocity>0);
        if (velocity<=0) return;
        if (state.playing && state.waiting.test(pitch)) {
            state.waiting.reset(pitch);
            advance(0);
        } else if (part>=0 && part<int(rack->parts.size())) {
            live[pitch] = part;
            tsf_channel_note_on(rack->parts[part].font,2*part+1,pitch,std::min(velocity,127)/127.f);
        }
    }

    void clearKeys() {
        for (int i=0; i<128; ++i) if (live[i]>=0) key(i,0,-1);
        state.pressed.reset();
    }

    bool active() const {
        if (state.playing && state.waiting.none()) return true;
        if (rack) for (auto* f : rack->used) if (tsf_active_voice_count(f)>0) return true;
        return false;
    }

    // The sample count is the only clock. The same routine drives the offline
    // tests and waveOut. Event timing is quantized to <= 64 samples (1.45 ms).
    void render(int16_t* output, int frames) {
        while (frames>0) {
            const int n = std::min(frames,quantum);
            float samples[2*quantum] = {};
            if (rack) for (auto* f : rack->used) tsf_render_float(f,samples,n,1);
            for (int i=0; i<2*n; ++i) {
                float sample = samples[i]*volume;
                // Leave normal levels linear. Reserve the top 10% of PCM
                // headroom for smoothly limiting coincident, loud attacks.
                const float over = std::abs(sample)-.9f;
                if (over>0) sample = std::copysign(.9f + over/(1+10*over),sample);
                *output++ = std::isfinite(sample) ? int16_t(sample*32767) : 0;
            }
            advance(n);
            frames-=n;
        }
    }
};
} // namespace sound

struct Audio::Impl {
    std::mutex guard;
    sound::Renderer renderer;

#ifdef KEYFALL_WAVEOUT
    // WinMM owns each buffer from waveOutWrite until WHDR_DONE or waveOutReset.
    // CALLBACK_EVENT never calls into our code from inside an audio driver.
    struct Buffer {
        WAVEHDR header{};
        int16_t pcm[sound::block*2]{};
        double position=0, step=0;
    };
    std::array<Buffer,3> ring{};
    size_t first=0, queued=0;
    using Clock = std::chrono::steady_clock;
    Clock::time_point started;
    HWAVEOUT device=nullptr;
    HANDLE event=nullptr;
    bool stopping=false;
    std::thread worker;

    explicit Impl(const fs::path& path) : renderer(path) {
        event = CreateEventW(nullptr,FALSE,FALSE,nullptr);
        if (!event) throw std::runtime_error("无法创建音频事件。");
        try {
            worker = std::thread([this]{ pump(); });
        } catch (...) {
            CloseHandle(event);
            throw;
        }
    }

    ~Impl() {
        {
            std::lock_guard lock(guard);
            stopping = true;
            wake();
        }
        worker.join();
        close();
        CloseHandle(event);
    }

    void open() {
        if (device) return;
        WAVEFORMATEX fmt{WAVE_FORMAT_PCM,2,sound::rate,sound::rate*4,4,16,0};
        HWAVEOUT out=nullptr;
        if (waveOutOpen(&out,WAVE_MAPPER,&fmt,reinterpret_cast<DWORD_PTR>(event),0,CALLBACK_EVENT) != MMSYSERR_NOERROR)
            throw std::runtime_error("无法打开音频输出，请检查 Windows 默认播放设备并重试。");
        device = out;
        for (auto& b : ring) {
            b.header = {};
            b.header.lpData = reinterpret_cast<LPSTR>(b.pcm);
            b.header.dwBufferLength = sizeof b.pcm;
            if (waveOutPrepareHeader(device,&b.header,sizeof(WAVEHDR)) != MMSYSERR_NOERROR) {
                close();
                throw std::runtime_error("无法准备音频缓冲区，请检查播放设备。");
            }
        }
    }

    void flush() {
        if (device && queued) waveOutReset(device);
        first = queued = 0;
    }

    void close() {
        if (!device) return;
        flush();
        for (auto& b : ring)
            if (b.header.dwFlags & WHDR_PREPARED) waveOutUnprepareHeader(device,&b.header,sizeof(WAVEHDR));
        waveOutClose(device);
        device = nullptr;
    }

    void wake() { SetEvent(event); }

    void pump() {
        SetThreadPriority(GetCurrentThread(),THREAD_PRIORITY_ABOVE_NORMAL);
        while (WaitForSingleObject(event,INFINITE)==WAIT_OBJECT_0) {
            std::lock_guard lock(guard);
            if (stopping) return;
            if (!device) continue;
            while (queued && (ring[first].header.dwFlags & WHDR_DONE)) {
                first = (first+1)%ring.size();
                --queued;
                started = Clock::now();
            }
            while (queued<ring.size() && renderer.active()) {
                auto& b = ring[(first+queued)%ring.size()];
                b.position = renderer.state.position;
                renderer.render(b.pcm,sound::block);
                b.step = renderer.state.position-b.position;
                if (waveOutWrite(device,&b.header,sizeof(WAVEHDR)) != MMSYSERR_NOERROR) {
                    renderer.pause();
                    close(); // Play retries the default device on the next request.
                    break;
                }
                if (!queued) started = Clock::now();
                ++queued;
            }
        }
    }

    Playback read() const {
        auto result = renderer.state;
        if (queued && result.playing && result.waiting.none()) {
            // The producer is up to three blocks ahead of the DAC. Interpolate
            // within the oldest unfinished block, never past its last frame.
            const auto& b = ring[first];
            double t = std::chrono::duration<double>(Clock::now()-started).count();
            result.position = b.position + std::max(0.,b.step)*std::clamp(t*sound::rate/sound::block,0.,1.);
        }
        return result;
    }
#else
    explicit Impl(const fs::path& path) : renderer(path) {}
    void open() {}
    void wake() {}
    void flush() {}
    Playback read() const { return renderer.state; }
#endif
};

Audio::Audio(const fs::path& banks) : p(std::make_unique<Impl>(banks)) {}
Audio::~Audio() = default;

void Audio::load(std::shared_ptr<const Score> score, const Mix& mix) {
    std::lock_guard lock(p->guard);
    p->renderer.load(std::move(score),mix);
    p->flush();
}

void Audio::setMix(const Mix& mix) {
    std::lock_guard lock(p->guard);
    p->renderer.setMix(mix);
    p->wake();
}

void Audio::setLoop(Loop loop) {
    std::lock_guard lock(p->guard);
    p->renderer.setLoop(loop);
    p->wake();
}

void Audio::setSpeed(double value) {
    std::lock_guard lock(p->guard);
    if (std::isfinite(value)) p->renderer.speed = std::clamp(value,.25,2.);
}

void Audio::setVolume(float value) {
    std::lock_guard lock(p->guard);
    if (std::isfinite(value)) p->renderer.volume = std::clamp(value,0.f,1.f);
}

void Audio::setPractice(bool enabled) {
    std::lock_guard lock(p->guard);
    p->renderer.setPractice(enabled);
    p->wake();
}

void Audio::play() {
    std::lock_guard lock(p->guard);
    if (!p->renderer.timeline || p->renderer.state.playing) return;
    p->open();
    p->renderer.play();
    p->wake();
}

void Audio::pause() {
    std::lock_guard lock(p->guard);
    p->renderer.state.position = p->read().position;
    p->renderer.pause();
    p->flush();
}

void Audio::seek(double pos) {
    std::lock_guard lock(p->guard);
    p->renderer.seek(pos);
    p->flush();
    p->wake();
}

void Audio::key(int pitch, int velocity, int part) {
    std::lock_guard lock(p->guard);
    if (velocity>0 && p->renderer.timeline) p->open();
    p->renderer.key(pitch,velocity,part);
    p->wake();
}

void Audio::clearKeys() {
    std::lock_guard lock(p->guard);
    p->renderer.clearKeys();
    p->wake();
}

Playback Audio::read() const {
    std::lock_guard lock(p->guard);
    return p->read();
}

} // namespace kf
