#include "ui.hpp"

namespace kf {
namespace {
constexpr Color primary = 0xF5F7F9, secondary = 0xBEC4CA;

Color contrast(Color rgb) {
    return ((rgb >> 16) & 255) * 24 + ((rgb >> 8) & 255) * 65 + (rgb & 255) * 11 > 13260
        ? 0x0F1519 : 0xFFFFFF;
}

std::wstring colorCode(Color rgb) {
    std::wstring code = L"#000000";
    for (int i = 6; i > 0; --i, rgb >>= 4) code[i] = L"0123456789ABCDEF"[rgb & 15];
    return code;
}

bool sameStyle(const Skin& a, const Skin& b) {
    for (auto channel : colors)
        if (a.*channel != b.*channel) return false;
    return a.harmony == b.harmony;
}

Rect cell(Rect row, int i, int count) {
    const float step = (row.w + 6) / count;
    return {row.x + step * i, row.y, step - 6, row.h};
}

struct Shortcut { const wchar_t* name; const wchar_t* keys; };
constexpr Shortcut guide[] = {
    {L"播放与曲目", nullptr},
    {L"打开 MIDI 或拖入窗口", L"Ctrl + O"}, {L"曲库与左右手练习", L"Ctrl + B"},
    {L"播放或暂停", L"空格"}, {L"回到开头", L"0"},
    {L"跳转 10 秒", L"←  /  →"}, {L"跳转 1 秒", L"Shift + ←  /  →"},
    {L"减速或加速", L"−  /  +"}, {L"恢复原速", L"1"}, {L"音量与静音", L"↑  ↓  /  M"},
    {L"循环与练习", nullptr},
    {L"选择 A–B 区间", L"Shift + 拖动进度条"},
    {L"标记起点与终点", L"[  /  ]"}, {L"循环开关", L"L"}, {L"清除循环区间", L"\\"},
    {L"跟随琴键圆点弹奏", L"W"}, {L"选择 MIDI 键盘", L"设置 → 显示与练习"},
    {L"音轨与乐器", nullptr},
    {L"选择乐器", L"Ctrl + I"}, {L"逐轨静音、独奏与换乐器", L"Ctrl + T"},
    {L"显示与外观", nullptr},
    {L"显示音名", L"N"}, {L"专注模式", L"F"}, {L"切换全屏", L"F11"},
    {L"自定义配色和工具栏", L"Ctrl + ,"}, {L"关闭面板或返回", L"Esc"}
};
}

void UI::sidebar(Canvas& c, Rect r) {
    if (panel == Panel::none || r.w < 150 || r.h < 150) return;
    const auto& v = prefs.visual;
    const Color accent = v.skin.accent, ink = contrast(accent);
    const float tint = v.skin.lanes == 0x303133 ? 0 : .28f;
    const Color surface = blend(0x27292C, v.skin.lanes, tint * .68f);
    const Color raised = blend(0x3D4044, v.skin.lanes, tint);
    const float x = r.x + 12, w = r.w - 24, top = r.y + 48, bottom = r.bottom() - 44;
    const int count = score ? int(std::min(score->parts.size(), mix.parts.size())) : 0;
    const bool single = edit >= 0 && edit < count;
    int program = -1;
    bool original = true;
    std::wstring title, detail;
    if (panel == Panel::mixer) {
        title = L"音轨与乐器";
        detail = std::to_wstring(count) + L" 个声部";
    } else if (panel == Panel::voices) {
        const bool melody = score && std::any_of(score->parts.begin(), score->parts.end(),
                                                 [](const Part& p){ return !p.drums(); });
        title = single ? score->parts[edit].title : melody ? L"所有旋律声部" : L"所有声部";
        bool first = true;
        for (int i = 0; i < count; ++i) {
            const auto& part = score->parts[i];
            if (single ? i != edit : melody && part.drums()) continue;
            const int current = mix.parts[i].program;
            original &= current == part.program;
            if (first) program = current;
            else if (current != program) program = -1;
            first = false;
        }
        detail = L"内置 GM  ·  " + (program < 0 ? std::wstring(L"按声部配器") : instrument(program));
    } else if (panel == Panel::settings) {
        title = L"设置";
        detail = L"修改会自动保存";
    } else {
        title = L"操作指南";
        detail = L"播放和练习快捷键";
    }

    c.fill(r, surface);
    c.gradient({r.x, r.y, r.w, 48}, blend(accent, 0xFFFFFF, .085f), blend(accent, 0, .06f));
    c.fill({r.x, r.y, r.w, 1}, 0xFFFFFF, 0, .09f);
    c.fill({r.x, top - 1, r.w, 1}, 0, 0, .3f);
    c.fill({r.x, r.y, 1, r.h}, 0, 0, .35f);
    c.fill({r.x, bottom, r.w, 1}, 0xFFFFFF, 0, .11f);
    const bool reset = panel == Panel::settings || panel == Panel::mixer;
    const float textWidth = w - (reset ? 101 : 38);
    c.text({x + 3, r.y + 3, textWidth, 22}, title, 15, ink, Align::left, true);
    c.text({x + 3, r.y + 24, textWidth, 18}, detail, 11, ink, Align::left);
    if (reset) {
        const bool settings = panel == Panel::settings;
        Rect b{r.right() - 108, r.y + 8, 58, 32};
        c.fill(b, 0, 4, b.contains(mx, my) ? .23f : .12f);
        c.stroke(b, ink, 1, 4, .18f);
        c.text(b, settings ? L"还原" : L"重置", 14, ink, Align::center, true);
        bind(b, settings ? Cmd::resetLook : Cmd::resetMix, 0, settings ? L"恢复默认外观和工具栏" : L"重置全部音轨");
    }
    const Rect close{r.right() - 44, r.y, 44, 48};
    if (close.contains(mx, my)) c.fill(close.inset(6, 8), ink, 4, .13f);
    for (float d : {-4.5f, 4.5f})
        c.line(close.cx() - 4.5f, close.cy() - d, close.cx() + 4.5f, close.cy() + d, ink, 1.5f);
    bind(close, Cmd::close, 0, L"收起面板（Esc）");

    auto action = [&](int i, int total, Cmd cmd, const wchar_t* icon, const std::wstring& label) {
        const Rect b = cell({r.x + 6, bottom + 5, r.w - 12, 34}, i, total);
        if (b.contains(mx, my)) c.fill(b, raised, 5);
        const float left = b.cx() - (22 + 13.f * label.size()) * .5f;
        c.text({left, b.y, 16, b.h}, icon, 13, primary);
        c.text({left + 22, b.y, b.right() - left - 22, b.h}, label, 13, primary, Align::left, true);
        bind(b, cmd);
    };
    auto card = [&](Rect b, bool active) {
        const Color color = active ? accent : raised;
        c.fill(b, b.contains(mx, my) ? blend(color, 0xFFFFFF, .075f) : color, 5);
        c.stroke(b.inset(.5f, .5f), 0xFFFFFF, 1, 5, active ? .40f : .12f);
    };
    if (panel == Panel::mixer) {
        constexpr float step = 114;
        beginList(c, {r.x, top + 4, r.w, bottom - top - 8}, step * count);
        const int first = std::max(0, int(scroll / step));
        const int end = std::min(count, first + int((bottom - top) / step) + 2);
        for (int i = first; i < end; ++i) {
            const auto& part = score->parts[i];
            const auto& controls = mix.parts[i];
            const float y = top + 4 + step * i - scroll;
            const Rect row{r.x + 6, y, r.w - 12, step};
            const Rect name{x + 4, y, w - 76, 33};
            if (selected == i) {
                c.fill(row, accent, 5, .17f);
                c.fill({row.x, y + 5, 3, step - 10}, accent, 1.5f);
            } else if (name.contains(mx, my)) c.fill(row, raised, 5, .48f);
            else c.fill({x + 8, y + step - 1, w - 16, 1}, 0xFFFFFF, 0, .11f);
            c.circle(x + 13, name.cy(), 4, v.color(part.color));
            c.text({x + 24, y, w - 100, 33}, part.title, 13, primary, Align::left, true);
            bind(name, Cmd::track, i, L"选择试奏乐器  ·  " + part.title);
            tile(c, {x + w - 72, y + 4, 27, 25}, Cmd::trackMute, i, L"M", controls.mute, 12);
            tile(c, {x + w - 38, y + 4, 27, 25}, Cmd::trackSolo, i, L"S", controls.solo, 12);
            tile(c, {x + 9, y + 33, w - 18, 30}, Cmd::trackVoice, i, instrument(controls.program) + L"  ▾");
            slider(c, {x + 9, y + 66, w - 70, 23}, Cmd::trackLevel, i, controls.volume);
            c.text({x + w - 55, y + 66, 45, 23}, percent(controls.volume), 11, secondary, Align::right);
            const auto info = L"内置 GM    ·    通道 " + std::to_wstring(part.channel + 1)
                            + L"    ·    " + noteName(part.low) + L" – " + noteName(part.high);
            c.text({x + 9, y + 88, w - 18, 20}, info, 11, secondary, Align::left);
        }
        endList(c);
        c.text({x + 4, bottom, w - 8, 44}, L"点击轨名选择试奏乐器", 12, secondary, Align::left);
    } else if (panel == Panel::voices) {
        std::wstring restore = single ? L"自动配器  ·  " + instrument(score->parts[edit].program) : L"使用 MIDI 原始配器";
        tile(c, {x, top + 9, w, 31}, Cmd::restoreVoice, 0, restore, original);
        const float h = bottom - top - 54;
        const float familyStep = std::clamp(h / 15, 22.f, 34.f);
        const float voiceStep = std::clamp(h / 8, 40.f, 50.f);
        const float familyWidth = w * .31f;
        const int group = std::clamp(category, 0, 14), n = group == 14 ? 1 : 8;
        beginList(c, {r.x, top + 48, r.w, h + 4}, std::max(15 * familyStep, n * voiceStep));
        const float y = top + 48 - scroll;
        for (int i = 0; i < 15; ++i)
            tile(c, {x, y + i * familyStep, familyWidth, familyStep - 3}, Cmd::family, i,
                 groups[i], i == group, 12);
        for (int i = 0; i < n; ++i) {
            const int p = starts[group] + i;
            const bool active = p == program;
            const Color fg = active ? ink : primary;
            const Rect b{x + familyWidth + 9, y + i * voiceStep, w - familyWidth - 9, voiceStep - 4};
            card(b, active);
            c.text({b.x + 11, b.cy() - 18, b.w - 42, 20}, instrument(p), 13, fg, Align::left, true);
            const auto number = p == 128 ? L"通道 10" : L"GM " + std::to_wstring(1001 + p).substr(1);
            c.text({b.x + 11, b.cy(), b.w - 42, 17}, number, 11, active ? ink : secondary, Align::left);
            if (active) {
                c.line(b.right() - 22, b.cy(), b.right() - 18, b.cy() + 4, fg, 1.8f);
                c.line(b.right() - 18, b.cy() + 4, b.right() - 12, b.cy() - 5, fg, 1.8f);
            }
            bind(b, Cmd::voice, p, instrument(p) + L"  ·  " + number);
        }
        endList(c);
        action(0, 2, Cmd::license, L"\uE8D6", L"音色库许可");
        action(1, 2, Cmd::mixer, L"\uE9E9", L"音轨与乐器");
    } else if (panel == Panel::help) {
        float extent = 12;
        for (auto row : guide) extent += row.keys ? 23 : 32;
        beginList(c, {r.x, top, r.w, bottom - top}, extent);
        float y = top - scroll;
        for (auto row : guide) {
            const float h = row.keys ? 23 : 32;
            c.text({x, y, w * .56f, h}, row.name, 12.5f, secondary, Align::left, !row.keys);
            if (row.keys) c.text({x + w * .56f, y, w * .44f, h}, row.keys, 12.5f, primary, Align::right, true);
            y += h;
        }
        endList(c);
        action(0, 1, Cmd::settings, L"\uE713", L"打开设置");
    } else {
        constexpr const wchar_t* tabs[] = {L"显示与练习", L"外观", L"工具栏"};
        for (int i = 0; i < 3; ++i)
            tile(c, cell({x, top + 12, w, 32}, i, 3), Cmd::tab, i, tabs[i], i == tab, 12);
        const float start = top + 47;
        constexpr float extents[] = {443, 425, 377};
        beginList(c, {r.x, start, r.w, bottom - start}, extents[std::clamp(tab, 0, 2)]);
        float y = start - scroll;
        auto row = [&](float h = 32.f, float gap = 5.f) {
            const Rect result{x, y, w, h};
            y += h + gap;
            return result;
        };
        auto heading = [&](const std::wstring& label, const std::wstring& value = L"") {
            y += 5;
            const auto line = row(24, 3);
            c.text(line, label, 12.5f, secondary, Align::left);
            if (!value.empty()) c.text(line, value, 12.5f, primary, Align::right, true);
        };
        auto control = [&](const std::wstring& label, const std::wstring& value, Cmd cmd, double fraction) {
            heading(label, value);
            slider(c, row(21, 2), cmd, 0, float(fraction));
        };
        if (tab == 0) {
            heading(L"键盘范围");
            auto range = row();
            constexpr const wchar_t* options[] = {L"88 键", L"适合曲目", L"128 键"};
            for (int i = 0; i < 3; ++i)
                tile(c, cell(range, i, 3), Cmd::range, i, options[i], i == v.range, 12);
            control(L"预览时长", fixed(v.horizon) + L" 秒", Cmd::horizon, (v.horizon - 1.5) / 10.5);
            heading(L"标记");
            auto marks = row();
            tile(c, cell(marks, 0, 3), Cmd::names, 0, L"音符名称", v.names, 12);
            tile(c, cell(marks, 1, 3), Cmd::octaves, 0, L"八度标记", v.showOctaves, 12);
            tile(c, cell(marks, 2, 3), Cmd::measures, 0, L"小节线", v.measures, 12);
            control(L"琴键高度", percent(v.keyHeight), Cmd::keyHeight, (v.keyHeight - .6) / .9);
            heading(L"演奏与输入");
            auto play = row();
            tile(c, cell(play, 0, 2), Cmd::practice, 0, practice ? L"跟弹已开启" : L"等待跟弹", practice);
            tile(c, cell(play, 1, 2), Cmd::focus, 0, L"专注模式", focus);
            const bool connected = !device.empty() && device != L"未连接";
            tile(c, row(36), Cmd::midi, 0, (connected ? device : std::wstring(L"选择 MIDI 键盘")) + L"  ▾", connected);
            heading(L"MIDI 默认应用", L".mid 和 .midi 需分别设置");
            tile(c, row(36), Cmd::defaultApps, 0,
                 registeredPlayer ? L"打开 Windows 默认应用设置" : L"如何将 Keyfall 设为默认应用");
        } else if (tab == 1) {
            heading(L"配色方案");
            auto presets = row();
            for (int i = 0; i < 4; ++i)
                tile(c, cell(presets, i, 4), Cmd::preset, i, styleNames[i], sameStyle(v.skin, styles[i]), 12);
            heading(L"点击色块自定义");
            for (int i = 0; i < 6; i += 2) {
                auto swatches = row(44);
                for (int j = i; j < i + 2; ++j) {
                    const Rect b = cell(swatches, j - i, 2), patch{b.x + 10, b.y + 11, 22, 22};
                    const Color color = v.skin.*colors[j];
                    card(b, false);
                    c.fill(patch, color, 4);
                    c.stroke(patch, 0xFFFFFF, 1, 4, .24f);
                    c.text({b.x + 40, b.y + 4, b.w - 44, 19}, colorNames[j], 12, primary, Align::left, true);
                    c.text({b.x + 40, b.cy(), b.w - 44, 18}, colorCode(color), 11, secondary, Align::left);
                    bind(b, Cmd::color, j, std::wstring(L"自定义") + colorNames[j]);
                }
            }
            control(L"音符宽度", percent(v.noteWidth), Cmd::noteWidth, (v.noteWidth - .5) * 2);
            control(L"音符圆角", percent(v.rounding * 2), Cmd::rounding, v.rounding * 2);
            control(L"击键光晕", percent(v.glow), Cmd::glow, v.glow / 1.6);
        } else {
            heading(L"工具栏位置");
            auto positions = row();
            tile(c, cell(positions, 0, 2), Cmd::bottom, 0, L"顶部", !v.tools.bottom, 12);
            tile(c, cell(positions, 1, 2), Cmd::bottom, 1, L"底部", v.tools.bottom, 12);
            heading(L"显示的控件");
            for (int i = 0; i < 10; i += 2) {
                auto options = row(34);
                for (int j = i; j < i + 2; ++j)
                    tile(c, cell(options, j - i, 2), Cmd::tool, j, toolNames[j], v.tools.*tools[j], 12);
            }
            heading(L"小窗口会自动收起放不下的控件。");
            tile(c, row(), Cmd::resetLook, 1, L"恢复默认工具栏");
        }
        endList(c);
        action(0, 2, Cmd::exportLook, L"\uE898", L"导出方案");
        action(1, 2, Cmd::importLook, L"\uE896", L"导入方案");
    }
}
} // namespace kf
