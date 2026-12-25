// Window capture for PPTCam.
//   WgcCapture - Windows.Graphics.Capture (Windows 10 2004 and later): Windows hands us each new frame
//   GdiCapture - PrintWindow, the way SlideCam does it, kept for comparison and as a fallback
// Both deliver the slide as top-down BGR24, scaled to the camera size, with black bars if the shapes differ.
#pragma once
#include <windows.h>
#include <d3d11.h>
#include <stdint.h>

struct SlideWindow {            // what to capture
    HWND hwnd = 0;
    HWND pane = 0, scroll = 0;  // only for a show that runs in a window
    double aspect = 16.0 / 9.0; // slide width / height
};

// Where the slide is, in pixels from the top-left of the captured picture.
bool SlideRect(const SlideWindow& w, POINT origin, RECT* out);

class WgcCapture {
public:
    ~WgcCapture() { Shutdown(); }
    HRESULT Start(HWND hwnd);
    void Stop();
    void Shutdown();
    bool Running() const { return session != nullptr; }
    bool Poll();                                   // true if a newer frame arrived
    HRESULT Render(const SlideWindow& w, int W, int H, uint8_t* bgr);
    HRESULT InitDevice();                          // public so the scaler can be tested by itself
    HRESULT RenderTexture(ID3D11ShaderResourceView* v, int texW, int texH, RECT src, int W, int H, uint8_t* bgr);
    ID3D11Device* Device() { return dev; }
    const char* step = "";                         // last thing attempted, for the report
    int borderOff = -1, cursorOff = -1;
private:
    HRESULT EnsureTarget(int W, int H);
    ID3D11Device* dev = nullptr; ID3D11DeviceContext* ctx = nullptr;
    ID3D11VertexShader* vs = nullptr; ID3D11PixelShader* ps = nullptr;
    ID3D11SamplerState* samp = nullptr; ID3D11Buffer* cb = nullptr;
    ID3D11Texture2D *rt = nullptr, *stage = nullptr, *copy = nullptr;
    ID3D11RenderTargetView* rtv = nullptr; ID3D11ShaderResourceView* copyView = nullptr;
    int rtW = 0, rtH = 0;
    IUnknown* rtDev = nullptr; IUnknown* item = nullptr; IUnknown* pool = nullptr; IUnknown* session = nullptr;
    SIZE poolSize = {0, 0}, content = {0, 0};
    HWND target = 0;
};

class GdiCapture {
public:
    ~GdiCapture();
    bool Grab(const SlideWindow& w, int W, int H, uint8_t* bgr);
private:
    HDC capDC = 0, outDC = 0; HBITMAP capBmp = 0, outBmp = 0; HGDIOBJ capOld = 0, outOld = 0;
    int capW = 0, capH = 0, outW = 0, outH = 0; void* bits = nullptr;
};
