Unicode true
!include "MUI2.nsh"
!include "x64.nsh"

!ifndef PAYLOAD
  !define PAYLOAD "..\build\windows\x64\runner\Release"
!endif
!ifndef OUTPUT
  !define OUTPUT "..\dist\REVOLVIX-Setup.exe"
!endif
!ifndef CRT
  !error "Pass /DCRT=<MSVC x64 redistributable CRT directory>."
!endif

Name "REVOLVIX"
OutFile "${OUTPUT}"
InstallDir "$LOCALAPPDATA\Programs\REVOLVIX"
RequestExecutionLevel user
SetCompressor /SOLID lzma
VIProductVersion "0.1.0.1"
VIAddVersionKey "ProductName" "REVOLVIX"
VIAddVersionKey "FileDescription" "REVOLVIX Windows installer"
VIAddVersionKey "FileVersion" "0.1.0"
VIAddVersionKey "LegalCopyright" "Copyright © 2026 REVOLVIX"

!define APP_UNINSTALL "Software\Microsoft\Windows\CurrentVersion\Uninstall\REVOLVIX"
!define MUI_ABORTWARNING
!define MUI_ICON "..\windows\runner\resources\app_icon.ico"
!define MUI_UNICON "..\windows\runner\resources\app_icon.ico"
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

Function .onInit
  ${IfNot} ${RunningX64}
    MessageBox MB_OK|MB_ICONSTOP "REVOLVIX requires 64-bit Windows."
    Abort
  ${EndIf}
  SetShellVarContext current
  SetRegView 64
  StrCpy $INSTDIR "$LOCALAPPDATA\Programs\REVOLVIX"
  IfFileExists "$INSTDIR\Uninstall.exe" +3 0
  IfFileExists "$INSTDIR\*.*" 0 +2
  Abort "REVOLVIX's installation folder contains unrecognized files."
FunctionEnd

Section "REVOLVIX"
  SetOutPath "$INSTDIR"
  File "${PAYLOAD}\revolvix.exe"
  File "${PAYLOAD}\*.dll"
  File "${CRT}\msvcp140.dll"
  File "${CRT}\msvcp140_1.dll"
  File "${CRT}\msvcp140_2.dll"
  File "${CRT}\vcruntime140.dll"
  File "${CRT}\vcruntime140_1.dll"
  SetOutPath "$INSTDIR\data"
  File /r "${PAYLOAD}\data\*"
  SetOutPath "$INSTDIR"
  CreateShortcut "$SMPROGRAMS\REVOLVIX.lnk" "$INSTDIR\revolvix.exe"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  WriteRegStr HKCU "${APP_UNINSTALL}" "DisplayName" "REVOLVIX"
  WriteRegStr HKCU "${APP_UNINSTALL}" "DisplayVersion" "0.1.0"
  WriteRegStr HKCU "${APP_UNINSTALL}" "Publisher" "REVOLVIX"
  WriteRegStr HKCU "${APP_UNINSTALL}" "DisplayIcon" "$INSTDIR\revolvix.exe"
  WriteRegStr HKCU "${APP_UNINSTALL}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${APP_UNINSTALL}" "UninstallString" '$\"$INSTDIR\Uninstall.exe$\"'
  WriteRegDWORD HKCU "${APP_UNINSTALL}" "NoModify" 1
  WriteRegDWORD HKCU "${APP_UNINSTALL}" "NoRepair" 1
SectionEnd

Section "Uninstall"
  SetShellVarContext current
  SetRegView 64
  StrCmp $INSTDIR "$LOCALAPPDATA\Programs\REVOLVIX" +2
  Abort "Open the uninstaller from the REVOLVIX installation folder."
  Delete "$SMPROGRAMS\REVOLVIX.lnk"
  Delete "$INSTDIR\revolvix.exe"
  Delete "$INSTDIR\app_links_plugin.dll"
  Delete "$INSTDIR\dartjni.dll"
  Delete "$INSTDIR\file_selector_windows_plugin.dll"
  Delete "$INSTDIR\flutter_secure_storage_windows_plugin.dll"
  Delete "$INSTDIR\flutter_windows.dll"
  Delete "$INSTDIR\just_audio_windows_plugin.dll"
  Delete "$INSTDIR\url_launcher_windows_plugin.dll"
  Delete "$INSTDIR\sqlite3.dll"
  Delete "$INSTDIR\msvcp140.dll"
  Delete "$INSTDIR\msvcp140_1.dll"
  Delete "$INSTDIR\msvcp140_2.dll"
  Delete "$INSTDIR\vcruntime140.dll"
  Delete "$INSTDIR\vcruntime140_1.dll"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir /r "$INSTDIR\data"
  RMDir "$INSTDIR"
  DeleteRegKey HKCU "${APP_UNINSTALL}"
SectionEnd
