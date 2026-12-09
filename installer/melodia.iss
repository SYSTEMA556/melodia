; Melodia の Windows インストーラー（Inno Setup）
; GitHub Actions で /DMyAppVersion=1.0.<ビルド番号> を渡してビルドする

#define MyAppName "barefoot"
#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif

[Setup]
; アプリを見分ける ID（変えないこと。変えると上書きインストールできなくなる）
AppId={{8F3B2C4A-6D1E-4B7A-9C2F-5A1D3E7B9C10}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher=SYSTEMA556
AppPublisherURL=https://github.com/SYSTEMA556/melodia
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
; 管理者権限なしで入れられる（自分だけ）。インストール時に「すべてのユーザー」も選べる
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
OutputDir=..\dist
OutputBaseFilename=melodia-setup
SetupIconFile=melodia.ico
UninstallDisplayIcon={app}\melodia.exe
UninstallDisplayName={#MyAppName}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; 更新時、起動中の barefoot を閉じてから入れ替える
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "japanese"; MessagesFile: "compiler:Languages\Japanese.isl"

[Tasks]
Name: "desktopicon"; Description: "デスクトップにアイコンを作る"; GroupDescription: "アイコン:"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\melodia.exe"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\melodia.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\melodia.exe"; Description: "barefoot を起動する"; Flags: nowait postinstall skipifsilent
