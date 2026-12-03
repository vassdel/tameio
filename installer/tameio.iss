; Inno Setup script for the Windows app. Built by tool/build_windows.sh:
;   ISCC /DAppVersion=1.0.0 /DSourceDir=<...\build\windows\x64\runner\Release> /DOutputDir=<...\dist> tameio.iss
; The installer contains the banks' payment templates: do not publish or commit it.

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "..\dist"
#endif

[Setup]
AppId={{6B0E3C0B-6C55-4F0B-9B55-7A3E3D6B8F41}
AppName=Ταμείο SEPA
AppVersion={#AppVersion}
AppVerName=Ταμείο SEPA {#AppVersion}
AppPublisher=Tameio
VersionInfoVersion={#AppVersion}
; Per-user install: no administrator rights needed.
PrivilegesRequired=lowest
DefaultDirName={autopf}\Tameio
DefaultGroupName=Ταμείο SEPA
DisableProgramGroupPage=yes
DisableDirPage=auto
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir={#OutputDir}
OutputBaseFilename=TameioSetup-{#AppVersion}
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\tameio.exe
UninstallDisplayName=Ταμείο SEPA
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Languages]
; Inno Setup 6 ships no Greek translation, so the wizard is in English.
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Ταμείο SEPA"; Filename: "{app}\tameio.exe"
Name: "{autodesktop}\Ταμείο SEPA"; Filename: "{app}\tameio.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\tameio.exe"; Description: "{cm:LaunchProgram,Ταμείο SEPA}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; WebView2 cache of the hidden pdf.js host. Settings in %APPDATA%\Tameio are kept.
Type: filesandordirs; Name: "{localappdata}\Tameio\WebView2"

[CustomMessages]
WebView2Missing=Δεν βρέθηκε το Microsoft Edge WebView2 Runtime, που χρειάζεται η εφαρμογή για την ανάγνωση των PDF.%n%nΗ εγκατάσταση θα συνεχιστεί. Εγκαταστήστε το WebView2 Runtime από:%nhttps://developer.microsoft.com/microsoft-edge/webview2/%n%nThe Microsoft Edge WebView2 Runtime was not found. The app needs it to read PDF files.%n%nSetup will continue. Install the WebView2 Runtime from:%nhttps://developer.microsoft.com/microsoft-edge/webview2/

[Code]
const
  WebView2Guid = '{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}';

function HasVersion(RootKey: Integer; const SubKey: String): Boolean;
var
  V: String;
begin
  Result := RegQueryStringValue(RootKey, SubKey, 'pv', V) and (V <> '') and (V <> '0.0.0.0');
end;

function WebView2Installed: Boolean;
begin
  Result :=
    HasVersion(HKLM, 'SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\' + WebView2Guid) or
    HasVersion(HKLM, 'SOFTWARE\Microsoft\EdgeUpdate\Clients\' + WebView2Guid) or
    HasVersion(HKCU, 'Software\Microsoft\EdgeUpdate\Clients\' + WebView2Guid);
end;

function InitializeSetup: Boolean;
begin
  if not WebView2Installed then
    MsgBox(CustomMessage('WebView2Missing'), mbInformation, MB_OK);
  Result := True;
end;
