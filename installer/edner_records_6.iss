; The Windows installer of Edner records 6 (Inno Setup 7).
; Built by tool/build_installer.ps1, which gathers the files and passes
; AppVersion, StageDir and OutputDir.

#ifndef AppVersion
  #error Run tool/build_installer.ps1
#endif

#define AppName "Edner records 6"
#define AppExe "edner_records_6.exe"
#define ProgId "MusicMaker6.Project"

[Setup]
; Names this app to Windows and to later installers: never change it.
AppId={{FAD09A8F-D37B-458B-827D-EBCB3EF8C3A5}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=6arshid
AppPublisherURL=https://www.6arshid.com
AppSupportURL=https://www.6arshid.com
AppUpdatesURL=https://www.6arshid.com
AppContact=info@6arshid.com
AppCopyright=Copyright (C) 2026 6arshid
VersionInfoVersion={#AppVersion}

; For the current user, without administrator rights; for everybody on the
; computer if the user asks for that.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog commandline
DefaultDirName={autopf}\{#AppName}
DisableProgramGroupPage=yes
UsePreviousTasks=yes

SetupArchitecture=x64
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763

; The app holds this mutex: the user saves and closes it himself, nothing
; is shut down with unsaved work in it.
AppMutex=MusicMaker6.Running
CloseApplications=no
ChangesAssociations=yes

SourceDir={#StageDir}
OutputDir={#OutputDir}
OutputBaseFilename=EdnerRecords6-{#AppVersion}-x64-setup
Compression=lzma2/max
SolidCompression=yes

SetupIconFile={#SourcePath}\..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
UninstallDisplayName={#AppName}
WizardStyle=modern dynamic
WizardSmallImageFile={#SourcePath}\..\assets\branding\icon_256.png
WizardSmallImageFileDynamicDark={#SourcePath}\..\assets\branding\icon_256.png
ShowLanguageDialog=auto

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "fa"; MessagesFile: "compiler:Default.isl,{#SourcePath}\Persian.isl"

[CustomMessages]
en.ProjectFile=Edner records 6 project
fa.ProjectFile=پروژهٔ Edner records 6
en.ProjectFiles=Project files:
fa.ProjectFiles=فایل‌های پروژه:

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "associate"; Description: "{cm:AssocFileExtension,{#AppName},.mm6}"; GroupDescription: "{cm:ProjectFiles}"

[InstallDelete]
; What an older version had and this one has no more.
Type: filesandordirs; Name: "{app}\data"
; Up to 1.0.x the app was called "Music Maker 6": its program and shortcuts
; go, so that no shortcut starts the old version. An update keeps the folder
; it was installed in.
Type: files; Name: "{app}\music_maker_6.exe"
Type: files; Name: "{autoprograms}\Music Maker 6.lnk"
Type: files; Name: "{autodesktop}\Music Maker 6.lnk"

[Files]
Source: "*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Registry]
Root: HKA; Subkey: "Software\Classes\.mm6"; ValueType: string; ValueData: "{#ProgId}"; Flags: uninsdeletevalue uninsdeletekeyifempty; Tasks: associate
Root: HKA; Subkey: "Software\Classes\.mm6\OpenWithProgids"; ValueType: string; ValueName: "{#ProgId}"; ValueData: ""; Flags: uninsdeletevalue uninsdeletekeyifempty; Tasks: associate
Root: HKA; Subkey: "Software\Classes\{#ProgId}"; ValueType: string; ValueData: "{cm:ProjectFile}"; Flags: uninsdeletekey; Tasks: associate
Root: HKA; Subkey: "Software\Classes\{#ProgId}\DefaultIcon"; ValueType: string; ValueData: "{app}\{#AppExe},0"; Tasks: associate
Root: HKA; Subkey: "Software\Classes\{#ProgId}\shell\open\command"; ValueType: string; ValueData: """{app}\{#AppExe}"" ""%1"""; Tasks: associate

[Run]
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent

; Uninstalling leaves the user's own things alone: the projects, sounds and
; exports in the Music folder, and the settings.
