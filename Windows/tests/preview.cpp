// Console QA harness. Link with the same ui, panels, prefs, midi and roll
// objects as Keyfall, excluding main and audio. No window or audio device.
// preview.exe <Keyfall folder> <output folder> <exported appearance.json>
#include "../graphics.hpp"
#include "../ui.hpp"
#include <wincodec.h>
#include <cstdio>

using namespace kf;

namespace {
void require(HRESULT hr,const char* operation) {
    if (FAILED(hr)) {
        char detail[160];
        std::snprintf(detail,sizeof(detail),"%s (HRESULT 0x%08lX)",operation,(unsigned long)hr);
        throw std::runtime_error(detail);
    }
}

struct Apartment {
    Apartment() { require(CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED),"CoInitializeEx"); }
    ~Apartment() { CoUninitialize(); }
};

struct Preview {
    Graphics graphics;
    ComPtr<IWICImagingFactory> wic;
    fs::path output;

    explicit Preview(const fs::path& directory) : output(directory) {
        fs::create_directories(output);
        require(CoCreateInstance(CLSID_WICImagingFactory,nullptr,CLSCTX_INPROC_SERVER,
            IID_PPV_ARGS(wic.GetAddressOf())),"WIC factory");
    }

    void save(IWICBitmap* bitmap,const fs::path& path,UINT width,UINT height) {
        ComPtr<IWICStream> stream;
        require(wic->CreateStream(stream.GetAddressOf()),"CreateStream");
        require(stream->InitializeFromFilename(path.c_str(),GENERIC_WRITE),"Open PNG");
        ComPtr<IWICBitmapEncoder> encoder;
        require(wic->CreateEncoder(GUID_ContainerFormatPng,nullptr,encoder.GetAddressOf()),"PNG encoder");
        require(encoder->Initialize(stream.Get(),WICBitmapEncoderNoCache),"Initialize PNG");
        ComPtr<IWICBitmapFrameEncode> frame;
        require(encoder->CreateNewFrame(frame.GetAddressOf(),nullptr),"Create frame");
        require(frame->Initialize(nullptr),"Initialize frame");
        require(frame->SetSize(width,height),"Frame size");
        require(frame->SetResolution(96,96),"Frame resolution");
        WICPixelFormatGUID format=GUID_WICPixelFormat24bppBGR;
        require(frame->SetPixelFormat(&format),"PNG pixel format");
        ComPtr<IWICFormatConverter> convert;
        require(wic->CreateFormatConverter(convert.GetAddressOf()),"Format converter");
        require(convert->Initialize(bitmap,format,WICBitmapDitherTypeNone,nullptr,0,
            WICBitmapPaletteTypeCustom),"Convert D2D pixels");
        require(frame->WriteSource(convert.Get(),nullptr),"Write PNG");
        require(frame->Commit(),"Commit frame");
        require(encoder->Commit(),"Commit PNG");
    }

    void render(const char* name,UI u,UINT width=1320,UINT height=800) {
        ComPtr<IWICBitmap> bitmap;
        require(wic->CreateBitmap(width,height,GUID_WICPixelFormat32bppPBGRA,WICBitmapCacheOnLoad,
            bitmap.GetAddressOf()),"Create WIC bitmap");
        {
            ComPtr<ID2D1RenderTarget> target;
            auto props = D2D1::RenderTargetProperties(D2D1_RENDER_TARGET_TYPE_SOFTWARE,
                D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM,D2D1_ALPHA_MODE_PREMULTIPLIED),96,96);
            require(graphics.factory->CreateWicBitmapRenderTarget(bitmap.Get(),props,
                target.GetAddressOf()),"D2D WIC render target");
            Painter painter(graphics,target.Get());
            target->BeginDraw();
            target->Clear(D2D1::ColorF(u.prefs.visual.skin.lanes));
            u.draw(painter,float(width),float(height));
            require(target->EndDraw(),"D2D draw");
        }
        if (u.hits.empty()) throw std::runtime_error("No interactive regions");
        if (!u.home && u.prefs.visual.tools.bottom && std::abs(u.bar.bottom()-height)>.1f)
            throw std::runtime_error("Imported toolbar position was ignored");
        save(bitmap.Get(),output/name,width,height);
        std::printf("%s  %ux%u  %zu interactive regions\n",name,width,height,u.hits.size());
        std::fflush(stdout);
    }
};

UI song(const fs::path& path, const wchar_t* title, double position) {
    UI u;
    auto score=std::make_shared<Score>(readMidi(path));
    score->title=title;
    u.score=score;
    u.mix=Mix::original(*score);
    u.loop={0,score->duration,false};
    u.state.position=position;
    u.state.playing=true;
    return u;
}
} // namespace

int wmain(int argc,wchar_t** argv) try {
    if (argc!=4) {
        std::fprintf(stderr,"preview.exe <Keyfall folder> <output folder> <appearance.json>\n");
        return 2;
    }
    Apartment apartment;
    Preview preview(argv[2]);
    auto resources=fs::path(argv[1])/L"Resources";
    auto glimmer=song(resources/L"Glimmer.mid",L"微光练习曲",29.1);
    auto nocturne=song(resources/L"Nocturne.mid",L"林间小夜曲",15.6);
    preview.render("Windows.png",glimmer);
    preview.render("Windows-Compact.png",glimmer,800,510);
    auto library=glimmer;
    library.home=true;
    library.state.playing=false;
    preview.render("Windows-Songs.png",library);
    auto voices=glimmer;
    voices.panel=Panel::voices;
    voices.category=family(voices.mix.parts.at(voices.selected).program);
    preview.render("Windows-Voices.png",voices);
    nocturne.panel=Panel::mixer;
    preview.render("Windows-Mixer.png",nocturne);
    auto themed=glimmer;
    themed.prefs.visual=importLook(argv[3]);
    if (!themed.prefs.visual.tools.bottom) throw std::runtime_error("Expected a bottom toolbar preset");
    themed.panel=Panel::settings;
    themed.tab=1;
    preview.render("Windows-Theme.png",themed);
    return 0;
} catch(const std::exception& e) {
    std::fprintf(stderr,"Preview failed: %s\n",e.what());
    return 1;
}
