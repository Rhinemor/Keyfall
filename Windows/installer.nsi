; Scripts/windows.py selects ARCH and generates a per-target file list.
; Directory cleanup is deliberately non-recursive.
Unicode true
RequestExecutionLevel user
ManifestDPIAware true
ManifestSupportedOS Win10
SetCompressor /FINAL zlib
!include "MUI2.nsh"
!include "x64.nsh"
!include "WinVer.nsh"
!include "${FILES}"

!define UNINSTALL_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\Keyfall"
Name "Keyfall (${ARCH})"
OutFile "${OUTPUT}"
InstallDir "$LOCALAPPDATA\Programs\Keyfall"
InstallDirRegKey HKCU "${UNINSTALL_KEY}" "InstallLocation"
VIProductVersion "${BUILD}"
VIAddVersionKey "ProductName" "Keyfall"
VIAddVersionKey "FileDescription" "Keyfall ${ARCH} 安装程序"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "LegalCopyright" "Keyfall 2026"

!define MUI_ICON "Windows/Keyfall.ico"
!define MUI_UNICON "Windows/Keyfall.ico"
!define MUI_ABORTWARNING
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_RUN "$INSTDIR\Keyfall.exe"
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "SimpChinese"

Function .onInit
  ${IfNot} ${AtLeastWin10}
    MessageBox MB_OK|MB_ICONSTOP "Keyfall 需要 Windows 10 或更高版本。" /SD IDOK
    Abort
  ${EndIf}
  ; NSIS runs in an x86 process. Inspect the OS native machine using
  ; IsWow64Process2 via x64.nsh, not the installer process architecture.
  !if "${ARCH}" == "arm64"
    ${IfNot} ${IsNativeARM64}
      MessageBox MB_OK|MB_ICONSTOP "此版本需要 Windows ARM64。请在 Intel 或 AMD 电脑上使用 x64 版。" /SD IDOK
      Abort
    ${EndIf}
  !else if "${ARCH}" == "x64"
    ${If} ${IsNativeARM64}
      ${IfNot} ${AtLeastWin11}
        MessageBox MB_OK|MB_ICONSTOP "请为此电脑安装 Keyfall ARM64 版。" /SD IDOK
        Abort
      ${EndIf}
    ${ElseIfNot} ${IsNativeAMD64}
      MessageBox MB_OK|MB_ICONSTOP "此版本需要 Windows x64 或 Windows 11 ARM64。" /SD IDOK
      Abort
    ${EndIf}
  !else
    !error "Unsupported target architecture"
  !endif
FunctionEnd

Section "Keyfall"
  SetShellVarContext current
  SetRegView 64
  !insertmacro InstallFiles
  SetOutPath "$INSTDIR"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateShortcut "$SMPROGRAMS\Keyfall.lnk" "$INSTDIR\Keyfall.exe"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayName" "Keyfall (${ARCH})"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "Publisher" "Keyfall"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayIcon" "$INSTDIR\Keyfall.exe"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegStr HKCU "${UNINSTALL_KEY}" "QuietUninstallString" '"$INSTDIR\Uninstall.exe" /S'
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "EstimatedSize" ${SIZE}
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "NoRepair" 1
SectionEnd

Section "Uninstall"
  SetShellVarContext current
  SetRegView 64
  SetOutPath "$TEMP"
  ClearErrors
  Delete "$INSTDIR\Keyfall.exe"
  IfErrors 0 +3
    MessageBox MB_OK|MB_ICONSTOP "请先退出 Keyfall，再重新卸载。" /SD IDOK
    Abort
  !insertmacro RemoveFiles
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  ReadRegStr $0 HKCU "${UNINSTALL_KEY}" "InstallLocation"
  ${If} $0 == "$INSTDIR"
    Delete "$SMPROGRAMS\Keyfall.lnk"
    DeleteRegKey HKCU "${UNINSTALL_KEY}"
  ${EndIf}
SectionEnd
