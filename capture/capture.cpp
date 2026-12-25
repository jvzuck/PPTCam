#include "capture.h"
#include <d3dcompiler.h>
#include <dwmapi.h>
#include <inspectable.h>
#include <hstring.h>
#include <math.h>
#include <string.h>

template <class T> static void Rel(T*& p) { if (p) { p->Release(); p = nullptr; } }

// ---- the few Windows Runtime interfaces we need (MinGW's headers don't include them all) ----
struct SizeI { INT32 Width, Height; };
#define RT_IFACE(name) struct name : public IInspectable
static const GUID IID_Item        = {0x79c3f95b,0x31f7,0x4ec2,{0xa4,0x64,0x63,0x2e,0xf5,0xd3,0x07,0x60}};
static const GUID IID_ItemInterop = {0x3628e81b,0x3cac,0x4c60,{0xb7,0xf4,0x23,0xce,0x0e,0x0c,0x33,0x56}};
static const GUID IID_PoolStatics2= {0x589b103f,0x6bbc,0x5df5,{0xa9,0x91,0x02,0xe2,0x8b,0x3b,0x66,0xd5}};
static const GUID IID_Session2    = {0x2c39ae40,0x7d2e,0x5044,{0x80,0x4e,0x8b,0x67,0x99,0xd4,0xcf,0x9e}};
static const GUID IID_Session3    = {0xf2cdd966,0x22ae,0x5ea1,{0x95,0x96,0x3a,0x28,0x93,0x44,0xc3,0xbe}};
static const GUID IID_DxgiAccess  = {0xa9b3d012,0x3df2,0x4ee3,{0xb8,0xd1,0x86,0x95,0xf4,0x57,0xd3,0xc1}};
static const GUID IID_RtDevice    = {0xa37624ab,0x8d5f,0x4650,{0x9d,0x3e,0x9e,0xae,0x3d,0x9b,0xc6,0x70}};
static const GUID IID_Closable    = {0x30d5a829,0x7fa4,0x4026,{0x83,0xbb,0xd7,0x5b,0xae,0x4e,0xa9,0x9e}};
static const GUID IID_Tex2D       = {0x6f15aaf2,0xd208,0x4e89,{0x9a,0xb4,0x48,0x95,0x35,0xd3,0x4f,0x9c}};
static const GUID IID_DxgiDevice  = {0x54ec77fa,0x1377,0x44e6,{0x8c,0x32,0x88,0xfd,0x5f,0x44,0xc8,0x4c}};
static const GUID IID_Multithread = {0x9b7e4e00,0x342c,0x4106,{0xa1,0x9f,0x4f,0x27,0x04,0xf6,0x89,0xf0}};

struct IItemInterop : public IUnknown {
    virtual HRESULT STDMETHODCALLTYPE CreateForWindow(HWND, REFIID, void**) = 0;
    virtual HRESULT STDMETHODCALLTYPE CreateForMonitor(HMONITOR, REFIID, void**) = 0;
};
struct IDxgiAccess : public IUnknown { virtual HRESULT STDMETHODCALLTYPE GetInterface(REFIID, void**) = 0; };
RT_IFACE(ICloser) { virtual HRESULT STDMETHODCALLTYPE Close() = 0; };
RT_IFACE(IRtItem) {
    virtual HRESULT STDMETHODCALLTYPE get_DisplayName(HSTRING*) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Size(SizeI*) = 0;
    virtual HRESULT STDMETHODCALLTYPE add_Closed(IUnknown*, INT64*) = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_Closed(INT64) = 0;
};
RT_IFACE(IRtFrame) {
    virtual HRESULT STDMETHODCALLTYPE get_Surface(IInspectable**) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_SystemRelativeTime(INT64*) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_ContentSize(SizeI*) = 0;
};
RT_IFACE(IRtSession) { virtual HRESULT STDMETHODCALLTYPE StartCapture() = 0; };
RT_IFACE(IRtSessionFlag) {      // Session2: cursor, Session3: border. Same shape.
    virtual HRESULT STDMETHODCALLTYPE get_Flag(BYTE*) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Flag(BYTE) = 0;
};
RT_IFACE(IRtPool) {
    virtual HRESULT STDMETHODCALLTYPE Recreate(IUnknown* dev, INT32 fmt, INT32 buffers, SizeI) = 0;
    virtual HRESULT STDMETHODCALLTYPE TryGetNextFrame(IRtFrame**) = 0;
    virtual HRESULT STDMETHODCALLTYPE add_FrameArrived(IUnknown*, INT64*) = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_FrameArrived(INT64) = 0;
    virtual HRESULT STDMETHODCALLTYPE CreateCaptureSession(IUnknown* item, IRtSession**) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_DispatcherQueue(IInspectable**) = 0;
};
RT_IFACE(IRtPoolStatics2) {
    virtual HRESULT STDMETHODCALLTYPE CreateFreeThreaded(IUnknown* dev, INT32 fmt, INT32 buffers, SizeI, IRtPool**) = 0;
};
struct IMt : public IUnknown {  // ID3D10Multithread
    virtual void STDMETHODCALLTYPE Enter() = 0; virtual void STDMETHODCALLTYPE Leave() = 0;
    virtual BOOL STDMETHODCALLTYPE SetMultithreadProtected(BOOL) = 0; virtual BOOL STDMETHODCALLTYPE GetMultithreadProtected() = 0;
};
static const INT32 kBGRA8 = 87;     // DirectXPixelFormat.B8G8R8A8UIntNormalized

static void CloseAndRelease(IUnknown*& p) {
    if (!p) return;
    ICloser* c = nullptr;
    if (SUCCEEDED(p->QueryInterface(IID_Closable, (void**)&c))) { c->Close(); c->Release(); }
    p->Release(); p = nullptr;
}

static HRESULT Factory(const wchar_t* cls, REFIID iid, void** out) {
    typedef HRESULT (WINAPI *CreateStr)(const wchar_t*, UINT32, HSTRING*);
    typedef HRESULT (WINAPI *DelStr)(HSTRING);
    typedef HRESULT (WINAPI *GetFac)(HSTRING, REFIID, void**);
    static HMODULE m = LoadLibraryW(L"combase.dll");
    auto mk = (CreateStr)(void*)GetProcAddress(m, "WindowsCreateString");
    auto rm = (DelStr)(void*)GetProcAddress(m, "WindowsDeleteString");
    auto gf = (GetFac)(void*)GetProcAddress(m, "RoGetActivationFactory");
    if (!mk || !rm || !gf) return E_NOTIMPL;
    HSTRING s = nullptr;
    HRESULT hr = mk(cls, (UINT32)wcslen(cls), &s);
    if (SUCCEEDED(hr)) { hr = gf(s, iid, out); rm(s); }
    return hr;
}

// =============================================================================
bool SlideRect(const SlideWindow& w, POINT origin, RECT* out) {
    RECT p; POINT pt = {0, 0};
    if (w.pane && IsWindowVisible(w.pane)) GetWindowRect(w.pane, &p);
    else {
        if (!GetClientRect(w.hwnd, &p)) return false;
        ClientToScreen(w.hwnd, &pt); OffsetRect(&p, pt.x, pt.y);
    }
    RECT s;
    if (w.scroll && IsWindowVisible(w.scroll) && GetWindowRect(w.scroll, &s) && s.left > p.left && s.right >= p.right - 2) p.right = s.left;
    int aw = p.right - p.left, ah = p.bottom - p.top;
    if (aw < 2 || ah < 2) return false;
    int fw = aw, fh = ah;
    if (w.aspect > 0) { if (aw > ah * w.aspect) fw = (int)(ah * w.aspect + .5); else fh = (int)(aw / w.aspect + .5); }
    out->left = p.left - origin.x + (aw - fw) / 2; out->top = p.top - origin.y + (ah - fh) / 2;
    out->right = out->left + fw; out->bottom = out->top + fh;
    return true;
}

static void FitInside(int sw, int sh, int W, int H, RECT* d) {
    int dw = W, dh = H;
    if ((INT64)sw * H > (INT64)sh * W) dh = (int)((INT64)sh * W / sw); else dw = (int)((INT64)sw * H / sh);
    // a one-pixel rounding gap isn't a real bar
    if (W - dw <= 2) dw = W;
    if (H - dh <= 2) dh = H;
    d->left = (W - dw) / 2; d->top = (H - dh) / 2; d->right = d->left + dw; d->bottom = d->top + dh;
}

// =============================================================================
HRESULT WgcCapture::InitDevice() {
    if (dev) return S_OK;
    step = "D3D11CreateDevice";
    HRESULT hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, D3D11_CREATE_DEVICE_BGRA_SUPPORT, nullptr, 0, D3D11_SDK_VERSION, &dev, nullptr, &ctx);
    if (FAILED(hr)) hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_WARP, nullptr, D3D11_CREATE_DEVICE_BGRA_SUPPORT, nullptr, 0, D3D11_SDK_VERSION, &dev, nullptr, &ctx);
    if (FAILED(hr)) return hr;
    IMt* mt = nullptr;
    if (SUCCEEDED(ctx->QueryInterface(IID_Multithread, (void**)&mt))) { mt->SetMultithreadProtected(TRUE); mt->Release(); }

    step = "shader";
    HMODULE m = LoadLibraryW(L"d3dcompiler_47.dll");
    auto comp = (pD3DCompile)(void*)GetProcAddress(m, "D3DCompile");
    if (!comp) return E_NOTIMPL;
    static const char kSrc[] =
        "Texture2D t:register(t0); SamplerState s:register(s0);\n"
        "cbuffer C:register(b0){ float2 org; float2 stp; float2 tex; float2 dst; float2 taps; float2 pad; };\n"
        "float4 VS(uint i:SV_VertexID):SV_Position{ return float4(i==1?3.0:-1.0, i==2?3.0:-1.0, 0, 1); }\n"
        "float4 PS(float4 p:SV_Position):SV_Target{\n"
        "  float2 a = org + floor(p.xy - dst)*stp; float4 c = 0; int nx=(int)taps.x, ny=(int)taps.y;\n"
        "  [loop] for(int y=0;y<ny;y++) [loop] for(int x=0;x<nx;x++)\n"
        "    c += t.SampleLevel(s, (a + (float2(x,y)+0.5)/taps*stp)/tex, 0);\n"
        "  return c/(taps.x*taps.y); }\n";
    ID3DBlob *b = nullptr, *e = nullptr;
    hr = comp(kSrc, sizeof kSrc - 1, nullptr, nullptr, nullptr, "VS", "vs_4_0", 0, 0, &b, &e); Rel(e);
    if (FAILED(hr)) return hr;
    hr = dev->CreateVertexShader(b->GetBufferPointer(), b->GetBufferSize(), nullptr, &vs); Rel(b);
    if (FAILED(hr)) return hr;
    hr = comp(kSrc, sizeof kSrc - 1, nullptr, nullptr, nullptr, "PS", "ps_4_0", 0, 0, &b, &e); Rel(e);
    if (FAILED(hr)) return hr;
    hr = dev->CreatePixelShader(b->GetBufferPointer(), b->GetBufferSize(), nullptr, &ps); Rel(b);
    if (FAILED(hr)) return hr;
    D3D11_SAMPLER_DESC sd = {}; sd.Filter = D3D11_FILTER_MIN_MAG_MIP_LINEAR;
    sd.AddressU = sd.AddressV = sd.AddressW = D3D11_TEXTURE_ADDRESS_CLAMP; sd.MaxLOD = D3D11_FLOAT32_MAX;
    if (FAILED(hr = dev->CreateSamplerState(&sd, &samp))) return hr;
    D3D11_BUFFER_DESC bd = {}; bd.ByteWidth = 48; bd.BindFlags = D3D11_BIND_CONSTANT_BUFFER;
    return dev->CreateBuffer(&bd, nullptr, &cb);
}

HRESULT WgcCapture::EnsureTarget(int W, int H) {
    if (rt && rtW == W && rtH == H) return S_OK;
    Rel(rtv); Rel(rt); Rel(stage);
    D3D11_TEXTURE2D_DESC d = {}; d.Width = W; d.Height = H; d.MipLevels = d.ArraySize = 1;
    d.Format = DXGI_FORMAT_B8G8R8A8_UNORM; d.SampleDesc.Count = 1; d.BindFlags = D3D11_BIND_RENDER_TARGET;
    HRESULT hr = dev->CreateTexture2D(&d, nullptr, &rt);
    if (SUCCEEDED(hr)) hr = dev->CreateRenderTargetView(rt, nullptr, &rtv);
    d.BindFlags = 0; d.Usage = D3D11_USAGE_STAGING; d.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
    if (SUCCEEDED(hr)) hr = dev->CreateTexture2D(&d, nullptr, &stage);
    rtW = W; rtH = H;
    return hr;
}

HRESULT WgcCapture::RenderTexture(ID3D11ShaderResourceView* v, int texW, int texH, RECT src, int W, int H, uint8_t* bgr) {
    step = "render";
    HRESULT hr = EnsureTarget(W, H);
    if (FAILED(hr)) return hr;
    int sw = src.right - src.left, sh = src.bottom - src.top;
    if (sw < 2 || sh < 2) return E_INVALIDARG;
    RECT d; FitInside(sw, sh, W, H, &d);
    float c[12] = {};
    c[0] = (float)src.left; c[1] = (float)src.top;
    c[2] = (float)sw / (d.right - d.left); c[3] = (float)sh / (d.bottom - d.top);
    c[4] = (float)texW; c[5] = (float)texH; c[6] = (float)d.left; c[7] = (float)d.top;
    // average the source pixels under each camera pixel, so small text stays readable
    for (int i = 0; i < 2; i++) { float n = ceilf(c[2 + i] - 0.01f); c[8 + i] = n < 1 ? 1 : n > 4 ? 4 : n; }
    ctx->UpdateSubresource(cb, 0, nullptr, c, 0, 0);
    float black[4] = {0, 0, 0, 1};
    ctx->ClearRenderTargetView(rtv, black);
    ctx->OMSetRenderTargets(1, &rtv, nullptr);
    D3D11_VIEWPORT vp = {(float)d.left, (float)d.top, (float)(d.right - d.left), (float)(d.bottom - d.top), 0, 1};
    ctx->RSSetViewports(1, &vp);
    ctx->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
    ctx->VSSetShader(vs, nullptr, 0); ctx->PSSetShader(ps, nullptr, 0);
    ctx->PSSetConstantBuffers(0, 1, &cb); ctx->PSSetSamplers(0, 1, &samp); ctx->PSSetShaderResources(0, 1, &v);
    // the triangle winds clockwise or not depending on the driver's defaults: don't cull it
    static ID3D11RasterizerState* rs = nullptr; static ID3D11Device* rsDev = nullptr;
    if (!rs || rsDev != dev) { D3D11_RASTERIZER_DESC r = {}; r.FillMode = D3D11_FILL_SOLID; r.CullMode = D3D11_CULL_NONE; r.DepthClipEnable = TRUE; rs = nullptr; dev->CreateRasterizerState(&r, &rs); rsDev = dev; }
    ctx->RSSetState(rs);
    ctx->Draw(3, 0);
    ID3D11ShaderResourceView* none = nullptr; ctx->PSSetShaderResources(0, 1, &none);
    ctx->CopyResource(stage, rt);
    D3D11_MAPPED_SUBRESOURCE m;
    if (FAILED(hr = ctx->Map(stage, 0, D3D11_MAP_READ, 0, &m))) return hr;
    for (int y = 0; y < H; y++) {
        const uint8_t* s = (const uint8_t*)m.pData + (size_t)y * m.RowPitch; uint8_t* o = bgr + (size_t)y * W * 3;
        for (int x = 0; x < W; x++, s += 4, o += 3) { o[0] = s[0]; o[1] = s[1]; o[2] = s[2]; }
    }
    ctx->Unmap(stage, 0);
    return S_OK;
}

HRESULT WgcCapture::Start(HWND hwnd) {
    Stop();
    HRESULT hr = InitDevice();
    if (FAILED(hr)) return hr;
    if (!rtDev) {
        step = "CreateDirect3D11DeviceFromDXGIDevice";
        typedef HRESULT (WINAPI *Fn)(IUnknown*, IInspectable**);
        auto f = (Fn)(void*)GetProcAddress(GetModuleHandleW(L"d3d11.dll"), "CreateDirect3D11DeviceFromDXGIDevice");
        if (!f) return E_NOTIMPL;
        IUnknown* dx = nullptr; IInspectable* in = nullptr;
        if (FAILED(hr = dev->QueryInterface(IID_DxgiDevice, (void**)&dx))) return hr;
        hr = f(dx, &in); dx->Release();
        if (FAILED(hr)) return hr;
        hr = in->QueryInterface(IID_RtDevice, (void**)&rtDev); in->Release();
        if (FAILED(hr)) return hr;
    }
    step = "GraphicsCaptureItem factory";
    IItemInterop* interop = nullptr;
    if (FAILED(hr = Factory(L"Windows.Graphics.Capture.GraphicsCaptureItem", IID_ItemInterop, (void**)&interop))) return hr;
    step = "CreateForWindow";
    IRtItem* it = nullptr;
    hr = interop->CreateForWindow(hwnd, IID_Item, (void**)&it); interop->Release();
    if (FAILED(hr)) return hr;
    item = it;
    SizeI sz = {0, 0}; it->get_Size(&sz);
    if (sz.Width < 1 || sz.Height < 1) { Stop(); return E_PENDING; }
    step = "frame pool factory";
    IRtPoolStatics2* st = nullptr;
    if (FAILED(hr = Factory(L"Windows.Graphics.Capture.Direct3D11CaptureFramePool", IID_PoolStatics2, (void**)&st))) { Stop(); return hr; }
    step = "CreateFreeThreaded";
    IRtPool* pl = nullptr;
    hr = st->CreateFreeThreaded(rtDev, kBGRA8, 3, sz, &pl); st->Release();
    if (FAILED(hr)) { Stop(); return hr; }
    pool = pl; poolSize = {sz.Width, sz.Height};
    step = "CreateCaptureSession";
    IRtSession* se = nullptr;
    if (FAILED(hr = pl->CreateCaptureSession(it, &se))) { Stop(); return hr; }
    session = se;
    IRtSessionFlag* fl = nullptr;       // no mouse pointer; no yellow frame (Windows 11). Fine if refused.
    if (SUCCEEDED(se->QueryInterface(IID_Session2, (void**)&fl))) { cursorOff = SUCCEEDED(fl->put_Flag(0)); fl->Release(); }
    if (SUCCEEDED(se->QueryInterface(IID_Session3, (void**)&fl))) { borderOff = SUCCEEDED(fl->put_Flag(0)); fl->Release(); }
    step = "StartCapture";
    if (FAILED(hr = se->StartCapture())) { Stop(); return hr; }
    step = "running"; target = hwnd;
    return S_OK;
}

bool WgcCapture::Poll() {
    if (!pool) return false;
    IRtPool* pl = (IRtPool*)pool;
    IRtFrame *f = nullptr, *newer = nullptr;
    while (SUCCEEDED(pl->TryGetNextFrame(&newer)) && newer) {     // keep only the newest
        if (f) { IUnknown* u = f; CloseAndRelease(u); }
        f = newer; newer = nullptr;
    }
    if (!f) return false;
    SizeI cs = {0, 0}; f->get_ContentSize(&cs);
    bool ok = false;
    IInspectable* surf = nullptr;
    if (SUCCEEDED(f->get_Surface(&surf)) && surf) {
        IDxgiAccess* a = nullptr; ID3D11Texture2D* tex = nullptr;
        if (SUCCEEDED(surf->QueryInterface(IID_DxgiAccess, (void**)&a))) { a->GetInterface(IID_Tex2D, (void**)&tex); a->Release(); }
        if (tex) {
            D3D11_TEXTURE2D_DESC d; tex->GetDesc(&d);
            D3D11_TEXTURE2D_DESC c = {}; if (copy) copy->GetDesc(&c);
            if (!copy || c.Width != d.Width || c.Height != d.Height) {
                Rel(copyView); Rel(copy);
                d.BindFlags = D3D11_BIND_SHADER_RESOURCE; d.MiscFlags = 0; d.CPUAccessFlags = 0; d.Usage = D3D11_USAGE_DEFAULT;
                if (SUCCEEDED(dev->CreateTexture2D(&d, nullptr, &copy))) dev->CreateShaderResourceView(copy, nullptr, &copyView);
            }
            if (copyView) { ctx->CopyResource(copy, tex); content = {cs.Width, cs.Height}; ok = true; }
            tex->Release();
        }
        surf->Release();
    }
    IUnknown* u = f; CloseAndRelease(u);
    if (cs.Width > 0 && cs.Height > 0 && (cs.Width != poolSize.cx || cs.Height != poolSize.cy)) {
        pl->Recreate(rtDev, kBGRA8, 3, cs); poolSize = {cs.Width, cs.Height};
        ok = false;                                                // this one may be cut off; the next is right
    }
    return ok;
}

HRESULT WgcCapture::Render(const SlideWindow& w, int W, int H, uint8_t* bgr) {
    if (!copyView) return E_PENDING;
    RECT fr; POINT o;
    if (FAILED(DwmGetWindowAttribute(w.hwnd, DWMWA_EXTENDED_FRAME_BOUNDS, &fr, sizeof fr))) GetWindowRect(w.hwnd, &fr);
    o.x = fr.left; o.y = fr.top;
    RECT s;
    if (!SlideRect(w, o, &s)) return E_FAIL;
    if (s.left < 0) s.left = 0;
    if (s.top < 0) s.top = 0;
    if (s.right > content.cx) s.right = content.cx;
    if (s.bottom > content.cy) s.bottom = content.cy;
    D3D11_TEXTURE2D_DESC d; copy->GetDesc(&d);
    return RenderTexture(copyView, d.Width, d.Height, s, W, H, bgr);
}

void WgcCapture::Stop() {
    CloseAndRelease(session); CloseAndRelease(pool); Rel(item);
    Rel(copyView); Rel(copy); target = 0;
}

void WgcCapture::Shutdown() {
    Stop(); CloseAndRelease(rtDev);
    Rel(rtv); Rel(rt); Rel(stage); Rel(cb); Rel(samp); Rel(ps); Rel(vs);
    Rel(ctx); Rel(dev);
}

// =============================================================================
GdiCapture::~GdiCapture() {
    if (capBmp) { SelectObject(capDC, capOld); DeleteObject(capBmp); }
    if (outBmp) { SelectObject(outDC, outOld); DeleteObject(outBmp); }
    if (capDC) DeleteDC(capDC);
    if (outDC) DeleteDC(outDC);
}

bool GdiCapture::Grab(const SlideWindow& w, int W, int H, uint8_t* bgr) {
    RECT r, s;
    if (!GetWindowRect(w.hwnd, &r)) return false;
    POINT o = {r.left, r.top};
    int ww = r.right - r.left, wh = r.bottom - r.top;
    if (ww < 2 || wh < 2 || !SlideRect(w, o, &s)) return false;
    if (s.left < 0) s.left = 0;
    if (s.top < 0) s.top = 0;
    if (s.right > ww) s.right = ww;
    if (s.bottom > wh) s.bottom = wh;
    if (!capDC) { capDC = CreateCompatibleDC(nullptr); outDC = CreateCompatibleDC(nullptr); }
    if (!capBmp || ww > capW || wh > capH) {
        if (capBmp) { SelectObject(capDC, capOld); DeleteObject(capBmp); }
        capW = ww > capW ? ww : capW; capH = wh > capH ? wh : capH;
        HDC sc = GetDC(nullptr); capBmp = CreateCompatibleBitmap(sc, capW, capH); ReleaseDC(nullptr, sc);
        capOld = SelectObject(capDC, capBmp);
    }
    if (!outBmp || outW != W || outH != H) {
        if (outBmp) { SelectObject(outDC, outOld); DeleteObject(outBmp); }
        BITMAPINFO bi = {}; bi.bmiHeader.biSize = sizeof bi.bmiHeader; bi.bmiHeader.biWidth = W; bi.bmiHeader.biHeight = -H;
        bi.bmiHeader.biPlanes = 1; bi.bmiHeader.biBitCount = 24;
        outBmp = CreateDIBSection(outDC, &bi, DIB_RGB_COLORS, &bits, nullptr, 0); outOld = SelectObject(outDC, outBmp); outW = W; outH = H;
    }
    if (!PrintWindow(w.hwnd, capDC, 2 /* PW_RENDERFULLCONTENT */)) return false;
    RECT d; FitInside(s.right - s.left, s.bottom - s.top, W, H, &d);
    PatBlt(outDC, 0, 0, W, H, BLACKNESS);
    SetStretchBltMode(outDC, HALFTONE); SetBrushOrgEx(outDC, 0, 0, nullptr);
    StretchBlt(outDC, d.left, d.top, d.right - d.left, d.bottom - d.top, capDC, s.left, s.top, s.right - s.left, s.bottom - s.top, SRCCOPY);
    GdiFlush();
    memcpy(bgr, bits, (size_t)W * H * 3);
    return true;
}
