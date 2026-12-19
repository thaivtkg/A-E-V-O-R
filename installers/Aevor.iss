[Setup]
AppName=Aevor
AppVersion=0.4.0
DefaultDirName={localappdata}\Programs\Aevor
PrivilegesRequired=lowest
OutputDir=..\dist
OutputBaseFilename=AevorSetup
SetupIconFile=..\apps\desktop\aevor.ico
Compression=lzma2/ultra64
SolidCompression=yes
ArchitecturesAllowed=x64compatible
[Files]
Source: "..\dist\Aevor\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
[Icons]
Name: "{userprograms}\Aevor"; Filename: "{app}\Aevor.exe"
[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "Aevor"; Flags: uninsdeletevalue
