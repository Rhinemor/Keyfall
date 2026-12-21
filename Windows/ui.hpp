#pragma once
#include "visual.hpp"
#include <algorithm>
#include <cmath>
#include <utility>
namespace kf {
inline const Skin styles[] = {
    {},
    {0x146B86,0x0F1D2D,0x62B7FF,0x52E3C0,0x149782,0x4ABDA9,1},
    {0x6C4FAA,0x211C30,0xB498FF,0xFF91B5,0x9969CE,0xDB6697,2},
    {0x9E552A,0x282421,0x7FCFFF,0xFFB660,0xCF7C24,0xCA4842,1}
};
inline const wchar_t* styleNames[]={L"经典",L"深海",L"暮紫",L"琥珀"};
inline const wchar_t* colorNames[]={L"主题色",L"瀑布背景",L"左手音符",L"右手音符",L"进度条",L"击键线"};
inline constexpr Color Skin::* colors[]={&Skin::accent,&Skin::lanes,&Skin::left,&Skin::right,&Skin::elapsed,&Skin::felt};
inline const wchar_t* toolNames[]={L"进度条",L"乐器选择",L"音量滑块",L"左右手",L"循环",L"等待跟弹",L"音符名称",L"键盘范围",L"帮助",L"全屏"};
inline constexpr bool Toolbar::* tools[]={&Toolbar::timeline,&Toolbar::source,&Toolbar::level,&Toolbar::hands,&Toolbar::repeatMode,&Toolbar::practice,&Toolbar::labels,&Toolbar::zoom,&Toolbar::help,&Toolbar::expand};
inline const wchar_t* groups[]={L"钢琴",L"键盘打击乐",L"风琴",L"吉他",L"贝斯",L"弦乐",L"合奏与合唱",L"铜管",L"簧管",L"木管",L"合成主音",L"合成音垫",L"民族乐器",L"打击乐",L"鼓组"};
inline constexpr int starts[]={0,8,16,24,32,40,48,56,64,72,80,88,104,112,128};
inline int family(int p) {return std::max(0,int(std::upper_bound(starts,starts+15,p)-starts)-1);}
std::wstring instrument(int p);
std::wstring timerText(double t,bool tenth=false);
std::wstring percent(double value);
std::wstring fixed(double v,int places=1);
struct Prefs {
    Visual visual;
    float volume=.8f;
    std::vector<fs::path> recent;
    void read(const fs::path& file);
    void save(const fs::path& file) const;
};
Visual importLook(const fs::path& file);
void exportLook(const fs::path& file,const Visual& look);

enum class Panel {none,mixer,voices,settings,help};
enum class Cmd {
    none,back,help,open,voices,volume,mute,play,skip,rate,speed,cycle,practice,hand,mixer,names,zoom,settings,full,
    seek,mini,roll,close,resetMix,trackVoice,trackMute,trackSolo,trackLevel,track,voice,restoreVoice,family,
    resetLook,tab,range,measures,octaves,keyHeight,horizon,midi,preset,color,noteWidth,rounding,glow,
    bottom,tool,importLook,exportLook,mode,songTab,file,clearRecent,license,more,scroll,focus,defaultApps
};
struct Hit {
    Rect rect{};
    Cmd cmd=Cmd::none;
    int index=0;
    std::wstring hint;
};
struct UI {
    Prefs prefs;
    std::shared_ptr<const Score> score;
    Playback state;
    Mix mix;
    Loop loop;
    double rate=1;
    bool markerA=false,markerB=false,practice=false,full=false,focus=false,home=false;
    bool registeredPlayer=false;
    int selected=0,edit=-1,tab=0,category=0,songTab=0,mode=0,hands=2;
    Panel panel=Panel::none;
    float mx=-100,my=-100,scroll=0,maxScroll=0,scrollHeight=0;
    Rect roll{},bar{},scrollRect{};
    std::wstring device=L"未连接",toast;
    std::vector<fs::path> files;
    std::vector<Hit> hits;
    bool hasHands()const {return score && (score->keyboardParts.size()==1||score->keyboardParts.size()==2);}
    bool handOn(int which)const;
    std::wstring handName(int which)const;
    std::wstring currentVoice()const;
    Hit hit(float x,float y)const;
    void draw(Canvas& c,float w,float h);
private:
    void toolbar(Canvas& c,Rect r);
    void timeline(Canvas& c,Rect r);
    void sidebar(Canvas& c,Rect r);
    void library(Canvas& c,Rect r);
    void bind(Rect r,Cmd cmd,int index=0,const std::wstring& help=L"");
    void tile(Canvas& c,Rect r,Cmd cmd,int index,const std::wstring& label,bool on=false,float size=13);
    void slider(Canvas& c,Rect r,Cmd cmd,int index,float value);
    void beginList(Canvas& c,Rect r,float extent);
    void endList(Canvas& c);
    bool drawingList=false;
};
}
