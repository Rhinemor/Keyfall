// Launch the packaged GUI in a private QA session, require a painted window,
// and exercise its own shortcuts. No other application's windows are targeted.
#include <windows.h>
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
    if(!CreateProcessW(exe.c_str(),cmd.data(),nullptr,nullptr,FALSE,0,nullptr,exe.parent_path().c_str(),&start,&process)){
        std::printf("CreateProcess: %lu\n",GetLastError());return 2;
    }
    Window w{process.dwProcessId};
    int result=1;
    auto findWindows=[&](){
        w.main=w.dialog=nullptr;
        EnumThreadWindows(process.dwThreadId,find,LPARAM(&w));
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
        if(!IsWindowVisible(w.main))continue;
        if(!std::wcsstr(title,L"Keyfall")||wcslen(title)<10||client.right<300||client.bottom<200)continue;
        std::printf("Demo window visible. Client area %ld x %ld\n",client.right,client.bottom);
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
    CloseHandle(process.hThread);CloseHandle(process.hProcess);
    std::printf("Exit code %lu\n",code);
    return code?3:result;
}
