#!/bin/sh
# Builds pptcapture.dll (64-bit) with MinGW-w64.
set -e
cd "$(dirname "$0")"
x86_64-w64-mingw32-g++ -std=c++17 -O2 -Wall -Wno-non-virtual-dtor -DWINVER=0x0A00 -D_WIN32_WINNT=0x0A00 \
  -shared -static -s -o pptcapture.dll pptcapture.cpp capture.cpp -ld3d11 -ldxgi -ldwmapi -lgdi32 -lole32 -luuid -lwinmm -ladvapi32
