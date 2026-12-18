#pragma once
#include <array>
#include <bitset>
#include <string>
#include <vector>
#include <filesystem>
#include <memory>
#include <cstdint>

namespace kf {
namespace fs = std::filesystem;
using Keys = std::bitset<128>;
struct Part {
    int track=0, channel=0, program=0;
    std::wstring title;
    int count=0, low=0, high=0;
    double center=0;
    int color=0;
    bool drums() const { return program==128; }
    bool keyboard() const { return program>=0 && program<8; }
};
struct Note { double start=0,end=0,release=0; int pitch=0,velocity=0,part=0; };
struct Control { double time=0; int channel=0,kind=0,value=0; };
struct Beat { double time=0; int measure=0; bool downbeat=false; };
struct Tempo { double time=0, bpm=120; };
struct Score {
    std::wstring title;
    std::vector<Part> parts;
    std::vector<Note> notes;
    std::vector<Control> controls;
    std::vector<Beat> beats;
    std::vector<Tempo> tempos;
    double duration=0;
    int low=21, high=108;
    std::vector<int> keyboardParts; // ascending pitch
    std::vector<double> maxEnd, maxRelease; // prefix maxima per note
    double bpmAt(double time) const;
    bool split() const {return keyboardParts.size()==1;}
};
Score readMidi(const fs::path& file); // errors via std::runtime_error (UTF-8)
Score parseMidi(const std::vector<uint8_t>& data, const std::wstring& title);
struct PartMix { int program=0; bool mute=false,solo=false; float volume=1; };
struct Mix {
    std::vector<PartMix> parts;
    bool low=true, high=true;
    bool solos() const {for(auto &p:parts) if(p.solo) return true;return false;}
    bool audible(int i,bool solo) const {const auto &p=parts[i];return !p.mute && (!solo||p.solo) && p.volume>0;}
    bool includes(const Score& s,const Note& n,bool solo) const {
        return audible(n.part,solo) && (!s.split()||!s.parts[n.part].keyboard()||(n.pitch<60?low:high));
    }
    static Mix original(const Score& s) {Mix m;for(auto &p:s.parts)m.parts.push_back({p.program});return m;}
};
struct Playback {
    double position=0;
    bool playing=false;
    Keys pressed, waiting;
};
struct Loop { double a=0,b=0; bool enabled=false; };
}
