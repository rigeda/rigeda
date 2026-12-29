; rigeda's installer (Inno Setup 7). tools/windows/package.lua compiles it with
;   ISCC /DAppVersion=<version> /DSourceDir=<the package folder> /O<output folder> rigeda.iss
; The user chooses: for all users (Program Files, needs admin) or only for them (no admin).

#ifndef AppVersion
  #define AppVersion "0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\rigeda"
#endif

[Setup]
AppId={{E1B6F792-BF92-4106-8DA4-E77D9261EF6B}
AppName=rigeda
AppVersion={#AppVersion}
AppVerName=rigeda {#AppVersion}
AppPublisher=rigeda
AppPublisherURL=https://rigeda.org
AppSupportURL=https://github.com/rigeda/rigeda/issues
DefaultDirName={autopf}\rigeda
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
OutputBaseFilename=rigeda-{#AppVersion}-setup
SetupIconFile=..\..\src\rigeda\images\appicon.ico
UninstallDisplayIcon={app}\rigeda.exe
LicenseFile=..\..\LICENSE
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[InstallDelete]
; rigeda's code is replaced as a whole on an update (files taken away in the new version must not stay)
Type: filesandordirs; Name: "{app}\src"
Type: filesandordirs; Name: "{app}\lua"

[Files]
; userconfig.lua, the startup file, is the user's: an update does not replace it (config.lua, which rigeda writes, it does)
Source: "{#SourceDir}\*"; DestDir: "{app}"; Excludes: "\userconfig.lua"; Flags: recursesubdirs createallsubdirs ignoreversion
Source: "{#SourceDir}\userconfig.lua"; DestDir: "{app}"; Flags: onlyifdoesntexist uninsneveruninstall

[Icons]
Name: "{autoprograms}\rigeda"; Filename: "{app}\rigeda.exe"; WorkingDir: "{app}"
Name: "{autodesktop}\rigeda"; Filename: "{app}\rigeda.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\rigeda.exe"; Description: "{cm:LaunchProgram,rigeda}"; Flags: nowait postinstall skipifsilent
