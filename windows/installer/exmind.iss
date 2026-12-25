#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif

#ifndef OutputDir
  #define OutputDir "..\..\build\installer"
#endif

[Setup]
AppId={{8E92D6F4-4B7A-47F2-9D1C-5E4A29C71B83}
AppName=ExMind
AppVersion={#AppVersion}
AppVerName=ExMind {#AppVersion}
AppPublisher=ExMind
AppPublisherURL=https://exmind.hljup.cn
AppSupportURL=https://github.com/Zsdhak1/ExMind/issues
AppUpdatesURL=https://github.com/Zsdhak1/ExMind/releases
DefaultDirName={localappdata}\Programs\ExMind
DefaultGroupName=ExMind
AllowNoIcons=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
OutputDir={#OutputDir}
OutputBaseFilename=ExMind-v{#AppVersion}-windows-x64-setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\exmind.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\ExMind"; Filename: "{app}\exmind.exe"
Name: "{group}\Uninstall ExMind"; Filename: "{uninstallexe}"
Name: "{autodesktop}\ExMind"; Filename: "{app}\exmind.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\exmind.exe"; Description: "{cm:LaunchProgram,ExMind}"; Flags: nowait postinstall skipifsilent
