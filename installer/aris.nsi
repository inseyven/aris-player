; Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
; ARIS installer: per user (no administrator), updates in place
;
; Full setup (first installation, or when the mpv runtime changes):
;   makensis -DVERSION=0.1.0 -DRUNTIME=<id> -DSRC=<folder> -DOUT=ARIS-Setup-0.1.0.exe -DICON=aris.ico aris.nsi
; Update (ARIS.exe only, needs an installation with the same runtime):
;   makensis -DUPDATE ... -DOUT=ARIS-Update-0.1.0.exe aris.nsi
; installer/build.sh does both. ARIS installs beside VISIV, never over it.
Target amd64-unicode  ; ARIS is 64-bit only
SetCompressor /SOLID lzma
SetCompressorDictSize 64

!include "MUI2.nsh"
!include "FileFunc.nsh"

Name "Aris Player"
OutFile "${OUT}"
InstallDir "$LOCALAPPDATA\Programs\ARIS"
InstallDirRegKey HKCU "Software\ARIS" "InstallDir"
RequestExecutionLevel user
!ifdef UPDATE
BrandingText "Aris Player ${VERSION} (update)"
!define KIND "update"
!else
BrandingText "Aris Player ${VERSION}"
!define KIND "setup"
!endif
VIProductVersion "${VERSION}.0"
VIAddVersionKey "ProductName" "Aris Player"
VIAddVersionKey "ProductVersion" "${VERSION}"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "FileDescription" "Aris Player ${VERSION} ${KIND}"
VIAddVersionKey "CompanyName" "Seyven"
VIAddVersionKey "LegalCopyright" "© 2026 Seyven. GPL-3.0-or-later."

!define MUI_ICON "${ICON}"
!define MUI_UNICON "${ICON}"
!define MUI_ABORTWARNING
!define MUI_FINISHPAGE_RUN "$INSTDIR\ARIS.exe"
!define MUI_FINISHPAGE_RUN_TEXT "Open Aris Player"

!ifndef UPDATE
!insertmacro MUI_PAGE_WELCOME
; the terms of use (accepted to install)
!insertmacro MUI_PAGE_LICENSE "${LICENSE}"
!endif
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "Spanish"
!insertmacro MUI_LANGUAGE "English"

!define UNINST "Software\Microsoft\Windows\CurrentVersion\Uninstall\ARIS"

!ifdef UPDATE
; an update only carries ARIS.exe: it needs an installation whose mpv
; runtime (libmpv-2.dll) is the one this ARIS.exe was built against
Function .onInit
    ReadRegStr $0 HKCU "Software\ARIS" "InstallDir"
    ReadRegStr $1 HKCU "Software\ARIS" "Runtime"
    StrCmp $0 "" needsFull
    IfFileExists "$0\libmpv-2.dll" 0 needsFull
    StrCmp $1 "${RUNTIME}" 0 needsFull
    StrCpy $INSTDIR $0
    Return
needsFull:
    StrCmp $LANGUAGE 1034 0 +3
        MessageBox MB_OK|MB_ICONINFORMATION "Esta actualización necesita Aris Player ya instalado con su instalador completo.$\n$\nInstala primero ARIS-Setup (la versión completa) y luego podrás actualizar con estos archivos pequeños." /SD IDOK
        Goto +2
        MessageBox MB_OK|MB_ICONINFORMATION "This update needs Aris Player installed with its full setup.$\n$\nInstall ARIS-Setup (the full version) first; after that these small updates work." /SD IDOK
    SetErrorLevel 2
    Quit
FunctionEnd
!endif

Section "ARIS"
    ; first installation? (updates keep the user's shortcut choices)
    ReadRegStr $R0 HKCU "Software\ARIS" "InstallDir"

    ; while this works, an ARIS opened by hand leaves at once (it would be
    ; closed below, or keep ARIS.exe open): this one opens it when done
    System::Call 'kernel32::CreateMutexW(p 0, i 0, w "ARIS.Updating") p .R5'

    ; run by ARIS's own updater (silent, /RELAUNCH, /PID=<its process>): ARIS
    ; saves and leaves by itself; that process is waited for, and ended only
    ; if it has not left after a while
    ${GetParameters} $R1
    ClearErrors
    ${GetOptions} $R1 "/PID=" $R3
    IfErrors killAll 0
    System::Call 'kernel32::OpenProcess(i 0x00100001, i 0, i R3) p .R4'
    StrCmp $R4 0 waited 0
    System::Call 'kernel32::WaitForSingleObject(p R4, i 12000) i .R6'
    StrCmp $R6 0 closed 0
        System::Call 'kernel32::TerminateProcess(p R4, i 1)'
        System::Call 'kernel32::WaitForSingleObject(p R4, i 5000)'
closed:
    System::Call 'kernel32::CloseHandle(p R4)'
waited:
    Sleep 300
    Goto copied
killAll:
    ; (an older ARIS's updater, or the setup run by hand: a moment, then
    ; every running ARIS, which keeps its files open)
    ClearErrors
    ${GetOptions} $R1 "/RELAUNCH" $R2
    IfErrors +2 0
        Sleep 2000
    nsExec::Exec 'taskkill /IM ARIS.exe /F'
    Sleep 600
copied:

    SetOutPath "$INSTDIR"
    File "${SRC}\ARIS.exe"
!ifndef UPDATE
    File "${SRC}\libmpv-2.dll"
!endif
    ; protected video: Microsoft's WebView2 loader (it finds the WebView2 of Windows)
    File "${SRC}\WebView2Loader.dll"
    WriteRegStr HKCU "Software\ARIS" "Runtime" "${RUNTIME}"
    File "${SRC}\ARIS-diagnostico.bat"
    ; the terms of use and the third-party notices, beside the program
    File "/oname=LICENSE.txt" "${LICENSE}"
    File "/oname=THIRD-PARTY-NOTICES.txt" "${NOTICES}"
    WriteUninstaller "$INSTDIR\Uninstall ARIS.exe"

    ; (its name until 1.0.0 was ARIS: the shortcuts there take the new one)
    Delete "$SMPROGRAMS\ARIS.lnk"
    CreateShortcut "$SMPROGRAMS\Aris Player.lnk" "$INSTDIR\ARIS.exe"
    IfFileExists "$DESKTOP\ARIS.lnk" 0 +3
        Delete "$DESKTOP\ARIS.lnk"
        CreateShortcut "$DESKTOP\Aris Player.lnk" "$INSTDIR\ARIS.exe"
    StrCmp $R0 "" 0 noDesktop
    CreateShortcut "$DESKTOP\Aris Player.lnk" "$INSTDIR\ARIS.exe"
noDesktop:

    WriteRegStr HKCU "Software\ARIS" "InstallDir" "$INSTDIR"
    WriteRegStr HKCU "Software\ARIS" "Version" "${VERSION}"
    WriteRegStr HKCU "${UNINST}" "DisplayName" "Aris Player"
    WriteRegStr HKCU "${UNINST}" "DisplayVersion" "${VERSION}"
    WriteRegStr HKCU "${UNINST}" "Publisher" "Seyven"
    WriteRegStr HKCU "${UNINST}" "DisplayIcon" "$INSTDIR\ARIS.exe"
    WriteRegStr HKCU "${UNINST}" "InstallLocation" "$INSTDIR"
    WriteRegStr HKCU "${UNINST}" "UninstallString" '"$INSTDIR\Uninstall ARIS.exe"'
    WriteRegStr HKCU "${UNINST}" "QuietUninstallString" '"$INSTDIR\Uninstall ARIS.exe" /S'
    WriteRegDWORD HKCU "${UNINST}" "NoModify" 1
    WriteRegDWORD HKCU "${UNINST}" "NoRepair" 1
    ${GetSize} "$INSTDIR" "/S=0K" $0 $1 $2
    WriteRegDWORD HKCU "${UNINST}" "EstimatedSize" "$0"

    ; ARIS was registered for the media types: point them at this copy
    ReadRegStr $0 HKCU "Software\RegisteredApplications" "ARIS"
    StrCmp $0 "" +2 0
        ExecWait '"$INSTDIR\ARIS.exe" --register-file-types --quiet'

    ; done: ARIS may open again
    System::Call 'kernel32::CloseHandle(p R5)'

    ; run by ARIS's own updater: open it again
    ClearErrors
    ${GetOptions} $R1 "/RELAUNCH" $R2
    IfErrors +2 0
        Exec '"$INSTDIR\ARIS.exe"'
SectionEnd

Section "Uninstall"
    nsExec::Exec 'taskkill /IM ARIS.exe /F'
    Sleep 600
    ExecWait '"$INSTDIR\ARIS.exe" --unregister-file-types'
    Delete "$INSTDIR\ARIS.exe"
    Delete "$INSTDIR\libmpv-2.dll"
    Delete "$INSTDIR\WebView2Loader.dll"
    Delete "$INSTDIR\ARIS-diagnostico.bat"
    Delete "$INSTDIR\LICENSE.txt"
    Delete "$INSTDIR\THIRD-PARTY-NOTICES.txt"
    Delete "$INSTDIR\Uninstall ARIS.exe"
    RMDir "$INSTDIR"
    Delete "$SMPROGRAMS\Aris Player.lnk"
    Delete "$DESKTOP\Aris Player.lnk"
    DeleteRegKey HKCU "${UNINST}"
    DeleteRegKey HKCU "Software\ARIS"
SectionEnd
