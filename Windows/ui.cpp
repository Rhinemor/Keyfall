#include "ui.hpp"
#include "voices.hpp"
#include <cwchar>
namespace kf {
namespace {
constexpr Color white=0xffffff, light=0xc6cbd3;
constexpr Align left=Align::left, right=Align::right;
std::wstring count(int n){return std::to_wstring(n);}
Color base(const Skin& s){
    auto a=s.accent;
    int luminance=((a>>16)*299+((a>>8)&255)*587+(a&255)*114)/1000;
    return luminance>137 ? blend(a,0,1-137.f/luminance) : a;
}
void header(Canvas& c,Rect r,Color color){
    c.gradient(r,blend(color,white,.085f),blend(color,0,.06f));
    c.line(r.x,r.y+.5f,r.right(),r.y+.5f,white,1,.09f);
    c.line(r.x,r.bottom()-.5f,r.right(),r.bottom()-.5f,0,1,.3f);
}
}
std::wstring instrument(int p){return p>=0&&p<=128&&voices[p][0]?voices[p]:voices[0];}
std::wstring fixed(double v,int places){
    wchar_t s[64]={};
    std::swprintf(s,64,L"%.*f",places,v);
    return s;
}
std::wstring percent(double value){return fixed(value*100,0)+L"%";}
std::wstring timerText(double t,bool tenth){
    int d=int(std::max(t,0.)*10+.0001);
    wchar_t s[48]={};
    std::swprintf(s,48,L"%d:%02d",d/600,d/10%60);
    return tenth?std::wstring(s)+L"."+count(d%10):s;
}
bool UI::handOn(int which)const{
    if(!hasHands())return false;
    int id=score->keyboardParts[score->split()?0:which];
    return mix.audible(id,mix.solos())&&(!score->split()||(which?mix.high:mix.low));
}
std::wstring UI::handName(int which)const{return which?L"右手":L"左手";}
std::wstring UI::currentVoice()const{
    int p=-1;
    for(size_t i=0;i<mix.parts.size();++i) if(!score->parts[i].drums()){
        if(p>=0&&mix.parts[i].program!=p)return L"多种乐器";
        p=mix.parts[i].program;
    }
    return instrument(p<0?128:p);
}
Hit UI::hit(float x,float y)const{
    for(auto i=hits.rbegin();i!=hits.rend();++i)if(i->rect.contains(x,y))return *i;
    return {};
}
void UI::bind(Rect r,Cmd cmd,int i,const std::wstring& help) {
    if(drawingList){
        float b=std::min(scrollRect.bottom(),r.bottom());
        r.y=std::max(r.y,scrollRect.y);
        r.h=b-r.y;
    }
    if(r.h>0&&r.w>0)hits.push_back({r,cmd,i,help});
}
void UI::tile(Canvas& c,Rect r,Cmd cmd,int i,const std::wstring& label,bool on,float size) {
    c.fill(r,on?base(prefs.visual.skin):0x36383f,5);
    bool over=r.contains(mx,my);
    if(over)c.fill(r,white,5,.11f);
    c.stroke(r.inset(.5,.5),white,1,5,over?.38f:on?.27f:.12f);
    c.text(r.inset(4,0),label,size,white,Align::center,true);
    bind(r,cmd,i);
}
void UI::slider(Canvas& c,Rect r,Cmd cmd,int i,float value) {
    float x=r.x+6,w=r.w-12,f=w*std::clamp(value,0.f,1.f);
    c.fill({x,r.cy()-2,w,4},0,2,.34f);
    c.fill({x,r.cy()-2,f,4},cmd==Cmd::volume?white:blend(prefs.visual.skin.accent,white,.55f),2);
    c.circle(x+f,r.cy()+1,5,0,.34f);
    c.circle(x+f,r.cy(),r.contains(mx,my)?5:4,white);
    bind(r,cmd,i);
}
void UI::beginList(Canvas& c,Rect r,float extent) {
    scrollRect=r;
    scrollHeight=extent;
    maxScroll=std::max(0.f,extent-r.h);
    scroll=std::clamp(scroll,0.f,maxScroll);
    c.clip(r);
    drawingList=true;
}
void UI::endList(Canvas& c) {
    drawingList=false;
    c.pop();
    if(maxScroll>0){
        auto r=scrollRect;
        float h=std::max(24.f,r.h*r.h/scrollHeight);
        c.fill({r.right()-6,r.y+(r.h-h)*scroll/maxScroll,4,h},white,2,.48f);
        bind({r.right()-10,r.y,10,r.h},Cmd::scroll);
    }
}
void UI::toolbar(Canvas& c,Rect r) {
    const auto& v=prefs.visual;
    const auto& t=v.tools;
    auto col=base(v.skin);
    header(c,r,col);
    const bool big=r.w>=1156, medium=r.w>=1005;
    float x=5,y=r.y,w=big?42:medium?37:r.w<780?30:34;
    auto button=[&](Cmd cmd,const wchar_t* label,const wchar_t* tip,float width=0,bool on=false,int i=0,float size=17){
        Rect a{x,y,width>0?width:w,r.h}; x+=a.w;
        if(a.contains(mx,my)||on)c.fill(a,0,0,on?.23f:.13f);
        if(on)c.fill({a.x+5,a.bottom()-3,a.w-10,3},white,1);
        if(cmd==Cmd::open){
            float l=a.cx()-9,t=a.cy()-7;
            c.fill({l,t,8,7},white,1.5f);
            c.fill({l,t+2,18,13},white,1.5f);
            c.line(l+1,t+5,l+17,t+5,col,1.45f);
        }else c.text(a,label,size,white);
        bind(a,cmd,i,tip);
    };
    auto divider=[&](){c.line(x,y,x,y+r.h,0,1,.21f);c.line(x+1,y,x+1,y+r.h,white,1,.1f);};
    auto compact=[&](Cmd cmd,const wchar_t* label,const wchar_t* tip,float width){
        Rect b{x+2,y+7,width-4,r.h-14};
        c.fill(b,0,5,b.contains(mx,my)?.27f:.12f);
        c.stroke(b,white,1,5,.2f);
        c.text(b,label,14,white,Align::center,true);
        bind(b,cmd,0,tip);x+=width;
    };
    if(medium)compact(Cmd::back,L"返回",L"曲库与练习模式   Ctrl+B",65);
    else button(Cmd::back,L"\uE72B",L"曲库与练习模式   Ctrl+B");
    if(t.help&&medium)compact(Cmd::help,L"帮助",L"快捷键   F1",55);
    button(Cmd::open,L"\uE8B7",L"打开 MIDI   Ctrl+O");
    divider();
    if(t.source){
        Rect a{x,y,big?181.f:medium?139.f:104.f,r.h};
        if(a.contains(mx,my)||panel==Panel::voices)c.fill(a,0,0,.14f);
        if(big){
            c.fill({x+10,y+16,20,16},white,2);
            for(int j:{1,2,4})c.fill({x+9+4*j,y+16,2,10},col);
        }
        float gap=big?39:9;
        c.text({x+gap,y+4,a.w-gap-22,22},currentVoice(),14,white,left,true);
        c.text({x+gap,y+24,a.w-gap-16,18},L"内置 GM",11,0xe5eff8,left);
        c.text({a.right()-23,y,20,r.h},L"\uE70D",11,white);
        bind(a,Cmd::voices,0,L"切换乐器   Ctrl+I");x+=a.w;divider();
    }
    if(t.level){
        button(Cmd::mute,prefs.volume>0?L"\uE767":L"\uE74F",L"静音   M");
        if(medium){float sw=big?98:68;slider(c,{x,y+3,sw,r.h-6},Cmd::volume,0,prefs.volume);x+=sw+6;}
        divider();
    }
    int rightButtons=2+t.repeatMode+t.practice+2*(t.hands&&hasHands())+t.labels+t.zoom+t.expand+(!medium);
    float rightStart=r.right()-rightButtons*w-3;
    float tw=w*5+(medium?70:56);
    x=std::clamp(r.cx()-tw/2,x,std::max(x,rightStart-tw));
    divider();
    button(Cmd::play,state.playing?L"\uE769":L"\uE768",L"播放或暂停   空格",0,false,0,19);
    divider();
    button(Cmd::skip,L"\uE892",L"后退 10 秒   ←",0,false,-10);
    button(Cmd::skip,L"\uE893",L"前进 10 秒   →",0,false,10);
    divider();
    button(Cmd::rate,L"\uE738",L"减速   −",0,false,-1);
    Rect pace{x,y,medium?70.f:56.f,r.h};
    if(pace.contains(mx,my))c.fill(pace,0,0,.15f);
    c.text({x,y+2,pace.w,25},percent(rate),17,white,Align::center,true);
    c.text({x,y+24,pace.w,19},fixed(rate*score->bpmAt(state.position),0)+L" BPM",10.5,white);
    bind(pace,Cmd::speed,0,L"恢复原速   1");x+=pace.w;
    button(Cmd::rate,L"\uE710",L"加速   +",0,false,1);
    divider();
    x=std::max(x,rightStart);
    if(t.repeatMode)button(Cmd::cycle,L"\uE8EE",L"循环   L    设置起止点   [  ]",0,loop.enabled);
    if(t.practice)button(Cmd::practice,L"\uE815",L"等待跟弹   W",0,practice);
    if(t.hands&&hasHands()){
        for(int i:{0,1}){
            Rect a{x,y,w,r.h};
            if(a.contains(mx,my))c.fill(a,0,0,.16f);
            bool on=handOn(i);
            c.circle(a.cx(),y+14,5,v.color(i),on?1:.25f);
            c.text({x,y+22,w,20},handName(i),11,on?white:0xb8bec3,Align::center,true);
            bind(a,Cmd::hand,i,on?L"关闭"+handName(i):L"开启"+handName(i)); x+=w;
        }
    }
    divider();
    button(Cmd::mixer,L"\uE9E9",L"音轨与乐器   Ctrl+T",0,panel==Panel::mixer);
    if(t.labels)button(Cmd::names,L"Aa",L"音符名称   N",0,v.names);
    if(t.zoom)button(Cmd::zoom,L"\uE71E",L"切换键盘范围",0,v.range!=0);
    button(Cmd::settings,L"\uE713",L"设置   Ctrl+,",0,panel==Panel::settings);
    if(t.expand)button(Cmd::full,full?L"\uE73F":L"\uE740",L"全屏   F11");
    if(!medium)button(Cmd::more,L"\uE712",L"更多功能");
}
void UI::timeline(Canvas& c,Rect r) {
    const auto& v=prefs.visual;
    auto green=v.skin.elapsed;
    header(c,r,0x353639);
    float pos=r.x+r.w*float(state.position/score->duration);
    c.gradient({r.x,r.y,pos-r.x,r.h},blend(green,white,.18f),blend(green,0,.23f));
    float last=r.x;
    for(const auto& b:score->beats)if(b.downbeat){
        float x=r.x+r.w*float(b.time/score->duration);
        if(x<last+4)continue;
        c.line(x,r.y,x,r.bottom(),0,1,.4f);
        c.line(x+1,r.y,x+1,r.bottom(),white,1,.18f);
        last=x;
    }
    auto label=[&](Rect b,const std::wstring& s,Align a){
        c.text({b.x,b.y+1,b.w,b.h},s,12,0,a,true);
        c.text(b,s,12,white,a,true);
    };
    label(r.inset(9,0),timerText(state.position,true)+L"    −"+timerText(score->duration-state.position,true),left);
    label(r.inset(9,0),timerText(score->duration),right);
    c.line(pos,r.y,pos,r.bottom(),white,1,.8f);
    if(loop.enabled||markerA||markerB){
        float l=r.x+r.w*float(loop.a/score->duration),e=r.x+r.w*float(loop.b/score->duration);
        c.fill({l,r.bottom()-4,e-l,4},0xffda73,0,loop.enabled?1:.4f);
        for(float x:{l,e})c.fill({std::clamp(x-2,r.x,r.right()-4),r.y,4,r.h},0xffda73);
    }
    bind(r,Cmd::seek,0,L"拖动跳转，按住 Shift 拖动设置循环区间");
}
void UI::draw(Canvas& c,float w,float h){
    hits.clear(); drawingList=false; scrollRect={};maxScroll=0;
    const auto& v=prefs.visual;
    if(home){library(c,{0,0,w,h});}
    else{
        bool tb=!focus||panel!=Panel::none;
        float bh=tb?48:0,th=tb&&v.tools.timeline?30:0;
        bar={0,v.tools.bottom?h-bh:0,w,bh};
        roll={0,v.tools.bottom?0:bh+th,w,h-bh-th};
        drawRoll(c,roll,*score,mix,state,v,selected);
        bind(roll,Cmd::roll);
        if(tb){
            toolbar(c,bar);
            if(th)timeline(c,{0,v.tools.bottom?h-bh-th:bh,w,th});
        }
        if(panel!=Panel::none){
            float pw=panel==Panel::voices?418:374;
            Rect area{w-pw,v.tools.bottom?0:bh,pw,h-bh};
            c.fill({0,area.y,area.x,area.h},0,0,.05f);
            c.gradient({area.x-11,area.y,11,area.h},v.skin.lanes,0,0,.22f,true);
            bind({0,area.y,area.x,area.h},Cmd::close);
            bind(area,Cmd::none);
            sidebar(c,area);
        }
    }
    if(!toast.empty()){
        float width=std::min(w-22,float(toast.size()*15+46));
        Rect r{(w-width)/2,home?60:roll.y+20,width,37};
        c.fill(r,0x11151c,8,.95f); c.stroke(r,white,1,8,.15f);
        c.text(r.inset(9,0),toast,14,white);
    }
}

void UI::library(Canvas& c,Rect r){
    const auto& v=prefs.visual;
    const auto color=base(v.skin);
    float w=r.w,h=r.h;
    c.fill(r,0x25272a);
    header(c,{0,0,w,46},color);
    auto top=[&](Rect b,const wchar_t* text,Cmd cmd){
        c.fill(b,0,5,b.contains(mx,my)?.27f:.15f); c.stroke(b,white,1,5,.24f);
        c.text(b,text,14,white,Align::center,true);bind(b,cmd);
    };
    top({9,7,100,32},L"打开 MIDI",Cmd::open);
    top({w-87,7,78,32},L"继续",Cmd::back);
    c.text({119,0,w-238,46},score->title,19,white,Align::center,true);
    float content=std::min(w-46,w*.91f),x0=(w-content)/2;
    float gap=w>1050?36:14,cw=(content-3*gap)/4;
    float cell=std::clamp(h*.144f,63.f,112.f),y0=105;
    float section=y0+cell*2+20;
    c.fill({0,46,w,section-46},0x303134);
    int totals[3]={0,0,0};
    for(int id:score->keyboardParts)totals[2]+=score->parts[id].count;
    if(score->split()){
        for(auto& n:score->notes)if(n.part==score->keyboardParts[0])++totals[n.pitch<60?0:1];
    }else if(hasHands()){
        for(int i:{0,1})totals[i]=score->parts[score->keyboardParts[i]].count;
    }
    if(!hasHands())totals[2]=int(score->notes.size());
    const wchar_t* titles[]={L"自动演奏",L"旋律练习",L"慢速练习",L"原速练习"};
    const wchar_t* notes[]={L"听完整曲目",L"等你弹对再继续",L"以 65% 速度练习",L"跟随原曲速度"};
    for(int i=0;i<4;i++){
        float x=x0+(cw+gap)*i;
        c.text({x,54,cw,25},titles[i],18,white,Align::center,true);
        c.text({x,77,cw,22},notes[i],13,light);
        auto card=[&](Rect b,int hand,std::wstring title,Cmd cmd=Cmd::mode){
            bool on=cmd==Cmd::mode&&mode==i&&hands==hand;
            c.fill(b,on?color:0x3e4146,6);
            if(b.contains(mx,my))c.fill(b,white,6,.085f);
            c.stroke(b,white,1,6,on?.5f:.15f);
            if(on)c.text({b.right()-21,b.y+5,16,14},L"\uE73E",12,white);
            if(hand<2)c.circle(b.cx()-24,b.cy()-9,4,hand?v.skin.right:v.skin.left);
            if(i==0)c.text({b.x,b.cy()-25,b.w,24},cmd==Cmd::mode?L"\uE768":L"\uE9E9",17,white);
            c.text({b.x+(hand<2?9:0),b.cy()+(i==0?0:-22),b.w,25},title,15,white,Align::center,true);
            if(i)c.text({b.x,b.cy()+4,b.w,21},count(totals[hand])+L" 音符",12,on?white:light);
            bind(b,cmd,i*3+hand);
        };
        if(i==0){
            card({x,y0,cw,cell},2,L"观看与聆听");
            card({x,y0+cell+7,cw,cell},2,L"音轨与乐器",Cmd::mixer);
        }else if(hasHands()){
            for(int j:{0,1})card({x+(cw+6)*.5f*j,y0,(cw-6)/2,cell},j,handName(j));
            card({x,y0+cell+7,cw,cell},2,L"双手");
        }else card({x,y0,cw,cell*2+7},2,L"全部声部");
    }
    header(c,{0,section,w,42},color);
    c.text({0,section,w,42},std::wstring(titles[mode])+(hands<2?L"  ·  "+handName(hands):L""),17,white,Align::center,true);
    float y=section+42,sw=w<990?146:174;
    c.fill({0,y,sw,h-y},0x303134);
    float row=std::min(48.f,(h-y)/4);
    const wchar_t* tabs[]={L"曲目信息",L"最近打开",L"同一文件夹",L"示范曲"};
    const wchar_t* icons[]={L"\uE8D6",L"\uE81C",L"\uE838",L"\uE8F1"};
    for(int i=0;i<4;++i){
        Rect a{0,y+row*i,sw,row};
        if(songTab==i)c.fill(a,color);
        else if(a.contains(mx,my))c.fill(a,white,0,.08f);
        c.line(0,a.bottom(),sw,a.bottom(),white,1,.1f);
        c.text({14,a.y,22,row},icons[i],14,light);
        c.text({46,a.y,sw-50,row},tabs[i],14,white,left,true);
        bind(a,Cmd::songTab,i);
    }
    float x=sw+23;
    if(songTab==0){
        Rect box{w*.59f,y+19,w*.41f-24,std::min(324.f,h-y-40)};
        float textWidth=box.x-x-12,dy=std::min(35.f,(h-y-23)/5);
        auto info=[&](int i,const std::wstring& s){
            c.text({x,y+12+i*dy,textWidth,dy},s,i?14:18,i?light:white,left,!i);
        };
        info(0,score->title);
        info(1,timerText(score->duration)+L"    ·    "+fixed(score->bpmAt(0),0)+L" BPM");
        info(2,count(int(score->parts.size()))+L" 个声部    ·    "+count(int(score->notes.size()))+L" 个音符    ·    "+noteName(score->low)+L" – "+noteName(score->high));
        info(3,L"内置 GM    ·    "+currentVoice());
        info(4,L"点击右侧音符可跳至相应位置");
        c.fill(box,0x303134,5);c.stroke(box,white,1,5,.16f);
        for(int i=1;i<8;i++){
            float xx=box.x+box.w*i/8;c.line(xx,box.y,xx,box.bottom(),white,1,.1f);
        }
        auto a=box.inset(7,8);
        for(size_t i=0;i<score->notes.size();i+=1+score->notes.size()/16000){
            auto& n=score->notes[i];
            float nx=a.x+float(n.start/score->duration)*a.w;
            float ny=a.y+(score->high-n.pitch)*a.h/std::max(1,score->high-score->low);
            int k=score->split()&&score->parts[n.part].keyboard()?int(n.pitch>=60):score->parts[n.part].color;
            c.fill({nx,ny,std::max(2.f,float((n.end-n.start)/score->duration)*a.w),2},v.color(k));
        }
        float playhead=a.x+float(state.position/score->duration)*a.w;
        c.line(playhead,box.y,playhead,box.bottom(),white,1.5);
        bind(a,Cmd::mini);
    }else{
        float yy=y+9;
        if(songTab==1&&!files.empty()){
            tile(c,{w-129,yy,108,32},Cmd::clearRecent,0,L"清空记录");yy+=38;
        }
        beginList(c,{sw,yy,w-sw,h-yy},files.size()*54.f+10);
        if(files.empty())c.text({sw,yy,w-sw,68},songTab==1?L"还没有最近打开的 MIDI":L"当前目录没有其他 MIDI 文件",15,light);
        int start=int(scroll/54);
        for(int i=start;i<int(files.size());++i){
            Rect b{x,yy+54*i-scroll,w-x-21,48};
            if(b.y>=h)break;
            c.fill(b,b.contains(mx,my)?0x454954:0x33363c,5);
            auto title=files[i].stem().wstring();
            if(songTab==3)title=i==0?L"微光练习曲":L"林间小夜曲";
            c.text({x+14,b.y+2,b.w-66,23},title,14,white,left,true);
            c.text({x+14,b.y+24,b.w-66,20},songTab==3?L"Keyfall  ·  示范曲":files[i].parent_path().wstring(),11,light,left);
            c.text({b.right()-34,b.y,30,b.h},L"\uE76C",15,light);
            bind(b,Cmd::file,i);
        }
        endList(c);
    }
}
}
