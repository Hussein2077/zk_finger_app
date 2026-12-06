; Inno Setup 6 script for the ZK Fingerprint Agent.
; Build the agent first (flutter build windows --release in apps/zk_agent),
; then compile this file with ISCC.exe.
;
; It installs the agent, starts it at login, and registers zkagent:// so a
; web page can offer a "Start the agent" link.
; The ZKFinger driver is not included: install the ZKTeco SDK setup first,
; or add it under [Run] if your licence allows redistributing it.

#define AppName "ZK Fingerprint Agent"
#define AppVersion "1.0.0"
#define AppExe "zk_agent.exe"
#define BuildDir "..\apps\zk_agent\build\windows\x64\runner\Release"

[Setup]
AppId={{6CBD8A63-51B7-471B-9475-85AF7E9EF21B}
AppName={#AppName}
AppVersion={#AppVersion}
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
OutputBaseFilename=ZKFingerprintAgentSetup-{#AppVersion}
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
Compression=lzma2
SolidCompression=yes
PrivilegesRequired=admin

[Files]
Source: "{#BuildDir}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
; Edit allowedOrigins before building the installer, or per PC afterwards.
Source: "..\apps\zk_agent\zk_agent.example.json"; DestDir: "{app}"; DestName: "zk_agent.json"; Flags: onlyifdoesntexist uninsneveruninstall

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{group}\Uninstall {#AppName}"; Filename: "{uninstallexe}"

[Registry]
; Start with Windows for every user.
Root: HKLM; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "ZKFingerprintAgent"; ValueData: """{app}\{#AppExe}"""; Flags: uninsdeletevalue
; zkagent:// URL protocol.
Root: HKCR; Subkey: "zkagent"; ValueType: string; ValueData: "URL:ZK Fingerprint Agent"; Flags: uninsdeletekey
Root: HKCR; Subkey: "zkagent"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKCR; Subkey: "zkagent\shell\open\command"; ValueType: string; ValueData: """{app}\{#AppExe}"""

[Run]
Filename: "{app}\{#AppExe}"; Description: "Start {#AppName}"; Flags: nowait postinstall skipifsilent
