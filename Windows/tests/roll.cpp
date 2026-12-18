#include "../visual.hpp"
#include <algorithm>
#include <cassert>
#include <cmath>
#include <iostream>

using namespace kf;

namespace {
constexpr Rect box{37, 85, 1280, 740};

struct Face { Rect r; Color color; };
struct Recorder final : Canvas {
    int depth = 0, calls = 0;
    Rect roll;
    std::vector<Face> keys, bars, dots;
    std::vector<std::wstring> labels;

    void validate(Rect r, float radius = 0, float alpha = 1) {
        ++calls;
        assert(depth > 0 && std::isfinite(r.x) && std::isfinite(r.y) && r.w > 0 && r.h > 0);
        assert(std::isfinite(r.right()) && std::isfinite(r.bottom()));
        assert(radius >= 0 && alpha >= 0 && alpha <= 1);
    }
    void clip(Rect r) override {
        ++depth;
        validate(r);
        if (depth == 2) roll = r;
    }
    void pop() override { assert(depth > 0); --depth; }
    void fill(Rect r, Color, float radius, float alpha) override { validate(r, radius, alpha); }
    void stroke(Rect r, Color, float, float radius, float alpha) override { validate(r, radius, alpha); }
    void line(float, float, float, float, Color, float, float) override { ++calls; }
    void circle(float x, float y, float radius, Color c, float alpha) override {
        Rect r{x - radius, y - radius, radius * 2, radius * 2};
        validate(r, radius, alpha);
        if (depth == 1) dots.push_back({r, c});
    }
    void gradient(Rect r, Color, Color end, float radius, float alpha, bool) override {
        validate(r, radius, alpha);
        if (depth == 1) keys.push_back({r, end});
        else if (r.w < roll.w) bars.push_back({r, end});
    }
    void text(Rect r, const std::wstring& label, float, Color, Align, bool) override {
        validate(r);
        labels.push_back(label);
    }
    bool has(const std::wstring& label) const {
        return std::find(labels.begin(), labels.end(), label) != labels.end();
    }
};

Recorder frame(const Score& s, const Mix& m, const Playback& p, const Visual& v, Rect bounds = box) {
    Recorder r;
    drawRoll(r, bounds, s, m, p, v, 0);
    assert(r.depth == 0);
    std::sort(r.keys.begin(), r.keys.end(), [](const Face& a, const Face& b){ return a.r.cx() < b.r.cx(); });
    return r;
}

void geometry() {
    struct Range { int mode, low, high, first, last; };
    for (Range range : {Range{0, 48, 71, 21, 108}, {0, 1, 126, 0, 127}, {2, 60, 60, 0, 127},
                        {1, 0, 0, 0, 35}, {1, 127, 127, 91, 127}, {1, 60, 60, 41, 79}}) {
        Score s;
        s.low = range.low;
        s.high = range.high;
        Visual v;
        v.range = range.mode;
        for (double scale : {.6, 1., 1.5}) {
            v.keyHeight = scale;
            auto f = frame(s, {}, {}, v);
            assert(int(f.keys.size()) == range.last - range.first + 1);
            for (int p = range.first; p <= range.last; ++p) {
                auto k = f.keys[p - range.first];
                assert(hitKey(box, s, v, k.r.cx(), k.r.cy()) == p);
                int lower = hitKey(box, s, v, k.r.cx(), box.bottom() - 1);
                if (k.color == 0x242427) assert(std::abs(lower - p) == 1);
                else assert(lower == p);
            }
            assert(hitKey(box, s, v, box.x, f.roll.bottom()) == range.first);
            assert(hitKey(box, s, v, box.x, f.roll.bottom() - .1f) == -1);
            assert(hitKey(box, s, v, box.x - .1f, box.bottom() - 1) == -1);
            assert(hitKey(box, s, v, box.right(), box.bottom() - 1) == -1);
            assert(hitKey(box, s, v, box.x, box.bottom()) == -1);
        }
    }
    assert(frame({}, {}, {}, {}, {}).calls == 0);
    assert(frame({}, {}, {}, {}, {0, 0, 1, 1}).keys.size() == 88);
}

void playback() {
    Score s;
    s.parts.resize(2);
    s.keyboardParts = {0};
    s.parts[1].program = 40;
    s.parts[1].color = 4;
    s.notes = {{0, 1, 9, 48, 100, 0}, {0, 2, 2, 59, 100, 0}, {1, 3, 3, 60, 100, 0},
               {2, 4, 4, 61, 100, 1}, {7.1, 8, 8, 64, 100, 1}};
    s.maxEnd = {1, 2, 3, 4, 8};
    s.beats = {{0, 1, true}, {2, 2, true}, {4, 3, true}, {8, 4, true}};
    auto m = Mix::original(s);
    Playback p;
    p.position = 1;
    Visual v;
    v.names = true;
    v.skin.left = 0x7799BB;
    v.skin.right = 0x334422;
    v.skin.harmony = 2;

    auto f = frame(s, m, p, v);
    assert(f.bars.size() == 3 && f.has(L"C♯") && f.has(L"C") && f.has(L"C4"));
    assert(f.has(L"2") && f.has(L"3") && !f.has(L"4"));
    assert(f.keys[48 - 21].color == 0xFFFDF3); // pedal tail only
    assert(f.keys[59 - 21].color == v.skin.left && f.keys[60 - 21].color == v.skin.right);
    assert(f.keys[61 - 21].color == 0x242427);
    for (size_t i = 0; i < f.bars.size(); ++i)
        assert(std::abs(f.bars[i].r.cx() - f.keys[59 - 21 + i].r.cx()) < .01f);
    assert(std::abs(f.bars[1].r.bottom() - f.roll.bottom()) < .01f);

    v.showOctaves = v.names = v.measures = false;
    v.glow = 0;
    p.waiting.set(60);
    p.pressed.set(63);
    f = frame(s, m, p, v);
    assert(f.labels.empty() && f.keys[60 - 21].color == 0xFFFDF3 && f.keys[63 - 21].color == 0xFFD476);
    assert(f.dots.size() == 2 && f.dots.back().color == v.skin.right);
    auto dot = f.dots.back().r;
    assert(hitKey(box, s, v, dot.cx(), dot.cy()) == 60);

    m.low = false;
    assert(frame(s, m, p, v).bars.size() == 2);
    m.high = false;
    assert(frame(s, m, p, v).bars.size() == 1);
    m.parts[1].mute = true;
    assert(frame(s, m, p, v).bars.empty());
    m = Mix::original(s);
    m.parts[1].solo = true;
    p.position = 2;
    f = frame(s, m, p, v);
    assert(f.bars.size() == 1 && f.keys[61 - 21].color == v.color(4));
    m.parts[1].volume = 0;
    assert(frame(s, m, p, v).bars.empty());
    assert(frame(s, {}, p, v).bars.empty());
}

void dense() {
    Score s;
    s.parts.resize(1);
    s.notes.assign(100000, Note{0, 1e6, 1e6, 60, 90, 0});
    s.maxEnd.assign(s.notes.size(), 1e6);
    Playback p;
    p.position = 5e5;
    Visual v;
    v.glow = 1.6;
    auto f = frame(s, Mix::original(s), p, v);
    assert(f.calls < 1000 && f.keys[60 - 21].color == v.skin.left);
    p.position = 1e6;
    assert(frame(s, Mix::original(s), p, v).keys[60 - 21].color == 0xFFFDF3);
}
}

int main() {
    assert(noteName(-1).empty() && noteName(128).empty());
    assert(noteName(0) == L"C-1" && noteName(61) == L"C♯4" && noteName(127) == L"G9");
    geometry();
    playback();
    dense();
    std::cout << "Roll rendering and hit tests passed.\n";
}
