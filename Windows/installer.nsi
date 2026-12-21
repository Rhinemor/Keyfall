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
!define MIDI_PROGID "Keyfall.MIDI"
!define MIDI_CLASS "Software\Classes\${MIDI_PROGID}"
!define APP_CLASS "Software\Classes\Applications\Keyfall.exe"
!define CAPABILITIES "Software\Keyfall\Capabilities"
!define OPEN_COMMAND '"$INSTDIR\Keyfall.exe" "%1"'
!define APP_ICON '"$INSTDIR\Keyfall.exe",0'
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

; Advertise supported formats. Windows keeps control of the user's defaults.
!macro SupportExtension ext
  WriteRegStr HKCU "Software\Classes\${ext}\OpenWithProgids" "${MIDI_PROGID}" ""
  WriteRegStr HKCU "${APP_CLASS}\SupportedTypes" "${ext}" ""
  WriteRegStr HKCU "${CAPABILITIES}\FileAssociations" "${ext}" "${MIDI_PROGID}"
!macroend

Function RegisterMIDI
  WriteRegStr HKCU "${MIDI_CLASS}" "" "MIDI 乐曲"
  WriteRegStr HKCU "${MIDI_CLASS}\DefaultIcon" "" '${APP_ICON}'
  WriteRegStr HKCU "${MIDI_CLASS}\shell\open\command" "" '${OPEN_COMMAND}'
  WriteRegStr HKCU "${APP_CLASS}" "FriendlyAppName" "Keyfall"
  WriteRegStr HKCU "${APP_CLASS}\shell\open\command" "" '${OPEN_COMMAND}'
  WriteRegStr HKCU "${CAPABILITIES}" "ApplicationName" "Keyfall"
  WriteRegStr HKCU "${CAPABILITIES}" "ApplicationDescription" "播放 MIDI 乐曲，跟随瀑布音符练习。"
  WriteRegStr HKCU "${CAPABILITIES}" "ApplicationIcon" '${APP_ICON}'
  !insertmacro SupportExtension ".mid"
  !insertmacro SupportExtension ".midi"
  WriteRegStr HKCU "Software\RegisteredApplications" "Keyfall" "${CAPABILITIES}"
  System::Call 'shell32::SHChangeNotify(i 0x08000000, i 0, p 0, p 0)'
FunctionEnd

!macro RemoveOpenVerb root
  DeleteRegValue HKCU "${root}\shell\open\command" ""
  DeleteRegKey /ifempty HKCU "${root}\shell\open\command"
  DeleteRegKey /ifempty HKCU "${root}\shell\open"
  DeleteRegKey /ifempty HKCU "${root}\shell"
!macroend

!macro RemoveOpenWith ext
  DeleteRegValue HKCU "Software\Classes\${ext}\OpenWithProgids" "${MIDI_PROGID}"
  DeleteRegKey /ifempty HKCU "Software\Classes\${ext}\OpenWithProgids"
  DeleteRegKey /ifempty HKCU "Software\Classes\${ext}"
!macroend

Function un.UnregisterMIDI
  ; A newer installation or a different copy may own any of these entries.
  ReadRegStr $1 HKCU "${MIDI_CLASS}\shell\open\command" ""
  ${If} $1 == '${OPEN_COMMAND}'
    !insertmacro RemoveOpenWith ".mid"
    !insertmacro RemoveOpenWith ".midi"
    !insertmacro RemoveOpenVerb "${MIDI_CLASS}"
    DeleteRegValue HKCU "${MIDI_CLASS}\DefaultIcon" ""
    DeleteRegKey /ifempty HKCU "${MIDI_CLASS}\DefaultIcon"
    DeleteRegValue HKCU "${MIDI_CLASS}" ""
    DeleteRegKey /ifempty HKCU "${MIDI_CLASS}"
  ${EndIf}
  ReadRegStr $1 HKCU "${APP_CLASS}\shell\open\command" ""
  ${If} $1 == '${OPEN_COMMAND}'
    !insertmacro RemoveOpenVerb "${APP_CLASS}"
    DeleteRegValue HKCU "${APP_CLASS}\SupportedTypes" ".mid"
    DeleteRegValue HKCU "${APP_CLASS}\SupportedTypes" ".midi"
    DeleteRegKey /ifempty HKCU "${APP_CLASS}\SupportedTypes"
    DeleteRegValue HKCU "${APP_CLASS}" "FriendlyAppName"
    DeleteRegKey /ifempty HKCU "${APP_CLASS}"
  ${EndIf}
  ReadRegStr $1 HKCU "${CAPABILITIES}" "ApplicationIcon"
  ${If} $1 == '${APP_ICON}'
    ReadRegStr $1 HKCU "Software\RegisteredApplications" "Keyfall"
    ${If} $1 == "${CAPABILITIES}"
      DeleteRegValue HKCU "Software\RegisteredApplications" "Keyfall"
    ${EndIf}
    DeleteRegValue HKCU "${CAPABILITIES}\FileAssociations" ".mid"
    DeleteRegValue HKCU "${CAPABILITIES}\FileAssociations" ".midi"
    DeleteRegKey /ifempty HKCU "${CAPABILITIES}\FileAssociations"
    DeleteRegValue HKCU "${CAPABILITIES}" "ApplicationName"
    DeleteRegValue HKCU "${CAPABILITIES}" "ApplicationDescription"
    DeleteRegValue HKCU "${CAPABILITIES}" "ApplicationIcon"
    DeleteRegKey /ifempty HKCU "${CAPABILITIES}"
    DeleteRegKey /ifempty HKCU "Software\Keyfall"
  ${EndIf}
  System::Call 'shell32::SHChangeNotify(i 0x08000000, i 0, p 0, p 0)'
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
  Call RegisterMIDI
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
    Call un.UnregisterMIDI
    Delete "$SMPROGRAMS\Keyfall.lnk"
    DeleteRegKey HKCU "${UNINSTALL_KEY}"
  ${EndIf}
SectionEnd
