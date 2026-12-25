// pptcapture.dll - the part of PPTCam that PureBasic can't easily do itself.
// Call pcGrab and pcStop from one thread only.
#include "capture.h"
#include <mmsystem.h>
#include <stdio.h>
#include <string>
#define API extern "C" __declspec(dllexport)

static WgcCapture gNew; static GdiCapture gBackup;
static HWND gCur; static ULONGLONG gRetry; static HRESULT gHr; static bool gReady, gFast; static volatile int gMethod;

static bool AllBlack(const uint8_t* p, size_t n) { for (size_t i = 0; i < n; i += 97) if (p[i] > 12) return false; return true; }

// Copies the slide into a top-down 24-bit W x H buffer.
//   1 = new picture   2 = new picture, but all black   0 = nothing new yet   -1 = couldn't capture
API int pcGrab(HWND hwnd, HWND pane, HWND scroll, double aspect, int W, int H, void* out, int waitMs) {
    if (!gReady) {
        gReady = true; CoInitializeEx(nullptr, COINIT_MULTITHREADED);
        typedef HANDLE (WINAPI *Ctx)(HANDLE);
        if (auto f = (Ctx)(void*)GetProcAddress(GetModuleHandleW(L"user32.dll"), "SetThreadDpiAwarenessContext")) f((HANDLE)(INT_PTR)-4);   // real pixels
    }
    if (!gFast) { timeBeginPeriod(1); gFast = true; }
    SlideWindow w; w.hwnd = hwnd; w.pane = pane; w.scroll = scroll; w.aspect = aspect;
    if (hwnd != gCur) { gNew.Stop(); gCur = hwnd; gRetry = 0; }
    if (!gNew.Running() && GetTickCount64() >= gRetry) {
        gHr = gNew.Start(hwnd); gRetry = GetTickCount64() + 5000;
        if (gHr == DXGI_ERROR_DEVICE_REMOVED || gHr == DXGI_ERROR_DEVICE_RESET) gNew.Shutdown();
    }
    if (gNew.Running()) {
        gMethod = 1;
        ULONGLONG end = GetTickCount64() + waitMs;
        while (!gNew.Poll()) { if (GetTickCount64() >= end) return 0; Sleep(1); }
        gHr = gNew.Render(w, W, H, (uint8_t*)out);
        if (FAILED(gHr)) { if (gHr == DXGI_ERROR_DEVICE_REMOVED || gHr == DXGI_ERROR_DEVICE_RESET) { gNew.Shutdown(); gRetry = 0; } return -1; }
    } else {
        gMethod = 2;
        if (!gBackup.Grab(w, W, H, (uint8_t*)out)) return -1;
    }
    return AllBlack((uint8_t*)out, (size_t)W * H * 3) ? 2 : 1;
}

API void pcStop() { gNew.Stop(); gCur = 0; gMethod = 0; if (gFast) { timeEndPeriod(1); gFast = false; } }

API int pcMethod() { return gMethod; }      // 0 = idle, 1 = new method, 2 = backup method

API void pcReport(wchar_t* buf, int chars) {
    swprintf(buf, chars, L"capture: %hs, result 0x%08lX, border off %d, pointer off %d", gNew.step, (unsigned long)gHr, gNew.borderOff, gNew.cursorOff);
}

// Names of programs, other than PowerPoint, that Windows says are using a real webcam right now.
API int pcWebcamUsers(wchar_t* buf, int chars) {
    std::wstring res;
    const wchar_t* roots[] = {L"Software\\Microsoft\\Windows\\CurrentVersion\\CapabilityAccessManager\\ConsentStore\\webcam",
                              L"Software\\Microsoft\\Windows\\CurrentVersion\\CapabilityAccessManager\\ConsentStore\\webcam\\NonPackaged"};
    for (auto root : roots) {
        HKEY k; if (RegOpenKeyExW(HKEY_CURRENT_USER, root, 0, KEY_READ, &k)) continue;
        for (DWORD i = 0;; i++) {
            wchar_t n[512]; DWORD len = 512; if (RegEnumKeyExW(k, i, n, &len, 0, 0, 0, 0)) break;
            ULONGLONG a = 0, b = 1; DWORD s = 8;
            if (RegGetValueW(k, n, L"LastUsedTimeStart", RRF_RT_ANY, 0, &a, &s)) continue;
            s = 8; if (RegGetValueW(k, n, L"LastUsedTimeStop", RRF_RT_ANY, 0, &b, &s)) continue;
            if (!a || b) continue;                                   // finished using it
            std::wstring name = n;
            size_t p = name.rfind(L'#');
            if (p != std::wstring::npos) {
                name = name.substr(p + 1);
                if (name.size() > 4 && !_wcsicmp(name.c_str() + name.size() - 4, L".exe")) name.resize(name.size() - 4);
            } else if ((p = name.find(L'_')) != std::wstring::npos) name.resize(p);
            if (!_wcsicmp(name.c_str(), L"POWERPNT")) continue;
            if (name.find(L"MSTeams") != std::wstring::npos || !_wcsicmp(name.c_str(), L"ms-teams")) name = L"Teams";
            else if (name == L"msedge") name = L"Edge"; else if (name == L"chrome") name = L"Chrome";
            if (res.find(name) != std::wstring::npos) continue;
            if (!res.empty()) res += L" and ";
            res += name;
        }
        RegCloseKey(k);
    }
    lstrcpynW(buf, res.c_str(), chars);
    return res.empty() ? 0 : 1;
}
