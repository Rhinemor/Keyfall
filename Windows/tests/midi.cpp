#include "../model.hpp"

#include <algorithm>
#include <cmath>
#include <iostream>
#include <stdexcept>

namespace {
using namespace kf;
using Bytes = std::vector<uint8_t>;

void check(bool valid, const char* message) {
    if (!valid) throw std::logic_error(message);
}

Bytes midi(const std::vector<Bytes>& tracks, uint16_t division = 96) {
    Bytes data{'M','T','h','d',0,0,0,6,0,uint8_t(tracks.size()>1),0,uint8_t(tracks.size()),
               uint8_t(division>>8),uint8_t(division)};
    for (auto& t : tracks) {
        data.insert(data.end(), {'M','T','r','k',0,0,uint8_t(t.size()>>8),uint8_t(t.size())});
        data.insert(data.end(), t.begin(), t.end());
    }
    return data;
}

void invalid(const Bytes& data) {
    try { parseMidi(data, L"invalid"); }
    catch (const std::runtime_error& e) {
        check(*e.what(), "missing error description");
        return;
    }
    throw std::logic_error("accepted invalid MIDI file");
}

void validate(const Score& s) {
    check(!s.title.empty() && !s.notes.empty() && !s.parts.empty(), "empty score");
    check(!s.tempos.empty() && s.tempos.front().time == 0, "missing initial tempo");
    check(!s.beats.empty() && s.beats.front().downbeat, "missing initial beat");
    check(s.maxEnd.size() == s.notes.size() && s.maxRelease.size() == s.notes.size(), "seek index size");
    double start = 0, end = 0, release = 0;
    std::vector<int> counts(s.parts.size());
    for (size_t i = 0; i < s.notes.size(); ++i) {
        auto& n = s.notes[i];
        check(n.start >= start && n.end > n.start && n.release >= n.end && n.release < s.duration, "note time");
        check(n.pitch >= s.low && n.pitch <= s.high && n.velocity > 0 && n.velocity < 128, "note range");
        check(size_t(n.part) < counts.size(), "part reference");
        ++counts[n.part];
        start = n.start;
        end = std::max(end, n.end);
        release = std::max(release, n.release);
        check(s.maxEnd[i] == end && s.maxRelease[i] == release, "seek index values");
    }
    for (size_t i = 0; i < counts.size(); ++i) {
        const auto& p = s.parts[i];
        check(p.count == counts[i] && p.center >= p.low && p.center <= p.high, "part statistics");
        check(p.drums() == (p.channel == 9), "drum channel");
    }
    for (size_t i = 1; i < s.beats.size(); ++i)
        check(s.beats[i].time > s.beats[i-1].time, "beat order");
}

void testParser() {
    // Same multi-track fixture as Tests/CoreChecks.swift on macOS.
    const Bytes tempo{0,255,81,3,7,161,32,0,255,88,4,3,2,24,8,
                      96,255,81,3,15,66,64,96,255,47,0};
    const Bytes treble{0,0xc0,0,0,0xb0,7,255,0,11,100,0,64,127,
                       0,0x90,60,90,48,60,0,48,60,98,48,60,0,48,0xb0,64,0,
                       0,0xc0,73,0,0x90,72,100,96,0x80,72,0,0,255,47,0};
    const Bytes kit{0,0x99,36,99,20,36,0,0,255,47,0};
    const Bytes sfx{0,0xc3,125,0,0x93,46,99,80,46,0,0,255,47,0};
    auto data = midi({tempo, treble, kit, sfx});
    auto s = parseMidi(data, L"测试");
    validate(s);
    check(s.parts.size()==3 && s.parts[0].program==0 && s.parts[1].drums() &&
          s.parts[2].program==73 && s.split(), "program changes, drums and effects");
    check(s.notes.size()==4 && s.notes[0].end==0.25 && s.notes[0].release==1.5, "pedal");
    check(s.notes[2].start==0.5 && s.notes[2].end==1 && s.notes[3].end==2.5, "tempo map");
    check(s.bpmAt(-1)==120 && s.bpmAt(0.499)==120 && s.bpmAt(0.5)==60, "tempo lookup");
    check(s.beats.size()>3 && s.beats[3].time==2.5 && s.beats[3].downbeat && s.beats[3].measure==2, "meter");
    check(s.controls.size()==2 && s.controls[0].value==127 && s.controls[1].kind==11, "volume and expression");

    auto smpte = parseMidi(midi({kit}, 0xe728), L"SMPTE");
    check(std::abs(smpte.notes[0].end - 0.02)<1e-8, "SMPTE time");
    auto drop = parseMidi(midi({{0,0x90,61,90,0x8b,0x5c,61,0}}, 0xe332), L"drop frame");
    check(std::abs(drop.notes[0].end - 1.001)<1e-8, "29.97 fps");
    Bytes riff{'R','I','F','F',uint8_t(22+data.size()),0,0,0,'R','M','I','D',
               'J','U','N','K',1,0,0,0,9,0,'d','a','t','a',uint8_t(data.size()),0,0,0};
    riff.insert(riff.end(), data.begin(), data.end());
    check(parseMidi(riff,L"RMID").notes.size()==4, "RIFF padding");
    riff[4] = 0xff;
    invalid(riff);

    auto hands = parseMidi(midi({{0,255,3,5,0,0xe7,0x90,0xb4,9,0,0x90,72,90,48,72,0},
                                 {0,0xf0,2,0,0xf7,0,0x91,42,90}}), L"双手");
    validate(hands);
    check(hands.parts[0].title==L"琴" && hands.title==L"双手", "UTF-8 metadata");
    check(hands.keyboardParts==std::vector<int>{1,0} && hands.parts[1].color==0 &&
          hands.parts[0].color==1 && !hands.split(), "hand order and colors");
    check(hands.notes[1].end==0.25, "missing note-off");

    auto repeat = parseMidi(midi({{0,0xe0,5,65,0,0xb0,64,90,0,0x90,60,50,24,60,70,
                                   24,60,0,24,0xb0,123,0,24,121,0,
                                   0,64,127,0,0x90,64,80,24,0xb0,120,0}}), L"overlap");
    validate(repeat);
    check(repeat.notes.size()==3 && repeat.notes[0].end==0.25 && repeat.notes[1].end==0.375, "FIFO note off");
    check(repeat.notes[0].release==0.5 && repeat.notes[1].release==0.5 &&
          repeat.notes[2].release==0.625, "CC 120, 121 and 123");
    check(repeat.controls.size()==2 && repeat.controls[0].kind==128 &&
          repeat.controls[0].value==65*128+5 && repeat.controls[1].kind==121, "pitch bend and reset");
    auto fx = parseMidi(midi({{0,0xc0,96,0,0x90,60,10,0,0xc0,0,0,0x90,60,90,24,60,0,24,60,0}}), L"fx");
    check(fx.notes.size()==1 && fx.notes[0].end==0.25, "filtered FX note-off pairing");

    for (size_t n = 0; n < data.size(); ++n) invalid(Bytes(data.begin(), data.begin()+n));
    data[9] = 2;
    invalid(data);
    invalid(midi({kit},0));
    invalid(midi({kit},0xe700));
    invalid(midi({kit},0xfa28));
    invalid(midi({sfx}));
    invalid(midi({{0,0x90,60,150}}));
    invalid(midi({{0,60,90}}));
    invalid(midi({{0,0x90,60,90,0,255,3,8,1}}));
    invalid(midi({{0,0x90,60,90,0x81,0x80,0x80,0x80,0,60,0}}));
    invalid(midi({{0,0x90,60,90,0xff,0xff,0xff,0x7f,60,0}}));
}
} // namespace

#ifdef _WIN32
int wmain(int argc, wchar_t** argv) {
#else
int main(int argc, char** argv) {
#endif
    int i = 0;
    try {
        testParser();
        size_t notes = 0;
        for (i = 1; i < argc; ++i) {
            const auto s = kf::readMidi(argv[i]);
            validate(s);
            notes += s.notes.size();
        }
        std::cout << "MIDI parser tests passed. Additional files " << argc-1 << ", notes " << notes << '\n';
        return 0;
    } catch (const std::exception& e) {
        std::cerr << "MIDI check failed at argument " << i << " (" << e.what() << ")\n";
        return 1;
    }
}
