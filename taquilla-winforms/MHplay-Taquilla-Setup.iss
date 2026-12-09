#ifndef MyAppVersion
  #define MyAppVersion "1.0.0.0"
#endif

[Setup]
AppId={{8E4C7A21-6F3B-4A9D-9E12-7F5C8D3A1B04}
AppName=MHplay Taquilla
AppVersion={#MyAppVersion}
AppVerName=MHplay Taquilla v{#MyAppVersion}
AppPublisher=MHplay
DefaultDirName={localappdata}\MHplay\App
DefaultGroupName=MHplay Taquilla
DisableProgramGroupPage=yes
DisableDirPage=yes
PrivilegesRequired=lowest
OutputDir=installer-out
OutputBaseFilename=MHplay-Taquilla-Setup
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
CloseApplicationsFilter=MHplay-Taquilla.exe
SetupIconFile=app.ico
UninstallDisplayIcon={app}\MHplay-Taquilla.exe

[Languages]
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"

[Tasks]
Name: "desktopicon"; Description: "Crear acceso directo en el Escritorio"; GroupDescription: "Accesos directos:";

[Files]
Source: "release\MHplay-Taquilla.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "release\MHplay-Taquilla.exe.config"; DestDir: "{app}"; Flags: ignoreversion
Source: "release\mhplay-config.ini"; DestDir: "{app}"; Flags: onlyifdoesntexist
Source: "release\LEEME.txt"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\MHplay Taquilla"; Filename: "{app}\MHplay-Taquilla.exe"
Name: "{autodesktop}\MHplay Taquilla"; Filename: "{app}\MHplay-Taquilla.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\MHplay-Taquilla.exe"; Description: "Abrir MHplay Taquilla"; Flags: nowait postinstall
