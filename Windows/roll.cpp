#include "visual.hpp"
#include <algorithm>
#include <cmath>

namespace kf {
namespace {
constexpr bool black(int key) {
    constexpr bool pattern[] = {false,true,false,true,false,false,true,false,true,false,true,false};
    return pattern[key % 12];
}

Color darken(Color color, float amount) { return blend(color, 0, amount); }
Color lighten(Color color, float amount) { return blend(color, 0xffffff, amount); }

bool bright(Color color) {
    const int r = (color >> 16) & 255, g = (color >> 8) & 255, b = color & 255;
    return r * 299 + g * 587 + b * 114 > 132000;
}

// Compute all coordinates in the same frame so resizing or moving the toolbar
// never shifts a note away from the click target below it.
struct Keyboard {
    int lo = 21, hi = 108, count = 0;
    float step, height, strike;
    std::array<int, 75> whites{};
    std::array<float, 128> x{};

    Keyboard(Rect box, const Score& s, const Visual& look) {
        const int low = std::clamp(s.low, 0, 127);
        const int high = std::clamp(s.high, low, 127);
        if (look.range == 1) {
            lo = std::max(0, low - 3);
            hi = std::min(127, high + 3);
            while (hi - lo < 35) {
                if (lo > 0) --lo;
                if (hi < 127) ++hi;
            }
        } else if (look.range == 2) {
            lo = 0;
            hi = 127;
        } else {
            lo = std::min(lo, low);
            hi = std::max(hi, high);
        }
        if (black(lo)) --lo;
        if (black(hi)) ++hi;
        for (int p = lo; p <= hi; ++p) {
            if (!black(p)) whites[count++] = p;
        }
        step = box.w / count;
        height = std::min(box.h * .40f, std::min(box.h * .26f, std::clamp(step * 5.85f, 82.f, 190.f))
                          * float(std::clamp(look.keyHeight, .6, 1.5)));
        strike = box.bottom() - height;
        int n = 0;
        for (int p = lo; p <= hi; ++p) {
            if (!black(p)) {
                x[p] = box.x + (n++ + .5f) * step;
            } else {
                const int pc = p % 12;
                const float offset = (pc == 1 || pc == 6) ? -.07f : (pc == 3 || pc == 10) ? .07f : 0;
                x[p] = box.x + (n + offset) * step;
            }
        }
    }

    Rect key(int pitch) const {
        const bool sharp = black(pitch);
        const float gap = std::min(step * .25f, std::clamp(step * .056f, 1.15f, 1.7f));
        const float width = sharp ? step * .63f : step - gap;
        const float pad = sharp ? 0.f : std::min(1.f, height * .1f);
        return {x[pitch] - width * .5f, strike + pad, width, sharp ? height * .625f : height - pad};
    }
};

struct Lights {
    Keys lit;
    std::array<Color, 128> color{};

    void press(int pitch, Color pigment) {
        lit.set(pitch);
        color[pitch] = pigment;
    }
};

struct BarLabel { int number; float y; };

void background(Canvas& c, Rect roll, const Keyboard& g, Color lanes) {
    c.gradient(roll, darken(lanes, .02f), lighten(lanes, .019f));
    const Color ink = bright(lanes) ? 0x141618 : 0xBFC3CA;
    for (int i = 0; i < g.count; ++i) {
        const int key = g.whites[i];
        if (key % 12 != 0 && key % 12 != 5) continue;
        const bool octave = key % 12 == 0;
        const float x = std::round(g.x[key] - g.step * .5f);
        c.fill({x - 1, roll.y, octave ? 2.f : 1.f, roll.h}, 0x141517, 0, .35f);
        c.fill({x, roll.y, octave ? 1.5f : 1.f, roll.h}, ink, 0, octave ? .22f : .092f);
    }
}

void grid(Canvas& c, Rect roll, const Score& s, Color ink, double now, double horizon,
          std::vector<BarLabel>& labels) {
    auto beat = std::lower_bound(s.beats.begin(), s.beats.end(), now,
        [](const Beat& b, double t) { return b.time < t; });
    float lastLine = roll.bottom() + 100, lastLabel = lastLine;
    for (; beat != s.beats.end() && beat->time <= now + horizon; ++beat) {
        const float y = std::round(roll.bottom() - float((beat->time - now) * roll.h / horizon));
        if (lastLine - y < (beat->downbeat ? 3 : 9)) continue;
        c.fill({roll.x, y, roll.w, beat->downbeat ? 1.25f : .6f}, ink, 0, beat->downbeat ? .16f : .061f);
        if (beat->downbeat && y < roll.bottom() - 9 && y > roll.y + 17 && lastLabel - y >= 18) {
            labels.push_back({beat->measure, y});
            lastLabel = y;
        }
        lastLine = y;
    }
}

void numberBars(Canvas& c, Rect roll, const std::vector<BarLabel>& labels) {
    for (const auto& bar : labels) {
        const auto text = std::to_wstring(bar.number);
        Rect r{roll.x + 5, bar.y - 20, float(text.size()) * 9.2f + 2, 19};
        // Thin outline keeps the number legible even on top of a passing note.
        for (float d : {-1.f, 1.f}) {
            c.text({r.x + d, r.y, r.w, r.h}, text, 14, 0x18181A, Align::center, true);
            c.text({r.x, r.y + d, r.w, r.h}, text, 14, 0x18181A, Align::center, true);
        }
        c.text(r, text, 14, 0xC5C6C9, Align::center, true);
    }
}

void notes(Canvas& c, Rect roll, const Keyboard& g, const Score& s, const Mix& mix, double now,
           double horizon, const Visual& look, Lights& lights) {
    if (mix.parts.size() != s.parts.size() || s.notes.empty()) return;
    // Search prefix maxima of key-up times. Pedal tails sound past key-up but
    // must not lengthen the displayed bar or obscure a later repeated note.
    size_t start = 0;
    if (s.maxEnd.size() == s.notes.size()) {
        start = size_t(std::upper_bound(s.maxEnd.begin(), s.maxEnd.end(), now) - s.maxEnd.begin());
    }
    const auto finish = std::upper_bound(s.notes.begin() + start, s.notes.end(), now + horizon,
        [](double t, const Note& n) { return t < n.start; });
    const auto visible = finish - (s.notes.begin() + start);
    const bool solo = mix.solos();
    const double scale = roll.h / horizon;
    std::array<float, 128> previousTop;
    previousTop.fill(g.strike + 64);
    // Draw the accidentals over the naturals, matching the raised piano keys.
    for (bool sharp : {false, true}) {
        const float width = std::max(3.f, g.step * (sharp ? .64f : .99f) * float(look.noteWidth));
        const float rounding = width * float(look.rounding);
        for (auto it = s.notes.begin() + start; it != finish; ++it) {
            const Note& n = *it;
            if (n.end <= now || n.pitch < g.lo || n.pitch > g.hi || black(n.pitch) != sharp ||
                size_t(n.part) >= s.parts.size() || !mix.includes(s, n, solo)) continue;
            const auto& part = s.parts[n.part];
            const int index = s.split() && part.keyboard() ? (n.pitch < 60 ? 0 : 1) : part.color;
            const Color color = look.color(index);
            const bool playing = n.start <= now + .0001;
            if (playing) lights.press(n.pitch, color);
            const float x = g.x[n.pitch];
            // Bound off-screen coordinates for notes that span thousands of beats.
            const float bottom = std::min(g.strike + rounding + 4, g.strike - float((n.start - now) * scale));
            const float top = std::max(roll.y - rounding - 4,
                std::min(bottom - 3.2f, g.strike - float((n.end - now) * scale) + .5f));
            const Rect r{x - width / 2, top, width, bottom - top};
            const float radius = std::min(rounding, r.h * .5f);
            const Color paint = sharp ? darken(color, .28f) : color;
            if (visible >= 1200) {
                // In extremely dense files, skip pixel-equivalent overlaps in
                // the same lane. The active key above still follows the score.
                if (previousTop[n.pitch] - top < .75f) continue;
                previousTop[n.pitch] = top;
                c.fill(r, paint, radius);
            } else {
                if (r.h > 5)
                    c.fill({r.x - 1, r.y, r.w + 2, r.h + 1.5f}, 0x0C0D0E, radius + 1, .54f);
                const Color edge = darken(paint, .40f);
                const Color end = lighten(paint, .055f);
                c.gradient(r, darken(paint, .02f), end, radius);
                c.stroke(r, edge, .8f, radius, .80f);
                if (r.w > 5 && r.h > 5)
                    c.stroke(r.inset(1.05f, 1.05f), 0xFFFFFF, .85f, std::max(0.f, radius - 1), .16f);
            }
            if (look.names && r.w >= 10 && r.h >= 14) {
                const float size = std::clamp(r.w * (sharp ? .54f : .58f), 7.5f, 12.f);
                const float y = std::min(bottom, g.strike) - size * .85f;
                if (y > std::max(top + size * .55f, roll.y + 5))
                    c.text({r.x, y - size, r.w, size * 2}, noteName(n.pitch, false), size,
                           bright(paint) ? 0x10212C : 0xFFFFFF, Align::center, true);
            }
        }
    }
}

// Approximate the soft point of light from the Metal version with small
// nested translucent brushes. Both keyboard and note use the same origin.
void lightSpill(Canvas& c, const Keyboard& g, const Lights& lights, float glow) {
    for (int p = g.lo; p <= g.hi; ++p) {
        if (!lights.lit[p]) continue;
        const Color color = lights.color[p];
        const float w = g.step * (black(p) ? .61f : .95f);
        if (glow > 0) {
            for (int i = 20; i >= 1; --i) {
                const float factor = float(i) / 20;
                c.circle(g.x[p], g.strike, g.step * 1.7f * factor, color,
                         .076f * (1 - factor * .95f) * glow);
            }
        }
        c.fill({g.x[p] - w / 2, g.strike - 4, w, 4}, color);
    }
}

void lightCore(Canvas& c, const Keyboard& g, const Lights& lights, float glow) {
    if (glow <= 0) return;
    for (int p = g.lo; p <= g.hi; ++p) {
        if (!lights.lit[p]) continue;
        const float w = g.step * (black(p) ? .64f : 1.f) * (.5f + .5f * glow);
        const Color color = lighten(lights.color[p], .45f);
        for (int i = 7; i >= 1; --i) {
            const float d = w * i / 7;
            c.fill({g.x[p] - d, g.strike - d * .39f, d * 2, d * .78f}, color, d * .39f,
                   .025f * (8 - i) * glow);
            c.fill({g.x[p] - d * .75f, g.strike - .5f * i, d * 1.5f, float(i)},
                   0xFFFFFF, .5f * i, .033f * (8 - i) * glow);
        }
        c.fill({g.x[p] - w * .79f, g.strike - .8f, w * 1.58f, 1.6f},
                lighten(color, .8f), .8f, std::min(1.f, glow));
    }
}

void keyboard(Canvas& c, Rect box, const Keyboard& g, const Lights& l, const Keys& waiting, const Visual& look) {
    c.fill({box.x, g.strike, box.w, g.height}, 0x100F0F);
    const float radius = std::min(3.f, g.step / 8);
    for (int i = 0; i < g.count; ++i) {
        const int p = g.whites[i];
        const auto r = g.key(p);
        const Color top = l.lit[p] ? lighten(l.color[p], .12f) : 0xEFECE1;
        const Color bottom = l.lit[p] ? l.color[p] : 0xFFFDF3;
        c.gradient(r, top, bottom, radius);
        if (r.h >= 10 && r.w >= 3) {
            c.stroke(r.inset(.45f, .45f), 0x000000, .9f, radius, .11f);
            c.fill({r.x, r.bottom() - 4, r.w, 4}, 0x000000, std::min(radius, 2.f), .16f);
            c.fill({r.x + 1, r.bottom() - 5, r.w - 2, 1}, 0xFFFFFF, .5f, .44f);
        }
        if (look.showOctaves && p % 12 == 0 && g.step > 10 && r.h > 42) {
            const auto ink = !bright(bottom) ? 0xFFFFFF : p == 60 ? 0x202B3A : 0x62615F;
            // Shift the label clear of practice dots on short keyboards.
            const float y = waiting[p] ? r.bottom() - 11 : r.bottom() - 15;
            c.text({r.x - 1, y - 9, r.w + 2, 18}, noteName(p), std::min(11.f, g.step * .47f), ink,
                   Align::center, true);
            if (p == 60 && !waiting[p]) c.circle(g.x[p], r.bottom() - 26, 1.7f, ink);
        }
    }

    // Fallboard shadow shared by the white keys.
    const float unit = g.height * .025f;
    for (int i = 0; i < 10; ++i) {
        c.fill({box.x, g.strike + unit * i, box.w, unit}, 0, 0, .15f * std::exp(-.33f * i));
    }
    for (int p = g.lo; p <= g.hi; ++p) {
        if (!black(p)) continue;
        const auto r = g.key(p);
        const float corner = std::min(2.4f, g.step / 10);
        const Color top = l.lit[p] ? darken(l.color[p], .41f) : 0x080809;
        const Color base = l.lit[p] ? l.color[p] : 0x242427;
        c.fill({r.x - 2.8f, r.y, r.w + 5.6f, r.h + 4}, 0x17130F, 3.6f, .095f);
        c.fill({r.x - 1.4f, r.y, r.w + 2.8f, r.h + 2}, 0x14100D, 2.4f, .32f);
        c.fill(r, darken(base, .54f), corner);
        const float side = std::min(1.25f, r.w * .15f), front = std::min(5.5f, r.h * .15f);
        const Rect face{r.x + side, r.y, r.w - 2 * side, r.h - front};
        c.gradient(face, top, base, corner * .6f);
        if (face.w > 1 && face.h > 2) {
            c.stroke(face.inset(.4f, .4f), 0xFFFFFF, .8f, corner * .6f, .07f);
            c.fill({face.x, face.bottom() - 1, face.w, 1}, 0xFFFFFF, .5f, .17f);
        }
    }
    for (int p = g.lo; p <= g.hi; ++p) {
        if (!waiting[p]) continue;
        const auto r = g.key(p);
        const float d = std::min({23.f, r.w * .68f, r.h * .25f});
        const float offset = std::max(r.h * .22f, (black(p) ? 3.f : 19.f) + d / 2);
        const float y = r.bottom() - std::min(offset, r.h * .5f);
        c.circle(r.cx(), y, d / 2 + 1, darken(l.color[p], .48f));
        c.circle(r.cx(), y, d / 2, l.color[p]);
    }
}
} // namespace

std::wstring noteName(int pitch, bool octave) {
    static constexpr const wchar_t* names[] = {L"C", L"C♯", L"D", L"D♯", L"E", L"F",
                                              L"F♯", L"G", L"G♯", L"A", L"A♯", L"B"};
    if (pitch < 0 || pitch > 127) return {};
    std::wstring name = names[pitch % 12];
    if (octave) name += std::to_wstring(pitch / 12 - 1);
    return name;
}

float strikeY(Rect b, const Score& s, const Visual& v) {
    return Keyboard(b, s, v).strike;
}

int hitKey(Rect b, const Score& s, const Visual& v, float x, float y) {
    if (!b.contains(x, y)) return -1;
    const Keyboard g(b, s, v);
    if (y < g.strike) return -1;
    if (y < g.strike + g.height * .625f) {
        for (int p = g.lo; p <= g.hi; ++p)
            if (black(p) && g.key(p).contains(x, y)) return p;
    }
    const int index = std::clamp(int((x - b.x) / g.step), 0, g.count - 1);
    return g.whites[index];
}

void drawRoll(Canvas& c, Rect b, const Score& s, const Mix& mix, const Playback& state,
              const Visual& look, int /*selectedPart*/) {
    if (b.w < 1.f || b.h < 1.f) return;
    const Keyboard g(b, s, look);
    const Rect roll{b.x, b.y, b.w, g.strike - b.y};
    const double horizon = std::clamp(look.horizon, 1.5, 12.);
    const Color ink = bright(look.skin.lanes) ? 0x141618 : 0xBFC3CA;
    const float glow = float(std::clamp(look.glow, 0., 1.6));
    Lights l;
    c.clip(b);
    c.clip(roll);
    background(c, roll, g, look.skin.lanes);
    std::vector<BarLabel> labels;
    if (look.measures) grid(c, roll, s, ink, state.position, horizon, labels);
    notes(c, roll, g, s, mix, state.position, horizon, look, l);
    numberBars(c, roll, labels);
    for (int p = g.lo; p <= g.hi; ++p) {
        if (state.pressed[p] && !l.lit[p]) l.press(p, 0xFFD476);
        if (state.waiting[p]) {
            if (!l.lit[p]) l.color[p] = 0xFFBB65;
            l.lit.reset(p);
        }
    }
    for (int i = 0; i < 12; ++i)
        c.fill({b.x, b.y + i * 2.f, b.w, 2}, 0x0D0D0E, 0, .4f * (12 - i) / 12);
    const Color felt = look.skin.felt;
    c.gradient({b.x, g.strike - 4, b.w, 4}, darken(felt, .33f), felt);
    c.fill({b.x, g.strike - 4, b.w, .65f}, lighten(felt, .3f), 0, .57f);
    lightSpill(c, g, l, glow);
    c.pop();
    keyboard(c, b, g, l, state.waiting, look);
    lightCore(c, g, l, glow);
    c.pop();
}

} // namespace kf
