; PPTCam installer (Inno Setup 6). The Action runs:  iscc /DAppVer=0.1 installer\PPTCam.iss
#ifndef AppVer
  #define AppVer "dev"
#endif

[Setup]
AppId={{5B0B6A86-6E0F-4C5B-9F0B-3A6D1C6E7F21}
AppName=PPTCam
AppVersion={#AppVer}
AppPublisher=jvzuck
AppPublisherURL=https://github.com/jvzuck/PPTCam
DefaultDirName={autopf}\PPTCam
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
PrivilegesRequired=admin
CloseApplications=no
SetupIconFile=..\PPTCam.ico
UninstallDisplayIcon={app}\PPTCam.exe
OutputDir=..
OutputBaseFilename=PPTCamSetup
WizardStyle=modern
Compression=lzma2
SolidCompression=yes

; 0.1 had its own capture DLL. It's part of PPTCam.exe now.
[InstallDelete]
Type: files; Name: "{app}\pptcapture.dll"

[Files]
Source: "..\pkg\PPTCam\PPTCam.exe";       DestDir: "{app}"; Flags: ignoreversion restartreplace uninsrestartdelete
Source: "..\pkg\PPTCam\softcam.dll";      DestDir: "{app}"; Flags: ignoreversion regserver 64bit restartreplace uninsrestartdelete
Source: "..\pkg\PPTCam\x86\softcam.dll";  DestDir: "{app}\x86"; Flags: ignoreversion regserver 32bit restartreplace uninsrestartdelete
Source: "..\pkg\PPTCam\PPTCam guide.html"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\pkg\PPTCam\LICENSE.txt";      DestDir: "{app}"; Flags: ignoreversion
Source: "..\pkg\PPTCam\licenses\*";       DestDir: "{app}\licenses"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\PPTCam"; Filename: "{app}\PPTCam.exe"
Name: "{autoprograms}\PPTCam guide"; Filename: "{app}\PPTCam guide.html"

[Run]
Filename: "{app}\PPTCam.exe"; Description: "Open PPTCam"; Flags: nowait postinstall runasoriginaluser

[UninstallRun]
Filename: "{app}\PPTCam.exe"; Parameters: "--quit"; Flags: runhidden; RunOnceId: "QuitPPTCam"

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "PPTCam"; Flags: uninsdeletevalue dontcreatekey

[Messages]
FinishedLabel=PPTCam is installed.%n%nIf Zoom or Teams was open, close and reopen it, then choose PPTCam as your camera.

[Code]
// Ask a running copy to close before replacing its files
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  R: Integer;
begin
  if FileExists(ExpandConstant('{app}\PPTCam.exe')) then
  begin
    Exec(ExpandConstant('{app}\PPTCam.exe'), '--quit', '', SW_HIDE, ewWaitUntilTerminated, R);
    Sleep(2000);
  end;
  Result := '';
end;
