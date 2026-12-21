#include "ui.hpp"
#include "audio.hpp"
#include "graphics.hpp"
#include <shellapi.h>
#include <shlobj.h>
#include <windowsx.h>
#include <mmsystem.h>
#include <commdlg.h>
#include <stdexcept>
#include <cwchar>
#include <cwctype>

namespace kf {
namespace {
std::wstring wide(const char* s) {
    auto n=MultiByteToWideChar(CP_UTF8,0,s,-1,nullptr,0);
    if(!n)return L"无法完成操作";
    std::wstring r(n,0);MultiByteToWideChar(CP_UTF8,0,s,-1,r.data(),n);
    r.resize(n-1);return r;
}
fs::path executablePath(){
    std::wstring name(32768,0);
    name.resize(GetModuleFileNameW(nullptr,name.data(),DWORD(name.size())));
    return fs::path(name);
}
std::wstring registryText(HKEY hive,const wchar_t* key,const wchar_t* value){
    std::wstring text(32768,0);
    DWORD size=DWORD(text.size()*sizeof(wchar_t));
    if(RegGetValueW(hive,key,value,RRF_RT_REG_SZ|RRF_SUBKEY_WOW6464KEY,
                    nullptr,text.data(),&size)!=ERROR_SUCCESS||size<sizeof(wchar_t))return {};
    text.resize(size/sizeof(wchar_t)-1);
    return text;
}
bool registeredPlayer(){
    // An installed copy can coexist with a portable copy. Direct the user to
    // the registered app only when its launch command points to this binary.
    const auto capabilities=registryText(HKEY_CURRENT_USER,L"Software\\RegisteredApplications",L"Keyfall");
    if(capabilities!=L"Software\\Keyfall\\Capabilities")return false;
    const auto command=registryText(HKEY_CURRENT_USER,L"Software\\Classes\\Keyfall.MIDI\\shell\\open\\command",nullptr);
    const auto expected=L"\""+executablePath().wstring()+L"\" \"%1\"";
    return CompareStringOrdinal(command.c_str(),-1,expected.c_str(),-1,TRUE)==CSTR_EQUAL;
}
bool supportsAppDefaultsLink(){
    // Windows 11 added per-app deep links in the April 2023 cumulative updates.
    constexpr auto nt=L"Software\\Microsoft\\Windows NT\\CurrentVersion";
    auto build=std::wcstoul(registryText(HKEY_LOCAL_MACHINE,nt,L"CurrentBuildNumber").c_str(),nullptr,10);
    if(build>22621)return true;
    if(build!=22000&&build!=22621)return false;
    DWORD revision=0,size=sizeof(revision);
    if(RegGetValueW(HKEY_LOCAL_MACHINE,nt,L"UBR",RRF_RT_REG_DWORD|RRF_SUBKEY_WOW6464KEY,
                    nullptr,&revision,&size)!=ERROR_SUCCESS)return false;
    return revision>=(build==22000?1817u:1555u);
}
void defaultApps(HWND win){
    const bool installed=registeredPlayer();
    if(installed){
        auto open=[&](const wchar_t* uri){
            return INT_PTR(ShellExecuteW(win,L"open",uri,nullptr,nullptr,SW_SHOWNORMAL))>32;
        };
        if(supportsAppDefaultsLink()&&open(L"ms-settings:defaultapps?registeredAppUser=Keyfall"))return;
        if(open(L"ms-settings:defaultapps"))return;
    }
    std::wstring steps=installed?L"无法打开 Windows 默认应用设置。可改用以下步骤。\n\n":L"";
    steps+=L"1. 右键单击一个 .mid 文件，选择「打开方式」→「选择其他应用」。\n"
           L"2. 在电脑上浏览并选择当前程序。\n\n"+executablePath().wstring()+
           L"\n\n3. 选择「始终」，或勾选「始终使用此应用」后确认。\n"
           L"4. 如需关联 .midi 文件，请对该类型的文件重复以上步骤。";
    MessageBoxW(win,steps.c_str(),L"将 Keyfall 设为默认应用",MB_OK|MB_ICONINFORMATION);
}
fs::path prefsPath() {
    PWSTR dir=nullptr;
    if(FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData,0,nullptr,&dir)))return {};
    fs::path p(dir);CoTaskMemFree(dir);
    return p/L"Keyfall"/L"prefs.json";
}
bool midiFile(const fs::path& path) {
    auto ex=path.extension().wstring();
    for(auto& c:ex)c=std::towlower(c);
    return ex==L".mid"||ex==L".midi"||ex==L".rmi";
}
struct WaitCursor {
    HCURSOR old=SetCursor(LoadCursor(nullptr,IDC_WAIT));
    ~WaitCursor(){SetCursor(old);}
};
bool down(int key){return GetKeyState(key)<0;}
int menu(HWND window,const std::vector<std::wstring>& labels,int current=-1){
    HMENU m=CreatePopupMenu();
    if(!m)return -1;
    int i=0;
    for(auto text:labels){
        for(auto& c:text)if(c==L'&')c=L'＆';
        AppendMenuW(m,MF_STRING|(current==i?MF_CHECKED:0),i+1,text.c_str());++i;
    }
    POINT pt;GetCursorPos(&pt);
    int choice=TrackPopupMenu(m,TPM_RETURNCMD|TPM_RIGHTBUTTON,pt.x,pt.y,0,window,nullptr);
    DestroyMenu(m);return choice-1;
}
}
class App {
public:
    fs::path root=executablePath().parent_path()/L"Resources",file,prefFile=prefsPath();
    UI u;
    Graphics graphics;
    Audio audio{root/L"Banks"};
    HWND win=nullptr;
    ComPtr<ID2D1HwndRenderTarget> target;
    std::unique_ptr<Painter> painter;
    float scale=1,unmute=.8f;
    HMIDIIN input=nullptr;
    int device=-1,pitch=-1;
    Hit drag;
    bool shiftSeek=false,closing=false,dragRoll=false,resume=false;
    double anchor=0,fromY=0,strike=0;
    ULONGLONG until=0,hoverTime=0;
    WINDOWPLACEMENT placement{};
    unsigned drawFailures=0;

    void invalidate(){if(win)InvalidateRect(win,nullptr,FALSE);}
    void message(const std::wstring& text,int ms=1700){
        u.toast=text;until=GetTickCount64()+ms;invalidate();
    }
    void error(const std::exception& e) {
        MessageBoxW(win,wide(e.what()).c_str(),L"Keyfall",MB_OK|MB_ICONWARNING);
    }
    void save(){
        if(!prefFile.empty())try{u.prefs.save(prefFile);}catch(const std::exception& e){message(wide(e.what()));}
    }
    void scheduleSave(){if(win)SetTimer(win,2,450,nullptr);}
    void panel(Panel p){
        u.home=false;u.panel=p;u.scroll=0;
        if(p==Panel::voices)u.category=family(u.mix.parts[u.edit<0?u.selected:u.edit].program);
        if(p==Panel::settings)u.registeredPlayer=registeredPlayer();
        invalidate();
    }
    void toggle(Panel p){panel(u.panel==p?Panel::none:p);}
    void tab(int index){
        u.files.clear();u.scroll=0;u.songTab=index;
        if(index==1)u.files=u.prefs.recent;
        if(index==2){
            std::error_code ec;
            for(fs::directory_iterator it(file.parent_path(),ec),end;!ec&&it!=end&&u.files.size()<2000;it.increment(ec)){
                if(it->path()!=file&&midiFile(it->path())&&it->is_regular_file(ec))u.files.push_back(it->path());
            }
            std::sort(u.files.begin(),u.files.end());
        }
        if(index==3)u.files={root/L"Glimmer.mid",root/L"Nocturne.mid"};
    }
    void home(bool show){
        panel(Panel::none);u.home=show;
        if(show){audio.pause();audio.clearKeys();tab(0);}
    }
    void load(fs::path path){
        WaitCursor busy;
        release();
        auto song=std::make_shared<Score>(readMidi(path));
        bool demo=path==root/L"Glimmer.mid"||path==root/L"Nocturne.mid";
        if(demo)song->title=path.filename()==L"Glimmer.mid"?L"微光练习曲":L"林间小夜曲";
        auto mix=Mix::original(*song);
        audio.load(song,mix);
        u.score=song;u.mix=std::move(mix);
        u.state=audio.read();u.loop={0,song->duration,false};u.markerA=u.markerB=false;
        u.practice=false;u.mode=0;u.hands=2;u.selected=0;u.edit=-1;u.rate=1;pitch=-1;u.toast.clear();
        file=path;
        if(!demo){
            auto& recent=u.prefs.recent;
            recent.erase(std::remove(recent.begin(),recent.end(),path),recent.end());
            recent.insert(recent.begin(),path);if(recent.size()>10)recent.resize(10);
            scheduleSave();
        }
        home(false);
        if(win)SetWindowTextW(win,(song->title+L"  —  Keyfall").c_str());
    }
    void dialog(Cmd cmd){
        bool midi=cmd==Cmd::open,write=cmd==Cmd::exportLook;
        std::wstring name(32768,0);
        if(write)name.replace(0,12,L"Keyfall.json");
        OPENFILENAMEW of{};
        of.lStructSize=sizeof(of);of.hwndOwner=win;of.lpstrFile=name.data();of.nMaxFile=DWORD(name.size());
        of.lpstrFilter=midi?L"MIDI 乐曲\0*.mid;*.midi;*.rmi\0所有文件\0*.*\0":L"Keyfall 外观方案\0*.json\0";
        of.lpstrDefExt=midi?L"mid":L"json";
        of.Flags=OFN_EXPLORER|OFN_NOCHANGEDIR|OFN_PATHMUSTEXIST|(write?OFN_OVERWRITEPROMPT:OFN_FILEMUSTEXIST);
        if(!(write?GetSaveFileNameW(&of):GetOpenFileNameW(&of)))return;
        if(midi)load(name.c_str());
        else if(write){exportLook(name.c_str(),u.prefs.visual);message(L"已导出外观方案");}
        else {u.prefs.visual=importLook(name.c_str());message(L"已导入外观方案");scheduleSave();}
    }
    void color(int index){
        static COLORREF custom[16]={};
        CHOOSECOLORW dlg{};
        auto& c=u.prefs.visual.skin.*colors[index];
        dlg.lStructSize=sizeof(dlg);dlg.hwndOwner=win;dlg.rgbResult=RGB(c>>16,c>>8,c);
        dlg.Flags=CC_RGBINIT|CC_FULLOPEN;dlg.lpCustColors=custom;
        if(ChooseColorW(&dlg))c=RGB(GetBValue(dlg.rgbResult),GetGValue(dlg.rgbResult),GetRValue(dlg.rgbResult));
    }
    void disconnect(){
        if(input){midiInStop(input);midiInReset(input);midiInClose(input);input=nullptr;}
        audio.clearKeys();device=-1;u.device=L"未连接";
    }
    void midiDevice(){
        std::vector<std::wstring> list{L"断开连接"};
        std::vector<UINT> ids;
        for(UINT i=0;i<midiInGetNumDevs();++i){
            MIDIINCAPSW cap{};
            if(!midiInGetDevCapsW(i,&cap,sizeof(cap))){list.push_back(cap.szPname);ids.push_back(i);}
        }
        if(ids.empty()){disconnect();message(L"未找到 MIDI 输入设备，请连接键盘后重试");return;}
        int n=menu(win,list,device+1);
        if(n<0)return;
        disconnect();
        if(!n)return;
        if(midiInOpen(&input,ids[n-1],DWORD_PTR(win),0,CALLBACK_WINDOW)||midiInStart(input)){
            disconnect();throw std::runtime_error("无法连接 MIDI 键盘。请确认设备未被其他程序独占。");
        }
        device=n-1;u.device=list[n];message(L"已连接  "+u.device);
    }
    void full(){
        u.full=!u.full;
        if(u.full){
            placement.length=sizeof(placement);GetWindowPlacement(win,&placement);
            MONITORINFO m{};m.cbSize=sizeof(m);
            GetMonitorInfoW(MonitorFromWindow(win,MONITOR_DEFAULTTONEAREST),&m);
            auto& r=m.rcMonitor;
            SetWindowLongPtrW(win,GWL_STYLE,WS_POPUP|WS_VISIBLE);
            SetWindowPos(win,HWND_TOP,r.left,r.top,r.right-r.left,r.bottom-r.top,SWP_FRAMECHANGED);
        }else{
            SetWindowLongPtrW(win,GWL_STYLE,WS_OVERLAPPEDWINDOW|WS_VISIBLE);
            SetWindowPlacement(win,&placement);
            SetWindowPos(win,nullptr,0,0,0,0,SWP_NOMOVE|SWP_NOSIZE|SWP_NOZORDER|SWP_FRAMECHANGED);
        }
    }
    void volume(float x){
        if(x>0)unmute=x;
        u.prefs.volume=x;audio.setVolume(x);scheduleSave();invalidate();
    }
    void speed(double value){u.rate=std::clamp(value,.25,2.);audio.setSpeed(u.rate);}
    void mix(Mix m){audio.setMix(m);u.mix=std::move(m);}
    void setLoop(double start,double end,bool on){
        if(end-start<.15){message(L"循环区间至少需要 0.15 秒");return;}
        u.loop={start,end,on};audio.setLoop(u.loop);
    }
    void mark(int index){
        double t=audio.read().position;
        if(!index){
            u.markerA=u.markerB=false;setLoop(0,u.score->duration,false);message(L"已清除循环区间");
        }else if(index==1){
            if(t+.15>u.score->duration)return;
            u.markerA=true;
            if(u.loop.b<t+.15)u.markerB=false;
            setLoop(t,u.markerB?u.loop.b:u.score->duration,u.markerB||u.loop.enabled);
            message(L"起点 A   "+timerText(t,true));
        }else{
            if(t<u.loop.a+.15){message(L"终点 B 需要在起点 A 之后");return;}
            u.markerB=true;setLoop(u.loop.a,t,true);message(L"终点 B   "+timerText(t,true));
        }
    }
    void seek(double t){
        if(u.loop.enabled&&(t<u.loop.a||t>=u.loop.b))setLoop(u.loop.a,u.loop.b,false);
        audio.seek(t);
    }
    void play(){
        resume=false;
        home(false);
        if(audio.read().playing)audio.pause();else audio.play();
    }
    void practice(bool enable){
        u.practice=enable;audio.setPractice(enable);
        if(enable)message(L"等待跟弹已开启，可用 MIDI 键盘或点击下方琴键",2600);
    }
    void mode(int id){
        auto m=u.mix;
        int kind=id/3,hand=id%3;
        for(auto& p:m.parts){p.mute=p.solo=false;}
        m.low=hand!=1;m.high=hand!=0;
        if(kind>0&&u.hasHands()){
            u.selected=u.score->keyboardParts[u.score->split()||hand==2?0:hand];
            for(int i=0;i<int(m.parts.size());i++)
                m.parts[i].mute=!u.score->parts[i].keyboard()||(hand!=2&&i!=u.selected);
        }
        mix(std::move(m));
        u.mode=kind;u.hands=hand;
        speed(kind==2?.65:1);practice(kind==1);home(false);
        audio.play();
    }
    void more(){
        const Cmd actions[]={Cmd::open,Cmd::back,Cmd::mixer,Cmd::voices,Cmd::mute,Cmd::cycle,Cmd::practice,Cmd::names,Cmd::zoom,Cmd::focus,Cmd::full,Cmd::settings,Cmd::help};
        int n=menu(win,{L"打开 MIDI\tCtrl+O",L"曲库与练习\tCtrl+B",L"音轨与乐器\tCtrl+T",L"选择乐器\tCtrl+I",
            L"静音\tM",L"循环播放\tL",L"等待跟弹\tW",L"音符名称\tN",L"切换键盘范围",L"专注模式\tF",L"全屏\tF11",L"设置\tCtrl+,",L"帮助\tF1"});
        if(n>=0)command(actions[n]);
    }

    void command(Cmd cmd,int i=0){
        auto& v=u.prefs.visual;
        u.toast.clear();
        switch(cmd){
        case Cmd::open:case Cmd::exportLook:case Cmd::importLook:dialog(cmd);break;
        case Cmd::full:full();break;
        case Cmd::focus:u.focus=!u.focus;home(false);if(u.focus)message(L"按 F 或 Esc 退出专注模式");break;
        case Cmd::more:more();break;
        case Cmd::close:panel(Panel::none);break;
        case Cmd::back:home(!u.home);break;
        case Cmd::settings:toggle(Panel::settings);break;
        case Cmd::help:toggle(Panel::help);break;
        case Cmd::mixer:toggle(Panel::mixer);break;
        case Cmd::voices:u.edit=-1;toggle(Panel::voices);break;
        case Cmd::trackVoice:u.edit=u.selected=i;panel(Panel::voices);break;
        case Cmd::track:u.selected=i;break;
        case Cmd::family:u.category=i;break;
        case Cmd::voice:case Cmd::restoreVoice:{
            WaitCursor wait;
            Mix m=u.mix;
            bool melody=std::any_of(u.score->parts.begin(),u.score->parts.end(),[](auto& p){return !p.drums();});
            for(int j=0;j<int(m.parts.size());j++){
                auto& part=u.score->parts[j];
                if(u.edit<0?(!melody||!part.drums()):u.edit==j)
                    m.parts[j].program=cmd==Cmd::voice?i:part.program;
            }
            mix(std::move(m));panel(u.edit>=0?Panel::mixer:Panel::none);
            message(cmd==Cmd::voice?instrument(i):L"已恢复 MIDI 配器");break;
        }
        case Cmd::trackMute:case Cmd::trackSolo:{
            Mix m=u.mix;auto& p=m.parts[i];
            if(cmd==Cmd::trackMute)p.mute=!p.mute;
            else {p.solo=!p.solo;if(p.solo)p.mute=false;}
            mix(std::move(m));break;
        }
        case Cmd::resetMix:mix(Mix::original(*u.score));u.hands=2;break;
        case Cmd::hand:if(u.hasHands()){
            Mix m=u.mix;
            auto& p=m.parts[u.score->keyboardParts[u.score->split()?0:i]];
            bool enable=!u.handOn(i);
            if(u.score->split())(i?m.high:m.low)=enable;
            else p.mute=!enable;
            if(enable){p.mute=false;if(m.solos())p.solo=true;if(p.volume<=0)p.volume=1;}
            mix(std::move(m));u.hands=u.handOn(0)==u.handOn(1)?2:u.handOn(0)?0:1;
        }break;
        case Cmd::play:play();break;
        case Cmd::skip:seek(audio.read().position+i);break;
        case Cmd::rate:speed(u.rate+i*.05);break;
        case Cmd::speed:speed(1);break;
        case Cmd::mute:volume(u.prefs.volume>0?0:unmute);break;
        case Cmd::practice:practice(!u.practice);u.mode=u.practice?1:0;break;
        case Cmd::cycle:setLoop(u.loop.a,u.loop.b,!u.loop.enabled);break;
        case Cmd::midi:midiDevice();break;
        case Cmd::defaultApps:defaultApps(win);break;
        case Cmd::mode:mode(i);break;
        case Cmd::songTab:tab(i);break;
        case Cmd::file:if(i<int(u.files.size()))load(u.files[i]);break;
        case Cmd::clearRecent:u.prefs.recent.clear();tab(1);scheduleSave();break;
        case Cmd::license:{
            auto path=root/L"Banks"/L"MuseScore_General_License.md";
            if(INT_PTR(ShellExecuteW(win,L"open",L"notepad.exe",(L"\""+path.wstring()+L"\"").c_str(),nullptr,SW_SHOWNORMAL))<=32)
                message(L"请在 Resources / Banks 目录中查看音色库许可");
            break;
        }
        case Cmd::tab:u.tab=i;u.scroll=0;break;
        case Cmd::resetLook:if(i)v.tools={};else v={};break;
        case Cmd::range:v.range=i;break;
        case Cmd::zoom:v.range=(v.range+1)%3;break;
        case Cmd::names:v.names=!v.names;break;
        case Cmd::measures:v.measures=!v.measures;break;
        case Cmd::octaves:v.showOctaves=!v.showOctaves;break;
        case Cmd::preset:v.skin=styles[i];break;
        case Cmd::color:color(i);break;
        case Cmd::bottom:v.tools.bottom=i;break;
        case Cmd::tool:v.tools.*tools[i]=!(v.tools.*tools[i]);break;
        default:break;
        }
        if(cmd==Cmd::names||cmd==Cmd::zoom||(cmd>=Cmd::resetLook&&cmd<=Cmd::tool))scheduleSave();
        invalidate();
    }
    void keyboard(WPARAM key,bool repeated){
        if(down(VK_CONTROL)){
            if(repeated)return;
            switch(key){
            case 'O':if(down(VK_SHIFT)){home(true);tab(1);}else command(Cmd::open);break;
            case 'I':command(Cmd::voices);break;
            case 'T':command(Cmd::mixer);break;
            case 'B':command(Cmd::back);break;
            case VK_OEM_COMMA:command(Cmd::settings);break;
            }
            return;
        }
        switch(key){
        case VK_LEFT:case VK_RIGHT:command(Cmd::skip,(key==VK_LEFT?-1:1)*(down(VK_SHIFT)?1:10));return;
        case VK_UP:case VK_DOWN:volume(std::clamp(u.prefs.volume+(key==VK_UP?.05f:-.05f),0.f,1.f));
            message(L"音量  "+percent(u.prefs.volume),800);return;
        case VK_OEM_MINUS:case VK_SUBTRACT:command(Cmd::rate,-1);return;
        case VK_OEM_PLUS:case VK_ADD:command(Cmd::rate,1);return;
        }
        if(repeated)return;
        switch(key){
        case VK_ESCAPE:
            if(u.home||u.panel!=Panel::none)home(false);
            else if(u.focus)command(Cmd::focus);
            else if(u.full)full();
            else home(true);
            break;
        case VK_SPACE:command(Cmd::play);break;
        case '0':case VK_HOME:seek(0);break;
        case '1':command(Cmd::speed);break;
        case 'L':command(Cmd::cycle);break;
        case VK_OEM_4:mark(1);break;
        case VK_OEM_6:mark(2);break;
        case VK_OEM_5:mark(0);break;
        case VK_F1:command(Cmd::help);break;
        case VK_F11:command(Cmd::full);break;
        case 'F':command(Cmd::focus);break;
        case 'M':command(Cmd::mute);break;
        case 'W':command(Cmd::practice);break;
        case 'N':command(Cmd::names);break;
        }
        invalidate();
    }
    void release(){
        const bool start=resume;
        resume=false;dragRoll=false;
        drag={};
        if(pitch>=0){audio.key(pitch,0,u.selected);pitch=-1;}
        if(GetCapture()==win)ReleaseCapture();
        if(start&&!closing)audio.play();
        invalidate();
    }
    void move(float x,float y){
        u.mx=x;u.my=y;
        hoverTime=GetTickCount64()+650;
        if(GetCapture()!=win){invalidate();return;}
        auto& v=u.prefs.visual;
        auto& r=drag.rect;
        double fraction=std::clamp(double(x-r.x)/std::max(1.f,r.w),0.,1.);
        double f=std::clamp(double(x-r.x-6)/std::max(1.f,r.w-12),0.,1.);
        switch(drag.cmd){
        case Cmd::roll:{
            if(dragRoll){
                seek(anchor+(y-fromY)*v.horizon/std::max(1.,strike-u.roll.y));
                break;
            }
            int p=hitKey(u.roll,*u.score,v,x,y);
            if(p!=pitch){
                if(pitch>=0)audio.key(pitch,0,u.selected);
                pitch=p;
                if(p>=0){
                    double depth=(y-strike)/std::max(1.,u.roll.bottom()-strike);
                    audio.key(p,int(60+56*std::clamp(depth,0.,1.)),u.selected);
                }
            }
            break;
        }
        case Cmd::mini:case Cmd::seek:{
            double t=fraction*u.score->duration;
            if(shiftSeek){
                if(std::abs(anchor-t)>=.15){
                    u.markerA=u.markerB=true;setLoop(std::min(anchor,t),std::max(anchor,t),true);
                }
            }else seek(t);
            break;
        }
        case Cmd::scroll:{
            float h=std::max(24.f,r.h*r.h/u.scrollHeight);
            u.scroll=std::clamp((y-r.y-h/2)/std::max(1.f,r.h-h),0.f,1.f)*u.maxScroll;break;
        }
        case Cmd::trackLevel:{Mix m=u.mix;m.parts.at(drag.index).volume=float(f);mix(std::move(m));break;}
        case Cmd::volume:volume(float(f));break;
        case Cmd::horizon:v.horizon=std::round(15+105*f)/10;break;
        case Cmd::keyHeight:v.keyHeight=std::round(60+90*f)/100;break;
        case Cmd::glow:v.glow=std::round(160*f)/100;break;
        case Cmd::noteWidth:v.noteWidth=std::round(50+50*f)/100;break;
        case Cmd::rounding:v.rounding=std::round(100*f)/200;break;
        default:break;
        }
        if(drag.cmd>=Cmd::keyHeight&&drag.cmd<=Cmd::glow)scheduleSave();
        invalidate();
    }
    void click(float x,float y){
        auto hit=u.hit(x,y);
        switch(hit.cmd){
        case Cmd::roll:case Cmd::mini:case Cmd::seek:case Cmd::volume:case Cmd::trackLevel:
        case Cmd::keyHeight:case Cmd::horizon:case Cmd::noteWidth:case Cmd::rounding:case Cmd::glow:case Cmd::scroll:
            drag=hit;SetCapture(win);shiftSeek=down(VK_SHIFT);
            strike=strikeY(u.roll,*u.score,u.prefs.visual);
            dragRoll=hit.cmd==Cmd::roll&&y<strike;
            fromY=y;
            if(dragRoll||(!shiftSeek&&(hit.cmd==Cmd::seek||hit.cmd==Cmd::mini))){
                resume=audio.read().playing;
                if(resume)audio.pause();
            }
            anchor=dragRoll?audio.read().position:(x-hit.rect.x)/hit.rect.w*u.score->duration;
            move(x,y);break;
        default:command(hit.cmd,hit.index);break;
        }
    }
    void reset(){painter.reset();target.Reset();}
    void draw(){
        RECT rect{};GetClientRect(win,&rect);
        if(!rect.right||!rect.bottom||!u.score)return;
        if(!target){
            auto props=D2D1::RenderTargetProperties();
            props.dpiX=props.dpiY=96*scale;
            checkHR(graphics.factory->CreateHwndRenderTarget(props,
                D2D1::HwndRenderTargetProperties(win,D2D1::SizeU(rect.right,rect.bottom)),target.GetAddressOf()));
            painter=std::make_unique<Painter>(graphics,target.Get());
        }
        u.state=audio.read();
        float w=rect.right/scale,h=rect.bottom/scale;
        target->BeginDraw();target->Clear(D2D1::ColorF(0x303134));
        u.draw(*painter,w,h);
        if(hoverTime&&GetTickCount64()>=hoverTime&&GetCapture()!=win){
            auto hit=u.hit(u.mx,u.my);
            if(!hit.hint.empty()){
                float width=std::min(w-16,float(hit.hint.size()*13+22));
                Rect box{std::clamp(u.mx-width/2,8.f,w-8-width),u.my+50>h?u.my-41:u.my+18,width,28};
                painter->fill(box,0x0b121a,5,.96f);
                painter->text(box.inset(6,0),hit.hint,12,0xffffff);
            }
        }
        auto hr=target->EndDraw();
        if(FAILED(hr)){
            reset();
            if(++drawFailures>2)checkHR(hr);
            invalidate();
        }else drawFailures=0;
    }
    void timer(){
        auto t=GetTickCount64();
        if(!u.toast.empty()&&t>=until){u.toast.clear();invalidate();}
        if(hoverTime&&t>=hoverTime&&t-hoverTime<35)invalidate();
        if(!IsIconic(win)&&(u.state.playing||audio.read().playing))invalidate();
    }

    LRESULT handle(UINT msg,WPARAM wp,LPARAM lp){
        const float x=GET_X_LPARAM(lp)/scale,y=GET_Y_LPARAM(lp)/scale;
        switch(msg){
        case WM_CREATE:
            scale=GetDpiForWindow(win)/96.f;
            DragAcceptFiles(win,TRUE);SetTimer(win,1,16,nullptr);return 0;
        case WM_PAINT:{
            PAINTSTRUCT ps{};BeginPaint(win,&ps);
            try{draw();}catch(...){EndPaint(win,&ps);throw;}
            EndPaint(win,&ps);return 0;
        }
        case WM_ERASEBKGND:return 1;
        case WM_SIZE:
            if(target&&wp!=SIZE_MINIMIZED&&FAILED(target->Resize(D2D1::SizeU(LOWORD(lp),HIWORD(lp)))))reset();
            invalidate();return 0;
        case WM_DISPLAYCHANGE:reset();invalidate();return 0;
        case WM_GETMINMAXINFO:{
            auto p=reinterpret_cast<MINMAXINFO*>(lp);
            p->ptMinTrackSize={LONG(818*scale),LONG(555*scale)};return 0;
        }
        case WM_DPICHANGED:{
            scale=HIWORD(wp)/96.f;
            auto p=reinterpret_cast<RECT*>(lp);reset();
            SetWindowPos(win,nullptr,p->left,p->top,p->right-p->left,p->bottom-p->top,SWP_NOZORDER|SWP_NOACTIVATE);
            return 0;
        }
        case WM_DROPFILES:{
            auto drop=reinterpret_cast<HDROP>(wp);
            wchar_t name[32768]={};
            auto n=DragQueryFileW(drop,0,name,32768);DragFinish(drop);
            if(n)load(name);
            return 0;
        }
        case WM_TIMER:
            if(wp==1)timer();
            if(wp==2){KillTimer(win,2);save();}
            return 0;
        case WM_KEYDOWN:keyboard(wp,(lp&(1L<<30))!=0);return 0;
        case WM_LBUTTONDOWN:
            SetFocus(win);UpdateWindow(win);click(x,y);return 0;
        case WM_MOUSEMOVE:{
            TRACKMOUSEEVENT track{sizeof(track),TME_LEAVE,win,0};TrackMouseEvent(&track);
            move(x,y);return 0;
        }
        case WM_MOUSELEAVE:u.mx=u.my=-100;hoverTime=0;invalidate();return 0;
        case WM_LBUTTONUP:case WM_CAPTURECHANGED:release();return 0;
        case WM_KILLFOCUS:release();audio.clearKeys();invalidate();return 0;
        case WM_CONTEXTMENU:more();return 0;
        case WM_MOUSEWHEEL:{
            POINT pt{GET_X_LPARAM(lp),GET_Y_LPARAM(lp)};
            ScreenToClient(win,&pt);
            float amt=GET_WHEEL_DELTA_WPARAM(wp)/120.f;
            if(u.scrollRect.contains(pt.x/scale,pt.y/scale))
                u.scroll=std::clamp(u.scroll-amt*58,0.f,u.maxScroll);
            else if(!u.home&&u.panel==Panel::none){
                if(down(VK_CONTROL)){
                    u.prefs.visual.horizon=std::clamp(u.prefs.visual.horizon-amt*.25,1.5,12.);
                    scheduleSave();message(L"预览  "+fixed(u.prefs.visual.horizon)+L" 秒",850);
                }else seek(audio.read().position-amt);
            }
            invalidate();return 0;
        }
        case MM_MIM_DATA:if(reinterpret_cast<HMIDIIN>(wp)==input&&input){
            int kind=int(lp)&0xf0,key=(lp>>8)&127,vel=(lp>>16)&127;
            if(kind==0x90||kind==0x80)audio.key(key,kind==0x90?vel:0,u.selected);
            else if(kind==0xb0&&(key==120||key==123))audio.clearKeys();
            invalidate();
        }return 0;
        case WM_DESTROY:
            closing=true;KillTimer(win,1);KillTimer(win,2);
            disconnect();audio.pause();save();reset();PostQuitMessage(0);return 0;
        }
        return DefWindowProcW(win,msg,wp,lp);
    }
    static LRESULT CALLBACK proc(HWND window,UINT msg,WPARAM wp,LPARAM lp){
        App* self=reinterpret_cast<App*>(GetWindowLongPtrW(window,GWLP_USERDATA));
        if(msg==WM_NCCREATE){
            self=static_cast<App*>(reinterpret_cast<CREATESTRUCTW*>(lp)->lpCreateParams);
            self->win=window;
            SetWindowLongPtrW(window,GWLP_USERDATA,LONG_PTR(self));
        }
        if(!self||self->closing)return DefWindowProcW(window,msg,wp,lp);
        try{return self->handle(msg,wp,lp);}
        catch(const std::exception& e){
            self->release();
            if(msg==WM_PAINT){
                self->reset();
                DestroyWindow(window);
                MessageBoxW(nullptr,wide(e.what()).c_str(),L"Keyfall",MB_OK|MB_ICONERROR);
            }else if(msg==MM_MIM_DATA){self->disconnect();self->message(wide(e.what()));}
            else self->error(e);
        }
        return 0;
    }
    void create(HINSTANCE instance) {
        WNDCLASSEXW wc{};
        wc.cbSize=sizeof(wc);wc.lpfnWndProc=proc;wc.hInstance=instance;
        wc.hIcon=LoadIconW(instance,MAKEINTRESOURCEW(101));wc.hCursor=LoadCursor(nullptr,IDC_ARROW);
        wc.lpszClassName=L"KeyfallPlayer";
        if(!RegisterClassExW(&wc))throw std::runtime_error("无法注册窗口。");
        RECT area{};SystemParametersInfoW(SPI_GETWORKAREA,0,&area,0);
        scale=GetDpiForSystem()/96.f;
        int w=std::min(int(area.right-area.left),int(1336*scale));
        int h=std::min(int(area.bottom-area.top),int(842*scale));
        if(!CreateWindowExW(0,wc.lpszClassName,L"Keyfall",WS_OVERLAPPEDWINDOW,
             (area.right+area.left-w)/2,(area.bottom+area.top-h)/2,w,h,nullptr,nullptr,instance,this))
            throw std::runtime_error("无法创建窗口。");
    }
    int run(HINSTANCE instance,int show,fs::path initial) {
        u.prefs.read(prefFile);audio.setVolume(u.prefs.volume);
        create(instance);
        if(!initial.empty())try{load(initial);}catch(const std::exception& e){error(e);}
        if(!u.score)load(root/L"Glimmer.mid");
        ShowWindow(win,show);UpdateWindow(win);
        MSG msg{};
        while(GetMessageW(&msg,nullptr,0,0)>0){TranslateMessage(&msg);DispatchMessageW(&msg);}
        return int(msg.wParam);
    }
};
}
#ifndef KEYFALL_TEST
int WINAPI wWinMain(HINSTANCE instance,HINSTANCE,LPWSTR,int show){
    HRESULT com=CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);
    int status=1;
    try{
        int argc=0;auto args=CommandLineToArgvW(GetCommandLineW(),&argc);
        kf::fs::path path;
        if(args&&argc>=2)path=args[1];
        if(args)LocalFree(args);
        kf::App player;
        status=player.run(instance,show,path);
    }catch(const std::exception& e){
        MessageBoxW(nullptr,kf::wide(e.what()).c_str(),L"Keyfall",MB_OK|MB_ICONERROR);
    }
    if(SUCCEEDED(com))CoUninitialize();
    return status;
}
#endif
