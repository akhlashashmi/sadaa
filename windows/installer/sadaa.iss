; Sadaa Windows x64 Production Installer (Inno Setup 6)
; Build from repo root after `flutter build windows --release`:
;   ISCC.exe /DMyAppVersion=1.0.0 windows\installer\sadaa.iss

#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif

#ifndef MySourceDir
  #define MySourceDir "..\..\build\windows\x64\runner\Release"
#endif

#define MyAppName "Sadaa"
#define MyAppPublisher "Akhlas Ahmed"
#define MyAppURL "https://akhlasahmed.dev"
#define MyAppExeName "sadaa.exe"

[Setup]
; Stable fixed GUID — never change across updates so Windows upgrades in place.
AppId={{7B6F1C8A-5C2E-4D91-9A3B-8F2E4D1C6B90}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}
AppCopyright=Copyright (C) 2026 Akhlas Ahmed (akhlasahmed.dev)

; Per-user install by default (%LocalAppData%\Programs\Sadaa, no admin needed),
; while allowing users to choose All Users if desired.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes

; Cleanly detect & close running tray instance during upgrade or uninstall.
AppMutex=Local\SadaaSingleInstance_v1
CloseApplications=yes
CloseApplicationsFilter={#MyAppExeName}
RestartApplications=no

ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763

OutputDir=..\..\build\windows\installer
OutputBaseFilename=sadaa-windows-x64-setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName}

Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
ShowLanguageDialog=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "autostart"; Description: "Start {#MyAppName} quietly in the system tray at Windows login"; GroupDescription: "Startup:"

[Files]
Source: "{#MySourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Registry]
; Clean optional autostart using --minimized so login stays quiet in the tray.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "Sadaa"; ValueData: """{app}\{#MyAppExeName}"" --minimized"; Flags: uninsdeletevalue; Tasks: autostart
; Ensure uninstall removes any autostart entry created from inside the app settings too.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "Sadaa"; Flags: uninsdeletevalue

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
Filename: "{#MyAppURL}"; Description: "Visit developer portfolio (akhlasahmed.dev)"; Flags: shellexec postinstall skipifsilent unchecked

[Code]
var
  PortfolioLink: TNewStaticText;

procedure PortfolioLinkClick(Sender: TObject);
var
  ErrorCode: Integer;
begin
  ShellExec('open', '{#MyAppURL}', '', '', SW_SHOWNORMAL, ewNoWait, ErrorCode);
end;

procedure InitializeWizard;
begin
  PortfolioLink := TNewStaticText.Create(WizardForm);
  PortfolioLink.Parent := WizardForm;
  PortfolioLink.Caption := 'akhlasahmed.dev';
  PortfolioLink.Left := ScaleX(16);
  PortfolioLink.Top := WizardForm.CancelButton.Top + ScaleY(4);
  PortfolioLink.Cursor := crHand;
  PortfolioLink.Font.Color := clHighlight;
  PortfolioLink.Font.Style := [fsUnderline];
  PortfolioLink.OnClick := @PortfolioLinkClick;
end;
