#pragma once
#include "visual.hpp"
#include <windows.h>
#include <d2d1.h>
#include <dwrite.h>
#include <wrl/client.h>
#include <algorithm>
#include <map>
#include <stdexcept>
#include <cmath>

namespace kf {
using Microsoft::WRL::ComPtr;
inline void checkHR(HRESULT hr) { if(FAILED(hr)) throw std::runtime_error("无法创建图形资源。请检查显示驱动程序。"); }
struct Graphics {
    ComPtr<ID2D1Factory> factory;
    ComPtr<IDWriteFactory> write;
    Graphics() {
        checkHR(D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, factory.GetAddressOf()));
        checkHR(DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED,__uuidof(IDWriteFactory),
                            reinterpret_cast<IUnknown**>(write.GetAddressOf())));
    }
};
class Painter final:public Canvas {
    Graphics& g;
    ID2D1RenderTarget* rt;
    ComPtr<ID2D1SolidColorBrush> solid;
    std::map<uint64_t,ComPtr<ID2D1LinearGradientBrush>> gradients;
    std::map<int,ComPtr<IDWriteTextFormat>> fontCache;
    ComPtr<IDWriteInlineObject> ellipsis;
    static D2D1_RECT_F box(Rect r) { return D2D1::RectF(r.x,r.y,r.right(),r.bottom()); }
    ID2D1SolidColorBrush* ink(Color c,float a) {
        solid->SetColor(D2D1::ColorF(c,a));
        return solid.Get();
    }
    void shape(Rect r,ID2D1Brush* b,float radius) {
        if(radius>0)rt->FillRoundedRectangle(D2D1::RoundedRect(box(r),radius,radius),b);
        else rt->FillRectangle(box(r),b);
    }
public:
    Painter(Graphics& graphics,ID2D1RenderTarget* target):g(graphics),rt(target) {
        checkHR(rt->CreateSolidColorBrush(D2D1::ColorF(0u),solid.GetAddressOf()));
    }
    void fill(Rect r,Color color,float radius=0,float a=1)override {
        if(r.w>0 && r.h>0)shape(r,ink(color,a),radius);
    }
    void stroke(Rect r,Color color,float width=1,float radius=0,float a=1)override {
        if(r.w<=0||r.h<=0)return;
        if(radius>0)rt->DrawRoundedRectangle(D2D1::RoundedRect(box(r),radius,radius),ink(color,a),width);
        else rt->DrawRectangle(box(r),ink(color,a),width);
    }
    void line(float x1,float y1,float x2,float y2,Color color,float width=1,float a=1)override {
        rt->DrawLine({x1,y1},{x2,y2},ink(color,a),width);
    }
    void circle(float x,float y,float radius,Color color,float a=1)override {
        rt->FillEllipse(D2D1::Ellipse({x,y},radius,radius),ink(color,a));
    }
    void gradient(Rect r,Color a,Color b,float radius=0,float alpha=1,bool horizontal=false)override {
        if(r.w<=0||r.h<=0)return;
        const uint64_t key=uint64_t(a)<<32|b;
        if(gradients.size()>768)gradients.clear();
        auto &brush=gradients[key];
        if(!brush) {
            D2D1_GRADIENT_STOP stops[]={{0,D2D1::ColorF(a)},{1,D2D1::ColorF(b)}};
            ComPtr<ID2D1GradientStopCollection> collection;
            checkHR(rt->CreateGradientStopCollection(stops,2,collection.GetAddressOf()));
            checkHR(rt->CreateLinearGradientBrush(D2D1::LinearGradientBrushProperties({0,0},{0,1}),collection.Get(),brush.GetAddressOf()));
        }
        brush->SetStartPoint({r.x,r.y});
        brush->SetEndPoint(horizontal?D2D1::Point2F(r.right(),r.y):D2D1::Point2F(r.x,r.bottom()));
        brush->SetOpacity(alpha);
        shape(r,brush.Get(),radius);
    }
    void text(Rect r,const std::wstring &label,float size,Color color,Align align=Align::center,bool bold=false)override {
        if(r.w<1||r.h<1||label.empty())return;
        bool icon=label.size()==1 && label[0]>=0xe000 && label[0]<=0xf8ff;
        int key=int(size*2+.5f)*16+int(align)*2+int(bold)+8*int(icon);
        auto &fmt=fontCache[key];
        if(!fmt) {
            checkHR(g.write->CreateTextFormat(icon ? L"Segoe MDL2 Assets" : L"Microsoft YaHei UI",nullptr,
                bold?DWRITE_FONT_WEIGHT_BOLD:DWRITE_FONT_WEIGHT_NORMAL,DWRITE_FONT_STYLE_NORMAL,
                DWRITE_FONT_STRETCH_NORMAL,float(key/16)*.5f,L"zh-CN",fmt.GetAddressOf()));
            fmt->SetTextAlignment(align==Align::left?DWRITE_TEXT_ALIGNMENT_LEADING:align==Align::right?DWRITE_TEXT_ALIGNMENT_TRAILING:DWRITE_TEXT_ALIGNMENT_CENTER);
            fmt->SetParagraphAlignment(DWRITE_PARAGRAPH_ALIGNMENT_CENTER);
            fmt->SetWordWrapping(DWRITE_WORD_WRAPPING_NO_WRAP);
            ComPtr<IDWriteInlineObject> trim;
            if(SUCCEEDED(g.write->CreateEllipsisTrimmingSign(fmt.Get(),trim.GetAddressOf()))) {
                DWRITE_TRIMMING tr{DWRITE_TRIMMING_GRANULARITY_CHARACTER,0,0};
                fmt->SetTrimming(&tr,trim.Get());
            }
        }
        rt->DrawText(label.data(),UINT32(label.size()),fmt.Get(),box(r),ink(color,1),D2D1_DRAW_TEXT_OPTIONS_CLIP);
    }
    void clip(Rect r)override { rt->PushAxisAlignedClip(box(r),D2D1_ANTIALIAS_MODE_ALIASED); }
    void pop()override {rt->PopAxisAlignedClip();}
};
}
