; Makes Starumi-Setup.exe from a finished build:
;   iscc /DVersion=1.1.0 windows\installer.iss
; It installs for one person, so that Windows doesn't ask for an administrator.

#ifndef Version
  #define Version "0.0.0"
#endif

[Setup]
; Windows knows the app by this. With another one it would be there twice.
AppId={{6C0B5C3E-6D0B-4E0B-9B7E-5A3C9F1E7D52}
AppName=Starumi
AppVersion={#Version}
AppVerName=Starumi {#Version}
AppPublisher=ke
AppPublisherURL=https://fw-kz.github.io/Starumi/
AppSupportURL=https://github.com/fw-kz/Starumi/issues
VersionInfoVersion={#Version}
LicenseFile=..\LICENSE
DefaultDirName={autopf}\Starumi
DefaultGroupName=Starumi
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
OutputDir=..\build
OutputBaseFilename=Starumi-Setup
SetupIconFile=runner\resources\app_icon.ico
UninstallDisplayIcon={app}\Starumi.exe
UninstallDisplayName=Starumi
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
ChangesAssociations=yes

[Tasks]
Name: desktopicon; Description: "{cm:CreateDesktopIcon}"

[InstallDelete]
; What an older version had and this one hasn't.
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs

[Icons]
Name: "{autoprograms}\Starumi"; Filename: "{app}\Starumi.exe"
Name: "{autodesktop}\Starumi"; Filename: "{app}\Starumi.exe"; Tasks: desktopicon

[Registry]
; The app sets this itself when it is to open with Windows.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "Starumi"; Flags: uninsdeletevalue dontcreatekey

; A double click on a look opens it in the app.
Root: HKCU; Subkey: "Software\Classes\.starlook"; ValueType: string; ValueData: "Starumi.Look"; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\Starumi.Look"; ValueType: string; ValueData: "Starumi look"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\Starumi.Look\DefaultIcon"; ValueType: string; ValueData: "{app}\Starumi.exe,0"
Root: HKCU; Subkey: "Software\Classes\Starumi.Look\shell\open\command"; ValueType: string; ValueData: """{app}\Starumi.exe"" ""%1"""

[Run]
Filename: "{app}\Starumi.exe"; Description: "{cm:LaunchProgram,Starumi}"; Flags: nowait postinstall skipifsilent
; An update that the app has started itself, see lib/services/app_updater.dart.
Filename: "{app}\Starumi.exe"; Flags: nowait; Check: OpenAfterwards

[UninstallRun]
; It may be waiting beside the clock.
Filename: "{sys}\taskkill.exe"; Parameters: "/F /IM Starumi.exe"; Flags: runhidden; RunOnceId: "Close"

[Code]
function OpenAfterwards: Boolean;
begin
  Result := ExpandConstant('{param:OPENAFTER|0}') = '1';
end;
