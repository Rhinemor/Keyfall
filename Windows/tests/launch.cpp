// Launch the packaged GUI in a private QA session, require a painted window,
// and exercise its own shortcuts. No other application's windows are targeted.
#include <windows.h>
#include <shellapi.h>
#include <cstdio>
#include <string>
#include <filesystem>
#include <vector>
#include <cwchar>
struct Window { DWORD pid; HWND main=nullptr,dialog=nullptr; };
BOOL CALLBACK find(HWND h,LPARAM data){
    auto& w=*reinterpret_cast<Window*>(data);
    DWORD pid;
    GetWindowThreadProcessId(h,&pid);
    if(w.pid==pid){
        wchar_t name[128]={};
        GetClassNameW(h,name,128);
        if(std::wcscmp(name,L"KeyfallPlayer")==0)w.main=h;
        if(std::wcscmp(name,L"#32770")==0)w.dialog=h;
    }
    return TRUE;
}
int wmain(int argc,wchar_t**argv){
    if(argc<2)return 2;
    STARTUPINFOW start{};
    start.cb=sizeof(start);
    start.dwFlags=STARTF_USESHOWWINDOW;
    start.wShowWindow=SW_SHOWNORMAL;
    PROCESS_INFORMATION process{};
    auto exe=std::filesystem::absolute(argv[1]);
    std::wstring cmd=L"\""+exe.wstring()+L"\"";
    if(argc>2)cmd+=L" \""+std::wstring(argv[2])+L"\"";
    const bool transport=argc==4&&std::wstring(argv[3])==L"--transport";
    const bool association=argc==4&&std::wstring(argv[3])==L"--association";
    if(association){
        // Use the installer-created class directly. Service sessions do not merge
        // the per-user classes into HKCR. Never change the user's default handler.
        HKEY handler=nullptr;
        if(RegOpenKeyExW(HKEY_CURRENT_USER,L"Software\\Classes\\Keyfall.MIDI",0,KEY_READ|KEY_WOW64_64KEY,&handler)!=ERROR_SUCCESS){
            std::puts("Missing Keyfall.MIDI registration");return 2;
        }
        SHELLEXECUTEINFOW open{};
        open.cbSize=sizeof(open);
        open.fMask=SEE_MASK_CLASSKEY|SEE_MASK_NOCLOSEPROCESS|SEE_MASK_NOASYNC|SEE_MASK_FLAG_NO_UI;
        open.hkeyClass=handler;
        open.lpVerb=L"open";
        open.lpFile=argv[2];
        open.nShow=SW_SHOWNORMAL;
        const auto started=ShellExecuteExW(&open);
        const auto error=GetLastError();
        RegCloseKey(handler);
        if(!started||!open.hProcess){
            std::printf("ShellExecuteEx: %lu\n",error);return 2;
        }
        process.hProcess=open.hProcess;
        process.dwProcessId=GetProcessId(open.hProcess);
        wchar_t actual[32768];
        DWORD length=32768;
        if(!QueryFullProcessImageNameW(open.hProcess,0,actual,&length)||!std::filesystem::equivalent(actual,exe)){
            std::puts("Unexpected MIDI handler");CloseHandle(open.hProcess);return 2;
        }
    }else if(!CreateProcessW(exe.c_str(),cmd.data(),nullptr,nullptr,FALSE,0,nullptr,exe.parent_path().c_str(),&start,&process)){
        std::printf("CreateProcess: %lu\n",GetLastError());return 2;
    }
    Window w{process.dwProcessId};
    DWORD session=0;
    const bool service=association&&ProcessIdToSessionId(w.pid,&session)&&session==0;
    int result=1;
    auto findWindows=[&](){
        w.main=w.dialog=nullptr;
        if(association)EnumWindows(find,LPARAM(&w));
        else EnumThreadWindows(process.dwThreadId,find,LPARAM(&w));
    };
    for(int i=0;i<40;i++){
        if(WaitForSingleObject(process.hProcess,100)==WAIT_OBJECT_0)break;
        findWindows();
        if(w.dialog)break;
        if(!w.main)continue;
        wchar_t title[1024]={};
        GetWindowTextW(w.main,title,1024);
        RECT client{};GetClientRect(w.main,&client);
        if(i==2||i==15)std::printf("Title length %zu, visible %d, style %lx, client %ld x %ld\n",wcslen(title),IsWindowVisible(w.main),GetWindowLongW(w.main,GWL_STYLE),client.right,client.bottom);
        // A service desktop is hidden, even when the player has shown its window.
        if(!IsWindowVisible(w.main)&&!(service&&(GetWindowLongW(w.main,GWL_STYLE)&WS_VISIBLE)))continue;
        if(!std::wcsstr(title,L"Keyfall")||wcslen(title)<10||client.right<300||client.bottom<200)continue;
        if(association&&title!=std::filesystem::path(argv[2]).stem().wstring()+L"  —  Keyfall"){
            std::puts("The requested MIDI file was not loaded");break;
        }
        std::printf("Player window ready%s. Client area %ld x %ld\n",service?" in session 0":"",client.right,client.bottom);
        bool ok=true;
        std::vector<int> keys{VK_F1,VK_ESCAPE,'N','N','F','F',VK_RIGHT,VK_LEFT,VK_HOME};
        // Only use --transport in a clean QA profile with Keyfall volume set to zero.
        if(transport){
            for(int j=0;j<5;j++)
                keys.insert(keys.end(),{VK_SPACE,VK_RIGHT,VK_OEM_4,VK_RIGHT,VK_OEM_6,'W','W',VK_OEM_5,VK_LEFT,VK_SPACE,'0'});
        }
        for(int key:keys){
            DWORD_PTR ret=0;
            if(!SendMessageTimeoutW(w.main,WM_KEYDOWN,key,0,SMTO_ABORTIFHUNG,3000,&ret)){ok=false;break;}
            Sleep(transport?55:90);
            findWindows(); if(w.dialog||!w.main){ok=false;break;}
        }
        if(ok&&PostMessageW(w.main,WM_CLOSE,0,0)&&WaitForSingleObject(process.hProcess,4000)==WAIT_OBJECT_0){
            result=0;
            std::printf("Completed %zu shortcut checks\n",keys.size());
        }
        break;
    }
    if(result){
        findWindows();
        std::printf("Main=%p dialog=%p visible=%d\n",(void*)w.main,(void*)w.dialog,int(IsWindowVisible(w.main)));
        if(w.dialog){
            wchar_t msg[1024]={};
            SendMessageTimeoutW(GetDlgItem(w.dialog,65535),WM_GETTEXT,1024,LPARAM(msg),SMTO_ABORTIFHUNG,500,nullptr);
            char s[4096]={};
            WideCharToMultiByte(CP_UTF8,0,msg,-1,s,4096,nullptr,nullptr);
            std::printf("Error: %s\n",s);
            PostMessageW(w.dialog,WM_CLOSE,0,0);
        }
        if(w.main)PostMessageW(w.main,WM_CLOSE,0,0);
        if(WaitForSingleObject(process.hProcess,1500)!=WAIT_OBJECT_0)TerminateProcess(process.hProcess,100);
    }
    DWORD code=0;GetExitCodeProcess(process.hProcess,&code);
    if(process.hThread)CloseHandle(process.hThread);
    CloseHandle(process.hProcess);
    std::printf("Exit code %lu\n",code);
    return code?3:result;
}
