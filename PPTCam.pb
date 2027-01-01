; =============================================================================
;  PPTCam  -  your PowerPoint slide show as a camera, for Zoom, Teams and Meet
;
;  No deck open      a plain "Starting soon" card
;  A deck is open    a picture of its first slide
;  Slide show runs   the live show, including your video wherever a slide has a Cameo
;
;  PPTCam never opens the webcam: PowerPoint needs it for Cameo.
;
;  softcam.dll     the virtual camera (Softcam, MIT, github.com/tshino/softcam)
;                  Built by this repo's Action.
;  PptCapture.pbi  captures the slide show window. It replaces pptcapture.dll, which was C++.
;
;  Compiler options:  x64, Windows subsystem, "Enable DPI aware" ON,
;                     thread-safe executable ON (always on in PB 6.10+).
;  Put softcam.dll next to PPTCam.exe (or next to this .pb in the IDE).
; =============================================================================

EnableExplicit
UsePNGImageDecoder()

CompilerIf #PB_Compiler_OS <> #PB_OS_Windows
  CompilerError "PPTCam is Windows-only."
CompilerEndIf
CompilerIf #PB_Compiler_Thread = 0
  CompilerError "Enable 'Create threadsafe executable' in Compiler Options."
CompilerEndIf

#APP_NAME    = "PPTCam"
#APP_VERSION = "0.3.1"
#TEST        = #False                    ; #False for the real program: hides the speed line, allows start with Windows
#CAM_CLSID$  = "{E4DCFE16-55D8-4222-B178-DF8C23CA3203}"   ; must match build.yml

#PC_PROCESS_QUERY_LIMITED_INFO = $1000
#PC_DWMWA_CLOAKED = 14
#PC_HALFTONE      = 4
#PC_MOD_NOREPEAT  = $4000
#PC_CTRL_ALT      = $300                 ; Ctrl + Alt, in the high byte of a key choice

XIncludeFile "PptCapture.pbi"

; ---- COM (late-bound IDispatch) ------------------------------------------------
#SC_DISP_METHOD = 1
#SC_DISP_GET    = 2
#SC_DISP_PUT    = 4
#SC_VT_I2       = 2
#SC_VT_I4       = 3
#SC_VT_R4       = 4
#SC_VT_R8       = 5
#SC_VT_BSTR     = 8
#SC_VT_DISPATCH = 9
#SC_VT_BOOL     = 11

#PPT_SHOW_DONE  = 5                      ; ppSlideShowDone: "End of slide show, click to exit"

; ---- IDs --------------------------------------------------------------------
Enumeration Windows
  #WinMain
  #WinNote
EndEnumeration

Enumeration Gadgets
  #GPreview
  #GHead
  #GDetail
  #GSpeed
  #GNextLabel
  #GNextKey
  #GPrevLabel
  #GPrevKey
  #GKeyHint
  #GAutoStart
  #GNoteText
  #GNoteClose
EndEnumeration

Enumeration Images
  #ImgPreview
  #ImgWork
  #ImgTrayWaiting
  #ImgTrayLive
EndEnumeration

Enumeration Fonts
  #FontHead
  #FontCard
EndEnumeration

Enumeration MenuItems
  #MiShow
  #MiDetails
  #MiQuit
EndEnumeration

#MenuTray     = 0
#TrayIcon     = 0
#TimerPreview = 1
#TimerDetect  = 2

Enumeration #PB_Event_FirstCustomValue
  #EvRemote
  #EvSlideKey
EndEnumeration

#CMD_SHOW = 1
#CMD_QUIT = 2
#CMD_NEXT = 3
#CMD_PREV = 4

#KEY_NEXT = 1                            ; hotkey ids
#KEY_PREV = 2
#DEFAULT_NEXT = $22                      ; Page Down and Page Up, what most clickers send
#DEFAULT_PREV = $21

#VIEW_CARD  = 0
#VIEW_TITLE = 1
#VIEW_LIVE  = 2

; ---- Prototypes -------------------------------------------------------------
PrototypeC.i scCreateCameraProto(width.l, height.l, framerate.f)
PrototypeC   scDeleteCameraProto(camera.i)
PrototypeC   scSendFrameProto(camera.i, *bits)
PrototypeC.l scIsConnectedProto(camera.i)               ; C++ bool -> low byte only

Prototype.l  DwmGetWindowAttributeProto(hwnd.i, attr.l, *value, size.l)
Prototype.l  QueryFullProcessImageNameProto(hProcess.i, flags.l, *buffer, *size)
Prototype.l  GetLastInputInfoProto(*info)
Prototype.l  CoInitExProto(reserved.i, flags.l)
Prototype.l  ClsidFromProgIdProto(progId.i, *clsid)
Prototype.l  GetActiveObjectProto(*clsid, reserved.i, *ppunk)
Prototype.l  VariantClearProto(*v)
Prototype.i  SysAllocStringProto(*text)
Prototype    SysFreeStringProto(bstr.i)

Interface SCDisp Extends IUnknown
  GetTypeInfoCount.l(*count)
  GetTypeInfo.l(index, lcid, *info)
  GetIDsOfNames.l(*riid, *names, count, lcid, *ids)
  Invoke.l(id, *riid, lcid, flags, *params, *result, *excep, *argErr)
EndInterface

Structure SCVariant
  vt.w
  r1.w
  r2.w
  r3.w
  StructureUnion
    llVal.q
    lVal.l
    iVal.w
    fltVal.f
    dblVal.d
    boolVal.w
    ptr.i
  EndStructureUnion
  pad.i
EndStructure

Structure SCDispParams
  rgvarg.i
  rgdispidNamedArgs.i
  cArgs.l
  cNamedArgs.l
EndStructure

Structure SCGuid
  d1.l
  d2.w
  d3.w
  d4.a[8]
EndStructure

Structure SCArgs
  v.SCVariant[4]
EndStructure

Structure LastInput
  cbSize.l
  dwTime.l
EndStructure

; ---- Globals ----------------------------------------------------------------
Global scCreateCamera.scCreateCameraProto
Global scDeleteCamera.scDeleteCameraProto
Global scSendFrame.scSendFrameProto
Global scIsConnected.scIsConnectedProto
Global DwmGetAttr.DwmGetWindowAttributeProto
Global QueryImageName.QueryFullProcessImageNameProto
Global LastInputInfo.GetLastInputInfoProto
Global CoInitEx.CoInitExProto, ClsidFromProgId.ClsidFromProgIdProto
Global GetActiveObj.GetActiveObjectProto, VariantClr.VariantClearProto
Global SysAllocStr.SysAllocStringProto, SysFreeStr.SysFreeStringProto

Global gIIDNull.SCGuid
Global gIIDDispatch.SCGuid
gIIDDispatch\d1 = $00020400
gIIDDispatch\d4[0] = $C0
gIIDDispatch\d4[7] = $46

Global gSoftcamLib, gCam, gSoftcamPath$
Global gOutW = 1280, gOutH = 720, gFps = 30
Global gFrameSize = gOutW * gOutH * 3
Global gStopFlag, gThread, gConnected
Global gCmdMsg                          ; registered message for the command-line switches
Global gS.f = 1.0                       ; layout scale from the user's font size
Global gPrevW = 400, gPrevH = 225       ; preview image size in real pixels
Global gMutex = CreateMutex()           ; guards the picture buffers
Global gOutBmi.BITMAPINFO
Global *gFrame, *gTitle, *gCard         ; top-down 24-bit pictures: last sent, first slide, "Starting soon"
Global gHaveTitle
Global gView = #VIEW_CARD
Global gWindowOpen                      ; the PPTCam window is on screen, so keep its preview moving
Global gPrefsFile$, gFirstRun

; slide keys: low byte = virtual key, high byte = MOD_ flags, 0 = none
Global gNextKey = #DEFAULT_NEXT, gPrevKey = #DEFAULT_PREV, gKeysOn
Global NewList gKeyNames.s()
Global NewList gKeyCodes.l()

; the slide show (written by the main thread, read by the camera thread)
Global gTarget.i                        ; the window the audience would see
Global gPane.i, gScroll.i               ; only for a show that runs in a window
Global gAspect.d = 16.0 / 9.0           ; slide width / height
Global gShowDone                        ; at the black "End of slide show" screen

; found by the window search
Global gFoundHwnd.i, gFoundWindowed

; the open deck
Global gDeckKey$, gDeckFirst, gDeckMisses, gLastExport.q
Global gShowSince.q, gWarned, gTick

; speed, counted by the camera thread
Global gSent, gNew, gCaptureSum.d, gCaptureMax.d
Global gSpeed$

Declare UpdateUi()
Declare.s SpeedText()
Declare ApplyKeys()
Declare.s ClassOf(hwnd)

; =============================================================================
;  API loading
; =============================================================================
Procedure LoadApis()
  Protected lib
  lib = OpenLibrary(#PB_Any, "user32.dll")
  If lib
    LastInputInfo = GetFunction(lib, "GetLastInputInfo")
  EndIf
  lib = OpenLibrary(#PB_Any, "dwmapi.dll")
  If lib
    DwmGetAttr = GetFunction(lib, "DwmGetWindowAttribute")
  EndIf
  lib = OpenLibrary(#PB_Any, "kernel32.dll")
  If lib
    QueryImageName = GetFunction(lib, "QueryFullProcessImageNameW")
  EndIf
  lib = OpenLibrary(#PB_Any, "ole32.dll")
  If lib
    CoInitEx        = GetFunction(lib, "CoInitializeEx")
    ClsidFromProgId = GetFunction(lib, "CLSIDFromProgID")
  EndIf
  lib = OpenLibrary(#PB_Any, "oleaut32.dll")
  If lib
    GetActiveObj = GetFunction(lib, "GetActiveObject")
    VariantClr   = GetFunction(lib, "VariantClear")
    SysAllocStr  = GetFunction(lib, "SysAllocString")
    SysFreeStr   = GetFunction(lib, "SysFreeString")
  EndIf
EndProcedure

; A DLL that belongs next to PPTCam.exe (or next to the source, when run from the IDE)
Procedure.s DllPath(file$)
  Protected path$ = GetPathPart(ProgramFilename()) + file$
  If FileSize(path$) < 0
    path$ = GetPathPart(#PB_Compiler_File) + file$
  EndIf
  If FileSize(path$) < 0
    MessageRequester(#APP_NAME, file$ + " was not found next to PPTCam.exe." + #LF$ + #LF$ +
                                "Keep all of PPTCam's files together, or run the installer again.", #PB_MessageRequester_Error)
    ProcedureReturn ""
  EndIf
  ProcedureReturn path$
EndProcedure

Procedure.i LoadDlls()
  gSoftcamPath$ = DllPath("softcam.dll")
  If gSoftcamPath$ = ""
    ProcedureReturn #False
  EndIf
  gSoftcamLib = OpenLibrary(#PB_Any, gSoftcamPath$)
  If gSoftcamLib
    scCreateCamera = GetFunction(gSoftcamLib, "scCreateCamera")
    scDeleteCamera = GetFunction(gSoftcamLib, "scDeleteCamera")
    scSendFrame    = GetFunction(gSoftcamLib, "scSendFrame")
    scIsConnected  = GetFunction(gSoftcamLib, "scIsConnected")
  EndIf

  If scCreateCamera = 0 Or scDeleteCamera = 0 Or scSendFrame = 0 Or scIsConnected = 0
    MessageRequester(#APP_NAME, "One of PPTCam's files couldn't be loaded. Please run the installer again.", #PB_MessageRequester_Error)
    ProcedureReturn #False
  EndIf
  ProcedureReturn #True
EndProcedure

; The camera DLL path Windows has registered for the PPTCam camera ("" if none)
Procedure.s RegisteredCameraPath()
  Protected key.i, type.l, size.l = 2048, path$
  Protected *buf = AllocateMemory(2050)
  If RegOpenKeyEx_(#HKEY_CLASSES_ROOT, "CLSID\" + #CAM_CLSID$ + "\InprocServer32", 0, #KEY_READ, @key) = #ERROR_SUCCESS
    If RegQueryValueEx_(key, 0, 0, @type, *buf, @size) = #ERROR_SUCCESS
      path$ = PeekS(*buf)
    EndIf
    RegCloseKey_(key)
  EndIf
  FreeMemory(*buf)
  ProcedureReturn path$
EndProcedure

; Registered, and pointing at a softcam.dll that still exists
Procedure.i CameraIsRegistered()
  Protected path$ = RegisteredCameraPath()
  ProcedureReturn Bool(path$ <> "" And FileSize(path$) > 0)
EndProcedure

; Register this folder's softcam.dll (Windows asks for permission once). Returns #True when it worked.
Procedure.i RegisterCamera()
  Protected sei.SHELLEXECUTEINFO, verb$ = "runas", file$ = "regsvr32.exe"
  Protected params$ = "/s " + Chr(34) + gSoftcamPath$ + Chr(34)
  sei\cbSize       = SizeOf(SHELLEXECUTEINFO)
  sei\fMask        = #SEE_MASK_NOCLOSEPROCESS
  sei\lpVerb       = @verb$
  sei\lpFile       = @file$
  sei\lpParameters = @params$
  sei\nShow        = #SW_HIDE
  If ShellExecuteEx_(@sei)
    If sei\hProcess
      WaitForSingleObject_(sei\hProcess, 20000)
      CloseHandle_(sei\hProcess)
    EndIf
  EndIf
  ProcedureReturn CameraIsRegistered()
EndProcedure

; Not installed with Setup, or the folder moved: offer to set up the camera
Procedure OfferCameraSetup()
  Protected msg$
  If CameraIsRegistered()
    ProcedureReturn
  EndIf
  If RegisteredCameraPath() = ""
    msg$ = "PPTCam needs to add its camera to Windows once, so Zoom and other apps can see it."
  Else
    msg$ = "The PPTCam camera was set up from a folder that has moved or been deleted." + #LF$ +
           "Set it up again from this folder?"
  EndIf
  msg$ + #LF$ + #LF$ + "Windows will ask for permission. Set it up now?"
  If MessageRequester(#APP_NAME, msg$, #PB_MessageRequester_YesNo | #PB_MessageRequester_Info) = #PB_MessageRequester_Yes
    If RegisterCamera()
      MessageRequester(#APP_NAME, "Done. The camera is called " + Chr(34) + "PPTCam" + Chr(34) + "." + #LF$ +
                                  "Restart Zoom (or any app that was open) to see it.", #PB_MessageRequester_Info)
    Else
      MessageRequester(#APP_NAME, "The camera wasn't set up (permission declined?)." + #LF$ +
                                  "Restart PPTCam to try again.", #PB_MessageRequester_Warning)
    EndIf
  EndIf
EndProcedure

; =============================================================================
;  IDispatch helpers (PowerPoint automation)
; =============================================================================
Procedure.l DispInvoke(obj, name$, flags.l, *res.SCVariant, argc.l = 0, argVal.l = 0)
  Protected d.SCDisp, id.l, pName.i, hr.l, named.l = -3
  Protected dp.SCDispParams, arg.SCVariant
  If obj = 0
    ProcedureReturn -1
  EndIf
  d = obj
  pName = @name$
  hr = d\GetIDsOfNames(@gIIDNull, @pName, 1, 0, @id)
  If hr <> 0
    ProcedureReturn hr
  EndIf
  If argc > 0
    arg\vt = #SC_VT_I4
    arg\lVal = argVal
    dp\rgvarg = @arg
    dp\cArgs = 1
    If flags = #SC_DISP_PUT
      dp\rgdispidNamedArgs = @named
      dp\cNamedArgs = 1
    EndIf
  EndIf
  If *res
    FillMemory(*res, SizeOf(SCVariant), 0)
  EndIf
  hr = d\Invoke(id, @gIIDNull, 0, flags, @dp, *res, 0, 0)
  ProcedureReturn hr
EndProcedure

Procedure Rel(obj)
  Protected d.SCDisp
  If obj
    d = obj
    d\Release()
  EndIf
EndProcedure

; property or method that returns an object (caller releases it)
Procedure.i DispObj(obj, name$, argc.l = 0, argVal.l = 0)
  Protected v.SCVariant
  If DispInvoke(obj, name$, #SC_DISP_METHOD | #SC_DISP_GET, @v, argc, argVal) = 0
    If v\vt = #SC_VT_DISPATCH
      ProcedureReturn v\ptr
    EndIf
    VariantClr(@v)
  EndIf
  ProcedureReturn 0
EndProcedure

Procedure.d DispNum(obj, name$)
  Protected v.SCVariant, r.d
  If DispInvoke(obj, name$, #SC_DISP_GET, @v) = 0
    Select v\vt
      Case #SC_VT_I2   : r = v\iVal
      Case #SC_VT_I4   : r = v\lVal
      Case #SC_VT_R4   : r = v\fltVal
      Case #SC_VT_R8   : r = v\dblVal
      Case #SC_VT_BOOL : r = v\boolVal
    EndSelect
    VariantClr(@v)
  EndIf
  ProcedureReturn r
EndProcedure

Procedure.l DispCall(obj, name$, argc.l = 0, argVal.l = 0)
  Protected v.SCVariant, hr.l
  hr = DispInvoke(obj, name$, #SC_DISP_METHOD, @v, argc, argVal)
  VariantClr(@v)
  ProcedureReturn hr
EndProcedure

Procedure.s DispText(obj, name$)
  Protected v.SCVariant, r$
  If DispInvoke(obj, name$, #SC_DISP_GET, @v) = 0
    If v\vt = #SC_VT_BSTR And v\ptr
      r$ = PeekS(v\ptr)
    EndIf
    VariantClr(@v)
  EndIf
  ProcedureReturn r$
EndProcedure

; The running PowerPoint, or 0
Procedure.i PptApp()
  Protected clsid.SCGuid, unk, disp, hr.l, prog$ = "PowerPoint.Application"
  Protected u.SCDisp
  If ClsidFromProgId = 0 Or GetActiveObj = 0
    ProcedureReturn 0
  EndIf
  If ClsidFromProgId(@prog$, @clsid) <> 0
    ProcedureReturn 0                    ; PowerPoint not installed
  EndIf
  hr = GetActiveObj(@clsid, 0, @unk)
  If hr <> 0 Or unk = 0
    ProcedureReturn 0                    ; not running (or running as admin while we aren't)
  EndIf
  u = unk
  u\QueryInterface(@gIIDDispatch, @disp)
  u\Release()
  ProcedureReturn disp
EndProcedure

; The running slide show window (caller releases), or 0
Procedure.i PptShowWindow()
  Protected app, wins, win
  app = PptApp()
  If app
    wins = DispObj(app, "SlideShowWindows")
    If wins
      If DispNum(wins, "Count") >= 1
        win = DispObj(wins, "Item", 1, 1)
      EndIf
      Rel(wins)
    EndIf
    Rel(app)
  EndIf
  ProcedureReturn win
EndProcedure

; Slide width / height of the running show (0 if unknown)
Procedure.d PptAspect()
  Protected win, pres, ps, w.d, h.d, r.d
  win = PptShowWindow()
  If win
    pres = DispObj(win, "Presentation")
    ps = DispObj(pres, "PageSetup")
    w = DispNum(ps, "SlideWidth")
    h = DispNum(ps, "SlideHeight")
    If w > 0 And h > 0 : r = w / h : EndIf
    Rel(ps) : Rel(pres) : Rel(win)
  EndIf
  ProcedureReturn r
EndProcedure

; ppSlideShowRunning = 1 ... ppSlideShowDone = 5, 0 if PowerPoint is too busy to say
Procedure.i PptState()
  Protected win, view, r
  win = PptShowWindow()
  If win
    view = DispObj(win, "View")
    r = Int(DispNum(view, "State"))
    Rel(view) : Rel(win)
  EndIf
  ProcedureReturn r
EndProcedure

; Next or previous step of the running show, whichever app is in front
Procedure StepSlide(forward)
  Protected win, view
  If forward And PptState() = #PPT_SHOW_DONE
    ProcedureReturn                        ; at the end already: one more press shouldn't close the show
  EndIf
  win = PptShowWindow()
  If win
    view = DispObj(win, "View")
    If view
      If forward
        DispCall(view, "Next")
      Else
        DispCall(view, "Previous")
      EndIf
      Rel(view)
    EndIf
    Rel(win)
  EndIf
EndProcedure

; Does the running show have a Cameo on any slide? PowerPoint names them "Camera 1", "Camera 8" and so on.
Procedure.i ShowHasCameo()
  Protected win, pres, slides, sl, shapes, sh, i, j, n, m, n$, found
  win = PptShowWindow()
  If win = 0
    ProcedureReturn #False
  EndIf
  pres = DispObj(win, "Presentation")
  slides = DispObj(pres, "Slides")
  n = Int(DispNum(slides, "Count"))
  If n > 200 : n = 200 : EndIf
  For i = 1 To n
    sl = DispObj(slides, "Item", 1, i)
    shapes = DispObj(sl, "Shapes")
    m = Int(DispNum(shapes, "Count"))
    If m > 50 : m = 50 : EndIf
    For j = 1 To m
      sh = DispObj(shapes, "Item", 1, j)
      n$ = DispText(sh, "Name")
      Rel(sh)
      If FindString(n$, "Camera", 1, #PB_String_NoCase) Or FindString(n$, "Cameo", 1, #PB_String_NoCase)
        found = #True
        Break
      EndIf
    Next
    Rel(shapes) : Rel(sl)
    If found
      Break
    EndIf
  Next
  Rel(slides) : Rel(pres) : Rel(win)
  ProcedureReturn found
EndProcedure

; Slide.Export(file, "PNG", width, height)
Procedure.i ExportSlide(sl, file$, w, h)
  Protected d.SCDisp, id.l, pName.i, name$ = "Export", type$ = "PNG", hr.l
  Protected dp.SCDispParams, a.SCArgs, v.SCVariant
  If sl = 0 Or SysAllocStr = 0
    ProcedureReturn #False
  EndIf
  d = sl
  pName = @name$
  If d\GetIDsOfNames(@gIIDNull, @pName, 1, 0, @id) <> 0
    ProcedureReturn #False
  EndIf
  a\v[0]\vt = #SC_VT_I4   : a\v[0]\lVal = h          ; automation takes arguments last to first
  a\v[1]\vt = #SC_VT_I4   : a\v[1]\lVal = w
  a\v[2]\vt = #SC_VT_BSTR : a\v[2]\ptr  = SysAllocStr(@type$)
  a\v[3]\vt = #SC_VT_BSTR : a\v[3]\ptr  = SysAllocStr(@file$)
  dp\rgvarg = @a
  dp\cArgs  = 4
  hr = d\Invoke(id, @gIIDNull, 0, #SC_DISP_METHOD, @dp, @v, 0, 0)
  SysFreeStr(a\v[2]\ptr)
  SysFreeStr(a\v[3]\ptr)
  VariantClr(@v)
  ProcedureReturn Bool(hr = 0)
EndProcedure

; =============================================================================
;  Window helpers
; =============================================================================
Procedure.s TitleOf(hwnd)
  Protected len, t$
  len = GetWindowTextLength_(hwnd)
  If len <= 0
    ProcedureReturn ""
  EndIf
  t$ = Space(len + 1)
  GetWindowText_(hwnd, @t$, len + 1)
  ProcedureReturn PeekS(@t$)
EndProcedure

Procedure.s ClassOf(hwnd)
  Protected c$ = Space(256)
  GetClassName_(hwnd, @c$, 256)
  ProcedureReturn PeekS(@c$)
EndProcedure

Procedure.s ExeOf(hwnd)
  Protected pid.l, hProc, size.l = 1024, name$
  Protected *buf = AllocateMemory(2048 + 2)
  GetWindowThreadProcessId_(hwnd, @pid)
  hProc = OpenProcess_(#PC_PROCESS_QUERY_LIMITED_INFO, 0, pid)
  If hProc
    If QueryImageName
      If QueryImageName(hProc, 0, *buf, @size)
        name$ = GetFilePart(PeekS(*buf, size))
      EndIf
    EndIf
    CloseHandle_(hProc)
  EndIf
  FreeMemory(*buf)
  ProcedureReturn name$
EndProcedure

Procedure.i IsCloaked(hwnd)
  Protected cloaked.l
  If DwmGetAttr
    If DwmGetAttr(hwnd, #PC_DWMWA_CLOAKED, @cloaked, 4) = 0
      ProcedureReturn Bool(cloaked <> 0)
    EndIf
  EndIf
  ProcedureReturn #False
EndProcedure

; largest visible descendant with the given class
Global gBestHwnd, gBestArea.q, gBestClass$
Procedure.l EnumBestClassProc(hwnd, lParam)
  Protected r.RECT, area.q
  If IsWindowVisible_(hwnd) And ClassOf(hwnd) = gBestClass$
    GetWindowRect_(hwnd, @r)
    area = (r\right - r\left) * (r\bottom - r\top)
    If area > gBestArea
      gBestHwnd = hwnd : gBestArea = area
    EndIf
  EndIf
  ProcedureReturn #True
EndProcedure

Procedure.i LargestChildOfClass(root, class$)
  gBestHwnd = 0 : gBestArea = 0 : gBestClass$ = class$
  EnumChildWindows_(root, @EnumBestClassProc(), 0)
  ProcedureReturn gBestHwnd
EndProcedure

Procedure.i IsPowerPoint(hwnd)
  ProcedureReturn Bool(LCase(ExeOf(hwnd)) = "powerpnt.exe")
EndProcedure

; =============================================================================
;  Pictures
; =============================================================================
Procedure InitPictures()
  gOutBmi\bmiHeader\biSize        = SizeOf(BITMAPINFOHEADER)
  gOutBmi\bmiHeader\biWidth       = gOutW
  gOutBmi\bmiHeader\biHeight      = -gOutH          ; negative = top-down
  gOutBmi\bmiHeader\biPlanes      = 1
  gOutBmi\bmiHeader\biBitCount    = 24
  gOutBmi\bmiHeader\biCompression = #BI_RGB
  *gFrame = AllocateMemory(gFrameSize)
  *gTitle = AllocateMemory(gFrameSize)
  *gCard  = AllocateMemory(gFrameSize)
EndProcedure

; Copy an image into a camera picture, fitted, with black bars if its shape differs
Procedure.i ImageToPicture(img, *dest)
  Protected screenDC, dc, bmp, old, *bits, src, iw, ih, dw, dh, ok
  iw = ImageWidth(img) : ih = ImageHeight(img)
  If iw < 1 Or ih < 1
    ProcedureReturn #False
  EndIf
  dw = gOutW : dh = gOutH
  If iw * gOutH > ih * gOutW
    dh = ih * gOutW / iw
  Else
    dw = iw * gOutH / ih
  EndIf
  screenDC = GetDC_(0)
  dc  = CreateCompatibleDC_(screenDC)
  bmp = CreateDIBSection_(screenDC, @gOutBmi, #DIB_RGB_COLORS, @*bits, 0, 0)
  ReleaseDC_(0, screenDC)
  If bmp And *bits
    old = SelectObject_(dc, bmp)
    PatBlt_(dc, 0, 0, gOutW, gOutH, #BLACKNESS)
    src = StartDrawing(ImageOutput(img))
    If src
      SetStretchBltMode_(dc, #PC_HALFTONE)
      SetBrushOrgEx_(dc, 0, 0, 0)
      StretchBlt_(dc, (gOutW - dw) / 2, (gOutH - dh) / 2, dw, dh, src, 0, 0, iw, ih, #SRCCOPY)
      StopDrawing()
      GdiFlush_()
      LockMutex(gMutex)
      CopyMemory(*bits, *dest, gFrameSize)
      UnlockMutex(gMutex)
      ok = #True
    EndIf
    SelectObject_(dc, old)
    DeleteObject_(bmp)
  EndIf
  DeleteDC_(dc)
  ProcedureReturn ok
EndProcedure

Procedure MakeCard()
  Protected text$ = "Starting soon"
  LoadFont(#FontCard, "Segoe UI", Int(46 / DesktopResolutionY()))
  If CreateImage(#ImgWork, gOutW, gOutH, 24)
    If StartDrawing(ImageOutput(#ImgWork))
      Box(0, 0, gOutW, gOutH, RGB(28, 32, 40))
      DrawingFont(FontID(#FontCard))
      DrawingMode(#PB_2DDrawing_Transparent)
      DrawText((gOutW - TextWidth(text$)) / 2, (gOutH - TextHeight(text$)) / 2, text$, RGB(232, 234, 237))
      StopDrawing()
    EndIf
    ImageToPicture(#ImgWork, *gCard)
    FreeImage(#ImgWork)
  EndIf
EndProcedure

; =============================================================================
;  Camera thread: sends the right picture, about 30 times a second while someone is watching
; =============================================================================
Procedure CameraThread(*unused)
  Protected *live = AllocateMemory(gFrameSize)
  Protected cur.i, hwnd.i, done, wasDone, haveLive, since.q, last.q, wait.q, r.l, view, watching

  While gStopFlag = #False
    gConnected = Bool((scIsConnected(gCam) & $FF) <> 0)
    watching = Bool(gConnected Or gWindowOpen)
    hwnd = gTarget
    done = gShowDone
    If hwnd And IsWindow_(hwnd) = 0
      hwnd = 0
    EndIf
    If watching = #False
      hwnd = 0                             ; nobody is looking: rest
    EndIf

    If hwnd <> cur Or done <> wasDone      ; start clean, so no old picture slips through
      pcStop()
      cur = hwnd : wasDone = done
      haveLive = #False
      since = ElapsedMilliseconds()
    EndIf

    ; an even beat, then each new picture as soon as it exists
    wait = 32 - (ElapsedMilliseconds() - last)
    If wait > 0 And wait <= 32
      Delay(wait)
    EndIf
    If cur And done = #False And IsIconic_(cur) = 0
      r = pcGrab(cur, gPane, gScroll, gAspect, gOutW, gOutH, *live, 20)
      ; a show opens black for a moment: keep the first slide's picture up until there's something to see
      If r > 0
        gNew + 1
        gCaptureSum + pcRenderMs
        If pcRenderMs > gCaptureMax : gCaptureMax = pcRenderMs : EndIf
      EndIf
      If r = 1 Or (r = 2 And ElapsedMilliseconds() - since > 1500)
        haveLive = #True
      EndIf
    EndIf

    LockMutex(gMutex)
    If haveLive And done = #False
      CopyMemory(*live, *gFrame, gFrameSize) : view = #VIEW_LIVE
    ElseIf gHaveTitle
      CopyMemory(*gTitle, *gFrame, gFrameSize) : view = #VIEW_TITLE
    Else
      CopyMemory(*gCard, *gFrame, gFrameSize) : view = #VIEW_CARD
    EndIf
    UnlockMutex(gMutex)
    gView = view
    last = ElapsedMilliseconds()
    scSendFrame(gCam, *gFrame)             ; only this thread changes *gFrame
    gSent + 1
    If watching = #False
      Delay(200)
    EndIf
  Wend
  pcStop()
  FreeMemory(*live)
EndProcedure

; =============================================================================
;  Watching PowerPoint
; =============================================================================
Procedure.l EnumShowProc(hwnd, lParam)
  Protected c$, t$
  If IsWindowVisible_(hwnd)
    c$ = ClassOf(hwnd)
    If c$ = "screenClass" Or c$ = "PPTFrameClass"
      t$ = TitleOf(hwnd)
      If IsCloaked(hwnd) = #False And IsPowerPoint(hwnd)
        If c$ = "PPTFrameClass" And Left(t$, 21) = "PowerPoint Slide Show"
          gFoundHwnd = hwnd : gFoundWindowed = #True          ; a show in a window wins
          ProcedureReturn #False
        ElseIf c$ = "screenClass" And gFoundHwnd = 0 And FindString(t$, "Presenter", 1, #PB_String_NoCase) = 0
          gFoundHwnd = hwnd
        EndIf
      EndIf
    EndIf
  EndIf
  ProcedureReturn #True
EndProcedure

; Get a picture of the first slide. Only bothers PowerPoint when something has changed.
Procedure CheckDeck()
  Protected app, pres, slides, ps, win, view, sl, tr, i, n, first, editing, hidden
  Protected key$, file$, w, h, a.d, pw.d, ph.d, img, idle.q, li.LastInput, edited, changed, now.q

  app = PptApp()
  pres = DispObj(app, "ActivePresentation")
  slides = DispObj(pres, "Slides")
  n = Int(DispNum(slides, "Count"))
  If n < 1
    Rel(slides) : Rel(pres) : Rel(app)
    gDeckMisses + 1                        ; PowerPoint can be busy for a moment, so don't give up at once
    If gDeckMisses >= 3 And gDeckKey$ <> ""
      gDeckKey$ = ""
      LockMutex(gMutex) : gHaveTitle = #False : UnlockMutex(gMutex)
    EndIf
    ProcedureReturn
  EndIf
  gDeckMisses = 0

  key$ = DispText(pres, "FullName")
  If key$ = "" : key$ = "?" : EndIf
  first = 1
  If n > 50 : n = 50 : EndIf
  For i = 1 To n                           ; the first slide that isn't hidden
    sl = DispObj(slides, "Item", 1, i)
    tr = DispObj(sl, "SlideShowTransition")
    hidden = Int(DispNum(tr, "Hidden"))
    Rel(tr) : Rel(sl)
    If hidden = 0
      first = i
      Break
    EndIf
  Next
  win = DispObj(app, "ActiveWindow")
  view = DispObj(win, "View")
  sl = DispObj(view, "Slide")
  editing = Int(DispNum(sl, "SlideIndex"))
  Rel(sl) : Rel(view) : Rel(win)

  now = ElapsedMilliseconds()
  changed = Bool(key$ <> gDeckKey$ Or first <> gDeckFirst)
  If key$ <> gDeckKey$ And gHaveTitle      ; never show one deck's title for another
    LockMutex(gMutex) : gHaveTitle = #False : UnlockMutex(gMutex)
  EndIf
  If changed = #False And editing = first And now - gLastExport > 4000 And LastInputInfo
    li\cbSize = SizeOf(LastInput)          ; the first slide was being edited, and the typing has stopped
    LastInputInfo(@li)
    idle = (GetTickCount_() - li\dwTime) & $FFFFFFFF
    edited = Bool(idle > 1500 And now - idle > gLastExport And IsPowerPoint(GetForegroundWindow_()))
  EndIf

  If changed Or edited
    ps = DispObj(pres, "PageSetup")
    pw = DispNum(ps, "SlideWidth") : ph = DispNum(ps, "SlideHeight")
    Rel(ps)
    If pw > 0 And ph > 0
      a = pw / ph
      w = gOutW : h = Int(gOutW / a + 0.5)
      If h > gOutH
        h = gOutH : w = Int(gOutH * a + 0.5)
      EndIf
      file$ = GetTemporaryDirectory() + "PPTCam-" + Str(GetCurrentProcessId_()) + ".png"
      sl = DispObj(slides, "Item", 1, first)
      If ExportSlide(sl, file$, w, h)
        img = LoadImage(#PB_Any, file$)
        If img
          If ImageToPicture(img, *gTitle)
            LockMutex(gMutex) : gHaveTitle = #True : UnlockMutex(gMutex)
            gDeckKey$ = key$ : gDeckFirst = first
            gLastExport = ElapsedMilliseconds()
          EndIf
          FreeImage(img)
        EndIf
      EndIf
      Rel(sl)
      DeleteFile(file$)                    ; never leave a copy of the slide behind
    EndIf
  EndIf
  Rel(slides) : Rel(pres) : Rel(app)
EndProcedure

; "Zoom" and so on, if something other than PowerPoint has the webcam
Procedure.s WebcamUser()
  ProcedureReturn pcWebcamUsers()
EndProcedure

; Runs four times a second on the main thread
Procedure WatchPowerPoint()
  Protected a.d, state, user$, fix$, area.RECT, x, y, w, h
  gTick + 1
  gFoundHwnd = 0 : gFoundWindowed = #False
  EnumWindows_(@EnumShowProc(), 0)

  If gFoundHwnd <> gTarget
    If gFoundHwnd
      a = PptAspect()
      If a <= 0 : a = 16.0 / 9.0 : EndIf
      gTarget = 0                          ; the camera thread reads these: switch off first
      gAspect = a : gPane = 0 : gScroll = 0
      gShowSince = ElapsedMilliseconds()
      gWarned = #False
    EndIf
    gShowDone = #False
  EndIf
  If gFoundHwnd And gFoundWindowed
    gPane = LargestChildOfClass(gFoundHwnd, "MDIClient")
    gScroll = LargestChildOfClass(gFoundHwnd, "NUIScrollbar")
  EndIf
  gTarget = gFoundHwnd
  If Bool(gTarget <> 0) <> gKeysOn
    ApplyKeys()                            ; the slide keys only belong to us during a show
  EndIf

  If gTarget
    If gTick % 2 = 0
      state = PptState()
      If state
        gShowDone = Bool(state = #PPT_SHOW_DONE)
      EndIf
    EndIf
    ; PowerPoint can't show the presenter while something else has the webcam
    If gWarned = #False And gTick % 8 = 0 And ElapsedMilliseconds() - gShowSince > 1500
      user$ = WebcamUser()
      If user$ <> ""
        gWarned = #True                    ; once per show
        If ShowHasCameo()
          If FindString(user$, "WindowCam", 1, #PB_String_NoCase) Or FindString(user$, "SlideCam", 1, #PB_String_NoCase)
            fix$ = "Quit " + user$ + "."
          Else
            fix$ = "In " + user$ + ", choose PPTCam as the camera."
          EndIf
          SetGadgetText(#GNoteText, user$ + " is using your webcam, so PowerPoint can't show you on your slides." + #LF$ + #LF$ +
                                    fix$ + " Then end this slide show and start it again.")
          SystemParametersInfo_(#SPI_GETWORKAREA, 0, @area, 0)
          w = WindowWidth(#WinNote) : h = WindowHeight(#WinNote)
          x = Int(area\right / DesktopResolutionX()) - w - 20
          y = Int(area\bottom / DesktopResolutionY()) - h - 20
          ResizeWindow(#WinNote, x, y, #PB_Ignore, #PB_Ignore)
          HideWindow(#WinNote, #False, #PB_Window_NoActivate)
          StickyWindow(#WinNote, #True)
        EndIf
      EndIf
    EndIf
  Else
    HideWindow(#WinNote, #True)
    If gTick % 4 = 0 And (gConnected Or gWindowOpen)
      CheckDeck()
    EndIf
  EndIf
  UpdateUi()
EndProcedure

; =============================================================================
;  Start with Windows, settings
; =============================================================================
#RUN_KEY$ = "Software\Microsoft\Windows\CurrentVersion\Run"

Procedure SetAutoStart(on)
  Protected key.i, value$
  If RegOpenKeyEx_(#HKEY_CURRENT_USER, #RUN_KEY$, 0, #KEY_SET_VALUE, @key) = #ERROR_SUCCESS
    If on
      value$ = Chr(34) + ProgramFilename() + Chr(34) + " --tray"
      RegSetValueEx_(key, #APP_NAME, 0, #REG_SZ, @value$, StringByteLength(value$) + 2)
    Else
      RegDeleteValue_(key, #APP_NAME)
    EndIf
    RegCloseKey_(key)
  EndIf
EndProcedure

Procedure.i GetAutoStart()
  Protected key.i, r
  If RegOpenKeyEx_(#HKEY_CURRENT_USER, #RUN_KEY$, 0, #KEY_READ, @key) = #ERROR_SUCCESS
    r = Bool(RegQueryValueEx_(key, #APP_NAME, 0, 0, 0, 0) = #ERROR_SUCCESS)
    RegCloseKey_(key)
  EndIf
  ProcedureReturn r
EndProcedure

; The saved slide keys. A key that was never saved gets its default, unless the other one already uses that.
; A saved 0 means None was chosen.
Procedure ReadKeys()
  gNextKey = ReadPreferenceInteger("NextKey", -1)
  gPrevKey = ReadPreferenceInteger("PreviousKey", -1)
  If gNextKey < 0
    gNextKey = #DEFAULT_NEXT
    If gPrevKey = #DEFAULT_NEXT : gNextKey = 0 : EndIf
  EndIf
  If gPrevKey < 0
    gPrevKey = #DEFAULT_PREV
    If gNextKey = #DEFAULT_PREV : gPrevKey = 0 : EndIf
  EndIf
EndProcedure

; Remembers the slide keys, and that PPTCam has run before
Procedure LoadSettings()
  Protected dir$ = GetUserDirectory(#PB_Directory_ProgramData) + #APP_NAME + "\"
  If FileSize(dir$) <> -2
    CreateDirectory(dir$)
  EndIf
  gPrefsFile$ = dir$ + #APP_NAME + ".ini"
  gFirstRun = Bool(FileSize(gPrefsFile$) < 0)
  If gFirstRun
    If CreatePreferences(gPrefsFile$)
      WritePreferenceString("Version", #APP_VERSION)
      ClosePreferences()
    EndIf
    If #PB_Compiler_Debugger = 0 And #TEST = #False   ; not while testing from the IDE
      SetAutoStart(#True)
    EndIf
  ElseIf OpenPreferences(gPrefsFile$)
    ReadKeys()
    ClosePreferences()
  EndIf
EndProcedure

Procedure SaveKeys()
  If CreatePreferences(gPrefsFile$)
    WritePreferenceString("Version", #APP_VERSION)
    WritePreferenceInteger("NextKey", gNextKey)
    WritePreferenceInteger("PreviousKey", gPrevKey)
    ClosePreferences()
  EndIf
EndProcedure

; =============================================================================
;  Slide keys
; =============================================================================
Procedure AddKeyChoice(name$, code)
  AddElement(gKeyNames()) : gKeyNames() = name$
  AddElement(gKeyCodes()) : gKeyCodes() = code
EndProcedure

Procedure BuildKeyList()
  Protected i
  AddKeyChoice("None", 0)
  AddKeyChoice("Page Down", $22)
  AddKeyChoice("Page Up", $21)
  AddKeyChoice("Ctrl+Alt+Right", #PC_CTRL_ALT | $27)
  AddKeyChoice("Ctrl+Alt+Left", #PC_CTRL_ALT | $25)
  AddKeyChoice("Numpad +", $6B)
  AddKeyChoice("Numpad -", $6D)
  AddKeyChoice("Numpad *", $6A)
  AddKeyChoice("Numpad /", $6F)
  AddKeyChoice("Numpad .", $6E)
  For i = 0 To 9
    AddKeyChoice("Numpad " + Str(i), $60 + i)
  Next
  AddKeyChoice("Pause", $13)
  AddKeyChoice("Scroll Lock", $91)
  For i = 13 To 24
    AddKeyChoice("F" + Str(i), $7C + i - 13)        ; for macro pads and Loupedeck
  Next
EndProcedure

Procedure FillKeyCombo(gadget, code)
  Protected idx, sel
  ResetList(gKeyNames())
  ForEach gKeyCodes()
    NextElement(gKeyNames())
    AddGadgetItem(gadget, -1, gKeyNames())
    If gKeyCodes() = code : sel = idx : EndIf
    idx + 1
  Next
  SetGadgetState(gadget, sel)
EndProcedure

Procedure.i KeyFromCombo(gadget)
  Protected i = GetGadgetState(gadget)
  If i >= 0 And SelectElement(gKeyCodes(), i)
    ProcedureReturn gKeyCodes()
  EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i ClaimKey(id, code)
  If code = 0
    ProcedureReturn #True
  EndIf
  ProcedureReturn Bool(RegisterHotKey_(WindowID(#WinMain), id, (code >> 8) | #PC_MOD_NOREPEAT, code & $FF) <> 0)
EndProcedure

Procedure ReleaseKeys()
  UnregisterHotKey_(WindowID(#WinMain), #KEY_NEXT)
  UnregisterHotKey_(WindowID(#WinMain), #KEY_PREV)
EndProcedure

; Claims the keys to see whether they're free, and keeps them only while a show is running
Procedure ApplyKeys()
  Protected nextOk, prevOk, hint$
  ReleaseKeys()
  nextOk = ClaimKey(#KEY_NEXT, gNextKey)
  prevOk = ClaimKey(#KEY_PREV, gPrevKey)
  If gNextKey And gNextKey = gPrevKey
    hint$ = "Choose two different keys."
  ElseIf nextOk = #False
    hint$ = "Another program is using the Next key. Choose a different one."
  ElseIf prevOk = #False
    hint$ = "Another program is using the Previous key. Choose a different one."
  Else
    hint$ = "These keys work during a slide show, even when Zoom is in front. Choose None to turn one off."
  EndIf
  SetGadgetText(#GKeyHint, hint$)
  gKeysOn = Bool(gTarget <> 0)
  If gKeysOn = #False
    ReleaseKeys()
  EndIf
EndProcedure

; =============================================================================
;  UI
; =============================================================================
; Everything is sized from the actual GUI font, so large Windows text sizes don't squash it
Procedure.i S(v)
  ProcedureReturn Int(v * gS + 0.5)
EndProcedure

Procedure MeasureFontScale()
  Protected hdc, old, tm.TEXTMETRIC, logical.f
  hdc = GetDC_(0)
  old = SelectObject_(hdc, GetGadgetFont(#PB_Default))
  GetTextMetrics_(hdc, @tm)
  SelectObject_(hdc, old)
  ReleaseDC_(0, hdc)
  logical = tm\tmHeight / DesktopResolutionY()     ; font height in layout units
  gS = logical / 16.0                              ; Segoe UI 9pt at 100% is about 16
  If gS < 1.0 : gS = 1.0 : EndIf
  If gS > 3.0 : gS = 3.0 : EndIf
EndProcedure

Procedure MakeTrayImage(img, color)
  ; app icon (embedded PNG) with a status dot in the corner
  If CatchImage(img, ?TrayPng, ?TrayPngEnd - ?TrayPng) = 0
    CreateImage(img, 32, 32, 32, #PB_Image_Transparent)
  EndIf
  If StartDrawing(ImageOutput(img))
    DrawingMode(#PB_2DDrawing_AllChannels)
    Circle(24, 24, 8, RGBA(255, 255, 255, 255))
    Circle(24, 24, 6, color)
    StopDrawing()
  EndIf
EndProcedure

Procedure UpdatePreview()
  Protected hdc
  If gWindowOpen = #False
    ProcedureReturn
  EndIf
  hdc = StartDrawing(ImageOutput(#ImgPreview))
  If hdc
    LockMutex(gMutex)
    SetStretchBltMode_(hdc, #PC_HALFTONE)
    SetBrushOrgEx_(hdc, 0, 0, 0)
    StretchDIBits_(hdc, 0, 0, gPrevW, gPrevH, 0, 0, gOutW, gOutH, *gFrame, @gOutBmi, #DIB_RGB_COLORS, #SRCCOPY)
    UnlockMutex(gMutex)
    StopDrawing()
  EndIf
  SetGadgetState(#GPreview, ImageID(#ImgPreview))
EndProcedure

Procedure SetTextIfNew(gadget, text$)      ; avoids flicker
  If GetGadgetText(gadget) <> text$
    SetGadgetText(gadget, text$)
  EndIf
EndProcedure

; How fast it's going, worked out about every 2 seconds. Only new pictures from PowerPoint are captured,
; so a slide where nothing moves gives 0 new ones, which is right.
Procedure.s SpeedText()
  Static last.q, sent, new, sum.d
  Protected now.q = ElapsedMilliseconds(), ms.q = now - last, news
  If last = 0 Or ms >= 2000
    If last
      news = gNew - new
      gSpeed$ = "Sent " + StrD((gSent - sent) * 1000.0 / ms, 1) + " a second, new from PowerPoint " + StrD(news * 1000.0 / ms, 1)
      If news > 0
        gSpeed$ + ", capture " + StrD((gCaptureSum - sum) / news, 1) + " ms (longest " + StrD(gCaptureMax, 1) + ")"
      EndIf
      If pcMethod() = 2 : gSpeed$ + ", backup method" : EndIf
    EndIf
    last = now : sent = gSent : new = gNew : sum = gCaptureSum
  EndIf
  ProcedureReturn gSpeed$
EndProcedure

Procedure UpdateUi()
  Static lastTip$, lastLive = -1
  Protected head$, detail$, live
  Select gView
    Case #VIEW_LIVE
      head$ = "People see your live slide show"
      detail$ = "When you end the show, they'll see your first slide again."
    Case #VIEW_TITLE
      head$ = "People see your first slide"
      detail$ = "Start your slide show when you're ready. To see your notes on a single screen, start it with Alt+F5."
    Default
      head$ = "People see " + Chr(34) + "Starting soon" + Chr(34)
      detail$ = "Open a PowerPoint deck and they'll see its first slide."
  EndSelect
  If gConnected = #False
    head$ = "Ready"
    detail$ = "In Zoom or Teams, choose PPTCam as your camera. " + detail$
  EndIf
  detail$ + #LF$ + #LF$ + "You can close this window. PPTCam keeps working from its icon by the clock."
  If gWindowOpen
    SetTextIfNew(#GHead, head$)
    SetTextIfNew(#GDetail, detail$)
    If #TEST
      SetTextIfNew(#GSpeed, SpeedText())
    EndIf
  EndIf
  live = gConnected
  If live <> lastLive
    lastLive = live
    If live
      ChangeSysTrayIcon(#TrayIcon, ImageID(#ImgTrayLive))
    Else
      ChangeSysTrayIcon(#TrayIcon, ImageID(#ImgTrayWaiting))
    EndIf
  EndIf
  If head$ <> lastTip$
    lastTip$ = head$
    SysTrayIconToolTip(#TrayIcon, #APP_NAME + " - " + head$)
  EndIf
EndProcedure

Procedure ShowMain()
  gWindowOpen = #True
  SetGadgetState(#GAutoStart, GetAutoStart())
  UpdateUi()
  HideWindow(#WinMain, #False)
  SetWindowState(#WinMain, #PB_Window_Normal)
  SetActiveWindow(#WinMain)
EndProcedure

Procedure HideMain()
  gWindowOpen = #False
  HideWindow(#WinMain, #True)
EndProcedure

; For support: technical details only, nothing from the slides
Procedure CopyDetails()
  Protected r$, wr.RECT
  r$ = #APP_NAME + " " + #APP_VERSION + #CRLF$ +
       "Screens: " + Str(ExamineDesktops()) + ", main " + Str(DesktopWidth(0)) + " x " + Str(DesktopHeight(0)) + #CRLF$ +
       "View: " + Str(gView) + ", meeting app connected: " + Str(gConnected) + ", method: " + Str(pcMethod()) + #CRLF$
  If gTarget And GetWindowRect_(gTarget, @wr)
    r$ + "Show: " + ClassOf(gTarget) + ", " + Str(wr\right - wr\left) + " x " + Str(wr\bottom - wr\top) + ", done: " + Str(gShowDone) + #CRLF$
  EndIf
  r$ + pcReport() + #CRLF$ + SpeedText() + #CRLF$ + "Webcam in use by: " + WebcamUser() + #CRLF$
  SetClipboardText(r$)
EndProcedure

Procedure.i WinCallback(hwnd, msg, wParam, lParam)
  If gCmdMsg And msg = gCmdMsg
    PostEvent(#EvRemote, #WinMain, 0, 0, wParam)
  ElseIf msg = #WM_HOTKEY
    PostEvent(#EvSlideKey, #WinMain, 0, 0, wParam)
  EndIf
  ProcedureReturn #PB_ProcessPureBasicEvents
EndProcedure

; =============================================================================
;  Main
; =============================================================================
Define ev, quit, cmd$, cmdCode

; ---- One copy at a time:  PPTCam.exe --tray  starts without the window,  --quit  closes the running copy
;      --next  and  --previous  move the slides (for Loupedeck and other launchers)
gCmdMsg = RegisterWindowMessage_("PPTCam.Command.v1")
cmd$ = LCase(ProgramParameter(0))
Select cmd$
  Case "--tray"
    cmdCode = 0
  Case "--quit"
    cmdCode = #CMD_QUIT
  Case "--next"
    cmdCode = #CMD_NEXT
  Case "--previous"
    cmdCode = #CMD_PREV
  Default
    cmdCode = #CMD_SHOW
EndSelect
CreateMutex_(0, 0, "PPTCam.SingleInstance.v1")
If GetLastError_() = 183          ; ERROR_ALREADY_EXISTS
  If #TEST And cmdCode = #CMD_SHOW
    MessageRequester(#APP_NAME, "PPTCam is already running, so this test can't start." + #LF$ + #LF$ +
                                "Right-click the PPTCam icon by the clock, choose Quit, and open this test again.", #PB_MessageRequester_Info)
  ElseIf cmdCode
    PostMessage_(#HWND_BROADCAST, gCmdMsg, cmdCode, 0)
  EndIf
  End
EndIf
If cmdCode > #CMD_SHOW             ; nothing is running, so nothing to do
  End
EndIf

LoadApis()
If CoInitEx
  CoInitEx(0, 2)                  ; COINIT_APARTMENTTHREADED, for PowerPoint automation
EndIf
If LoadDlls() = #False
  End
EndIf
OfferCameraSetup()
LoadSettings()
InitPictures()
MakeCard()
MeasureFontScale()

If OpenWindow(#WinMain, 0, 0, S(420), S(478 + 24 * #TEST), #APP_NAME + " " + #APP_VERSION,
              #PB_Window_SystemMenu | #PB_Window_MinimizeGadget | #PB_Window_ScreenCentered | #PB_Window_Invisible) = 0
  End
EndIf
; preview image in real pixels so it fills its box at any scaling
gPrevW = DesktopScaledX(S(400))
gPrevH = DesktopScaledY(S(225))
CreateImage(#ImgPreview, gPrevW, gPrevH, 24, RGB(28, 32, 40))
ImageGadget(#GPreview, S(10), S(10), S(400), S(225), ImageID(#ImgPreview))
TextGadget(#GHead, S(10), S(244), S(400), S(24), "")
TextGadget(#GDetail, S(10), S(270), S(400), S(102), "")
TextGadget(#GNextLabel, S(10), S(380), S(72), S(20), "Next slide:")
ComboBoxGadget(#GNextKey, S(82), S(376), S(120), S(24))
TextGadget(#GPrevLabel, S(214), S(380), S(66), S(20), "Previous:")
ComboBoxGadget(#GPrevKey, S(280), S(376), S(130), S(24))
TextGadget(#GKeyHint, S(10), S(406), S(400), S(36), "")
BuildKeyList()
FillKeyCombo(#GNextKey, gNextKey)
FillKeyCombo(#GPrevKey, gPrevKey)
CheckBoxGadget(#GAutoStart, S(10), S(448), S(400), S(22), "Start PPTCam with Windows")
TextGadget(#GSpeed, S(10), S(474), S(400), S(20), "")
If #TEST
  DisableGadget(#GAutoStart, #True)        ; it would start the test instead of the real PPTCam
Else
  HideGadget(#GSpeed, #True)
EndIf
If LoadFont(#FontHead, "Segoe UI", 11, #PB_Font_Bold)
  SetGadgetFont(#GHead, FontID(#FontHead))
EndIf

; the "something else has your webcam" note
If OpenWindow(#WinNote, 0, 0, S(360), S(150), #APP_NAME,
              #PB_Window_Tool | #PB_Window_TitleBar | #PB_Window_Invisible | #PB_Window_NoActivate) = 0
  End
EndIf
TextGadget(#GNoteText, S(14), S(12), S(332), S(96), "")
ButtonGadget(#GNoteClose, S(260), S(114), S(86), S(28), "OK")

MakeTrayImage(#ImgTrayWaiting, RGBA(140, 140, 140, 255))
MakeTrayImage(#ImgTrayLive,    RGBA(220, 30, 30, 255))
AddSysTrayIcon(#TrayIcon, WindowID(#WinMain), ImageID(#ImgTrayWaiting))
If CreatePopupMenu(#MenuTray)
  MenuItem(#MiShow, "Open PPTCam")
  MenuItem(#MiDetails, "Copy details for support")
  MenuBar()
  MenuItem(#MiQuit, "Quit")
EndIf
SetWindowCallback(@WinCallback(), #WinMain)

gCam = scCreateCamera(gOutW, gOutH, gFps)
If gCam = 0
  MessageRequester(#APP_NAME, "Couldn't start the camera. Restart your computer and try again.", #PB_MessageRequester_Error)
  End
EndIf
gThread = CreateThread(@CameraThread(), 0)

If cmdCode = #CMD_SHOW Or gFirstRun
  ShowMain()
EndIf
ApplyKeys()
WatchPowerPoint()
AddWindowTimer(#WinMain, #TimerPreview, 150)
AddWindowTimer(#WinMain, #TimerDetect, 250)

Repeat
  ev = WaitWindowEvent()
  Select ev

    Case #PB_Event_Gadget
      Select EventGadget()
        Case #GAutoStart
          SetAutoStart(GetGadgetState(#GAutoStart))
        Case #GNextKey, #GPrevKey
          If EventType() = #PB_EventType_Change
            gNextKey = KeyFromCombo(#GNextKey)
            gPrevKey = KeyFromCombo(#GPrevKey)
            ApplyKeys()
            SaveKeys()
          EndIf
        Case #GNoteClose
          HideWindow(#WinNote, #True)
      EndSelect

    Case #PB_Event_Timer
      Select EventTimer()
        Case #TimerPreview
          UpdatePreview()
        Case #TimerDetect
          WatchPowerPoint()
      EndSelect

    Case #EvSlideKey
      StepSlide(Bool(EventData() = #KEY_NEXT))

    Case #EvRemote
      Select EventData()
        Case #CMD_SHOW : ShowMain()
        Case #CMD_QUIT : quit = #True
        Case #CMD_NEXT : StepSlide(#True)
        Case #CMD_PREV : StepSlide(#False)
      EndSelect

    Case #PB_Event_MinimizeWindow
      If EventWindow() = #WinMain
        HideMain()
      EndIf

    Case #PB_Event_CloseWindow
      If EventWindow() = #WinMain
        HideMain()                ; closing the window doesn't stop the camera
      Else
        HideWindow(#WinNote, #True)
      EndIf

    Case #PB_Event_SysTray
      Select EventType()
        Case #PB_EventType_LeftClick, #PB_EventType_LeftDoubleClick
          ShowMain()
        Case #PB_EventType_RightClick
          DisplayPopupMenu(#MenuTray, WindowID(#WinMain))
      EndSelect

    Case #PB_Event_Menu
      Select EventMenu()
        Case #MiShow    : ShowMain()
        Case #MiDetails : CopyDetails()
        Case #MiQuit    : quit = #True
      EndSelect
  EndSelect
Until quit

ReleaseKeys()
gStopFlag = #True
If IsThread(gThread)
  If WaitThread(gThread, 3000) = 0
    KillThread(gThread)
  EndIf
EndIf
scDeleteCamera(gCam)
RemoveSysTrayIcon(#TrayIcon)
End

DataSection
  TrayPng:
  IncludeBinary "PPTCamTray.png"
  TrayPngEnd:
EndDataSection

; IDE Options = PureBasic 6.41 (Windows - x64)
; Folding = ----------
; EnableThread
; EnableXP
; DPIAware
; UseIcon = PPTCam.ico
; Executable = ..\Executables\PPTCam.exe