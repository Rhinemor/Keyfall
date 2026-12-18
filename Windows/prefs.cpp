#include "ui.hpp"
#include "vendor/json.hpp"
#include <fstream>
#ifdef _WIN32
#include <windows.h>
#endif
namespace kf {
using Json=nlohmann::json;
NLOHMANN_DEFINE_TYPE_NON_INTRUSIVE(Skin,accent,lanes,left,right,elapsed,felt,harmony)
NLOHMANN_DEFINE_TYPE_NON_INTRUSIVE(Toolbar,bottom,timeline,help,level,hands,repeatMode,practice,labels,zoom,expand,source)
NLOHMANN_DEFINE_TYPE_NON_INTRUSIVE(Visual,horizon,names,measures,range,showOctaves,keyHeight,noteWidth,rounding,glow,skin,tools)
static Json readFile(const fs::path& path) {
    std::error_code ec;
    if(fs::file_size(path,ec)>65536||ec) throw std::runtime_error("无法读取设置文件，或文件过大。");
    std::ifstream f(path,std::ios::binary);
    return Json::parse(f,[](int depth,Json::parse_event_t,Json&){
        if(depth>10) throw std::runtime_error("设置文件嵌套过深。");
        return true;
    });
}
static Visual validated(const Json& j) {
    auto v=j.get<Visual>();
    bool valid=v.horizon>=1.5&&v.horizon<=12&&v.keyHeight>=.6&&v.keyHeight<=1.5&&v.noteWidth>=.5&&v.noteWidth<=1
        &&v.rounding>=0&&v.rounding<=.5&&v.glow>=0&&v.glow<=1.6&&v.range>=0&&v.range<=2&&v.skin.harmony>=0&&v.skin.harmony<3;
    for(auto fld:colors) valid=valid&&(v.skin.*fld)<=0xffffff;
    if(!valid)throw std::runtime_error("设置值超出范围。");
    return v;
}
static void writeFile(const fs::path& path,const Json& j) {
    std::ofstream out(path,std::ios::binary|std::ios::trunc);
    out<<j.dump(2)<<'\n';
    out.close();
    if(!out)throw std::runtime_error("无法保存设置，请检查目录权限。");
}
Visual importLook(const fs::path& path){
    try{return validated(readFile(path));}
    catch(...){throw std::runtime_error("外观方案格式无效。请使用 Keyfall 导出的 JSON 文件。");}
}
void exportLook(const fs::path& file,const Visual& v){writeFile(file,v);}
void Prefs::read(const fs::path& file){
    try {
        auto j=readFile(file);
        visual=validated(j.at("visual"));
        volume=std::clamp(j.value("volume",.8f),0.f,1.f);
        recent.clear();
        for(auto& row:j.at("recent")){
            auto s=row.get<std::string>();
            if(s.size()>3072||s.find('\0')!=s.npos)continue;
            if(recent.size()<10)recent.push_back(fs::u8path(s));
        }
    } catch(...) {}
}
void Prefs::save(const fs::path& file)const{
    fs::create_directories(file.parent_path());
    Json list=Json::array();
    for(auto& path:recent)if(path.u8string().size()<=3072)list.push_back(path.u8string());
    auto temp=file;
#ifdef _WIN32
    temp+=L"."+std::to_wstring(GetCurrentProcessId())+L".tmp";
#else
    temp+=".tmp";
#endif
    writeFile(temp,Json{{"visual",visual},{"volume",volume},{"recent",list}});
#ifdef _WIN32
    if(!MoveFileExW(temp.c_str(),file.c_str(),MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH))
        throw std::runtime_error("无法写入个人设置。");
#else
    fs::rename(temp,file);
#endif
}
}
