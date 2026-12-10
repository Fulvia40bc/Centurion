; Advanced Civilization (native port): one Windows installer for ARM64 and x64 PCs, built with Inno Setup 6.7.
; Compiled by tools\build_installer.ps1, which stages the files and passes the defines below; never compile it by hand
; from the repository, which holds no game data.
;   Stage       the staging folder: game\ (the original game's files: no saves), common\ (the port's files that are
;               the same on both architectures: SoundFont, README, LICENSES), arm64\ and x64\ (advciv.exe and its DLLs)
;   AppVer      the version shown to the player (yyyymmdd-commit, as tools\package.ps1 names its zips)
;   NumVer      the same as four numbers for the file's version resource (yyyy.m.d.0)
;   OutDir      where the installer is written
;
; What it does:
; - installs per user (no administrator rights) into %LOCALAPPDATA%\Programs\Advanced Civilization: the game's files
;   there and the port in its AdvCiv\ subfolder, as the player's zip lays them out (advciv.exe finds the game in ..);
; - picks the ARM64 build on an ARM64 PC and the x64 build otherwise (/X64 on the command line forces x64: a test hook);
; - Start menu entry, optional desktop shortcut, "Play now" on the last page;
; - never installs a save game; installs ACIV.CFG (the game's settings) only if it is not there yet and never removes it,
;   so an upgrade or a reinstall keeps the player's saves and settings;
; - the uninstaller removes what it installed and then asks whether to delete the saves and settings too (default No;
;   a silent uninstall does not ask and keeps them). It deletes only the files the game writes, never the whole folder.

#ifndef Stage
  #error Stage is not defined: build the installer with tools\build_installer.ps1
#endif
#ifndef AppVer
  #error AppVer is not defined
#endif
#ifndef NumVer
  #error NumVer is not defined
#endif
#ifndef OutDir
  #error OutDir is not defined
#endif

[Setup]
AppId={{F40E85E3-A882-439E-B770-B43F67EE3726}
AppName=Advanced Civilization
AppVersion={#AppVer}
AppVerName=Advanced Civilization (native port) {#AppVer}
VersionInfoVersion={#NumVer}
VersionInfoDescription=Advanced Civilization (native port) Setup
UninstallDisplayName=Advanced Civilization
UninstallDisplayIcon={app}\ACIV.ICO
DefaultDirName={userpf}\Advanced Civilization
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible or arm64
ArchitecturesInstallIn64BitMode=x64compatible or arm64
SetupIconFile={#Stage}\game\ACIV.ICO
WizardStyle=modern
Compression=lzma2/ultra64
SolidCompression=yes
OutputDir={#OutDir}
OutputBaseFilename=Advanced-Civilization-Setup-{#AppVer}

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
; the game's files; ACIV.CFG separately below
Source: "{#Stage}\game\*"; DestDir: "{app}"; Excludes: "ACIV.CFG"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#Stage}\game\ACIV.CFG"; DestDir: "{app}"; Flags: onlyifdoesntexist uninsneveruninstall
; the port
Source: "{#Stage}\common\*"; DestDir: "{app}\AdvCiv"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#Stage}\arm64\*"; DestDir: "{app}\AdvCiv"; Check: UseArm64; Flags: ignoreversion
Source: "{#Stage}\x64\*"; DestDir: "{app}\AdvCiv"; Check: not UseArm64; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\Advanced Civilization"; Filename: "{app}\AdvCiv\advciv.exe"; WorkingDir: "{app}\AdvCiv"; IconFilename: "{app}\ACIV.ICO"
Name: "{autodesktop}\Advanced Civilization"; Filename: "{app}\AdvCiv\advciv.exe"; WorkingDir: "{app}\AdvCiv"; IconFilename: "{app}\ACIV.ICO"; Tasks: desktopicon

[Run]
Filename: "{app}\AdvCiv\advciv.exe"; WorkingDir: "{app}\AdvCiv"; Description: "{cm:LaunchProgram,Advanced Civilization}"; Flags: nowait postinstall skipifsilent

[Code]
function UseArm64: Boolean;
var
  I: Integer;
begin
  Result := IsArm64;
  for I := 1 to ParamCount do
    if CompareText(ParamStr(I), '/X64') = 0 then
      Result := False;
end;

function HasSaves(const App: String): Boolean;
var
  R: TFindRec;
begin
  Result := FindFirst(App + '\savgame*.dat', R);
  if Result then
    FindClose(R);
end;

{ After the uninstall: the files the game itself writes (saves, settings, the music choice) are still there. Ask once
  whether to delete them too, No being the default. A silent uninstall (/SILENT or /VERYSILENT, as Windows' own tools
  run it) does not ask and keeps them: the uninstaller suppresses message boxes only with /SUPPRESSMSGBOXES, so
  without this test a /SILENT run would stop at the box. Only these files are deleted, then the two folders if
  nothing else is left in them. }
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  App: String;
begin
  if (CurUninstallStep <> usPostUninstall) or UninstallSilent then
    exit;
  App := ExpandConstant('{app}');
  if not FileExists(App + '\ACIV.CFG') and not FileExists(App + '\AdvCiv\advciv.ini') and not HasSaves(App) then
    exit;
  if SuppressibleMsgBox('Advanced Civilization has been removed.' + #13#10#13#10 +
       'Your saved games and settings are still in ' + App + '.' + #13#10 +
       'Delete them too?', mbConfirmation, MB_YESNO or MB_DEFBUTTON2, IDNO) = IDYES then
  begin
    DelTree(App + '\savgame*.dat', False, True, False);
    DeleteFile(App + '\ACIV.CFG');
    DeleteFile(App + '\ctest.txt');
    DeleteFile(App + '\AdvCiv\advciv.ini');
    RemoveDir(App + '\AdvCiv');
    RemoveDir(App);
  end;
end;
