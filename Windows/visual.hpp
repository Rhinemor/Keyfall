#pragma once
#include "model.hpp"

namespace kf {
using Color = uint32_t; // RRGGBB
struct Skin {
    Color accent=0x057EAF, lanes=0x303133, left=0x8AB9EE, right=0xA6EE58, elapsed=0x4FA23F, felt=0xB62237;
    int harmony=0;
};
struct Toolbar {
    bool bottom=false, timeline=true,help=true,level=true,hands=true,repeatMode=true,practice=true,labels=true,zoom=true,expand=true,source=true;
};
struct Visual {
    double horizon=5;
    bool names=false,measures=true;
    int range=0;
    bool showOctaves=true;
    double keyHeight=1,noteWidth=1,rounding=.235,glow=1;
    Skin skin;
    Toolbar tools;
    Color color(int i) const {
        constexpr Color palettes[3][6]={{0xFFA768,0xCC9EFF,0xF785AD,0x5DD9D9,0xFDD369,0xE0AD8A},
            {0xB898FF,0x62E8CE,0xFF7C99,0xDEE578,0xEE88D5,0x88EEA0},
            {0x60D6CC,0xFFD06B,0x67B6FF,0xFF814A,0x98E683,0xEC81FD}};
        return i%8==0?skin.left:i%8==1?skin.right:palettes[skin.harmony][i%8-2];
    }
};
struct Rect {
    float x=0,y=0,w=0,h=0;
    float right() const{return x+w;}
    float bottom()const{return y+h;}
    float cx()const{return x+w/2;}
    float cy()const{return y+h/2;}
    bool contains(float px,float py)const{return px>=x&&px<x+w&&py>=y&&py<y+h;}
    Rect inset(float x1,float y1) const {return {x+x1,y+y1,w-x1*2,h-y1*2};}
};
inline Color blend(Color a,Color b,float t) {
    auto part=[=](int n){int x=(a>>n)&255,y=(b>>n)&255;return Color(x+(y-x)*t+.5f)<<n;};
    return part(0)|part(8)|part(16);
}
enum class Align {left,center,right};
class Canvas {
public:
    virtual ~Canvas()=default;
    virtual void fill(Rect r,Color color,float radius=0,float alpha=1)=0;
    virtual void stroke(Rect r,Color color,float width=1,float radius=0,float alpha=1)=0;
    virtual void line(float x1,float y1,float x2,float y2,Color color,float width=1,float alpha=1)=0;
    virtual void circle(float x,float y,float radius,Color color,float alpha=1)=0;
    virtual void gradient(Rect r,Color top,Color bottom,float radius=0,float alpha=1,bool horizontal=false)=0;
    virtual void text(Rect r,const std::wstring &label,float size,Color color,Align align=Align::center,bool bold=false)=0;
    virtual void clip(Rect r)=0;
    virtual void pop()=0;
};
void drawRoll(Canvas& c,Rect bounds,const Score& s,const Mix& mix,const Playback& state,const Visual& look,int selectedPart);
int hitKey(Rect bounds,const Score& s,const Visual& look,float x,float y); // -1 outside keyboard
float strikeY(Rect bounds,const Score& s,const Visual& look);
std::wstring noteName(int pitch,bool octave=true);
}
