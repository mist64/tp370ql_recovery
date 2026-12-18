@echo off
rem NovaGo TP370QL: write UEFI boot files WITHOUT touching firmware NVRAM
rem (bcdboot hangs on the NVRAM write -> DPC watchdog BSOD on this machine).
rem Expects: S: = EFI system partition (FAT32), W: = Windows partition.
setlocal
if not exist W:\Windows\Boot\EFI\bootmgfw.efi (echo W:\Windows not found - assign letters first & exit /b 1)
if not exist S:\ (echo S: not found - assign letter to the EFI partition first & exit /b 1)
set BCD=S:\EFI\Microsoft\Boot\BCD
set OS={11111111-1111-1111-1111-111111111111}

echo === copying boot files
mkdir S:\EFI\Microsoft\Boot 2>nul
xcopy W:\Windows\Boot\EFI S:\EFI\Microsoft\Boot /s /e /h /i /y /q || exit /b 1
mkdir S:\EFI\Boot 2>nul
copy /y W:\Windows\Boot\EFI\bootmgfw.efi S:\EFI\Boot\bootaa64.efi || exit /b 1

echo === building BCD store (offline file, no firmware access)
if exist %BCD% del /f /a %BCD%
bcdedit /createstore %BCD% || exit /b 1
bcdedit /store %BCD% /create {bootmgr} /d "Windows Boot Manager" || exit /b 1
bcdedit /store %BCD% /set {bootmgr} device partition=S:
bcdedit /store %BCD% /set {bootmgr} path \EFI\Microsoft\Boot\bootmgfw.efi
bcdedit /store %BCD% /set {bootmgr} locale en-US
bcdedit /store %BCD% /set {bootmgr} timeout 3
bcdedit /store %BCD% /create %OS% /d "Windows 10" /application osloader || exit /b 1
bcdedit /store %BCD% /set {bootmgr} default %OS%
bcdedit /store %BCD% /set {bootmgr} displayorder %OS%
bcdedit /store %BCD% /set %OS% device partition=W:
bcdedit /store %BCD% /set %OS% osdevice partition=W:
bcdedit /store %BCD% /set %OS% path \Windows\system32\winload.efi
bcdedit /store %BCD% /set %OS% systemroot \Windows
bcdedit /store %BCD% /set %OS% locale en-US
bcdedit /store %BCD% /set %OS% nx OptIn
bcdedit /store %BCD% /set %OS% recoveryenabled No

rem Mark it as the SYSTEM store like bcdboot does. Without this, first boot fails in
rem Specialize: "BCD: File is not system store" -> "could not configure Windows to run
rem on this computer's hardware".
echo === marking BCD as system store
reg load HKLM\NOVAGOBCD %BCD% || exit /b 1
reg add HKLM\NOVAGOBCD\Description /v System /t REG_DWORD /d 1 /f
reg add HKLM\NOVAGOBCD\Description /v TreatAsSystem /t REG_DWORD /d 1 /f
reg query HKLM\NOVAGOBCD\Description
reg unload HKLM\NOVAGOBCD || exit /b 1

echo === result
bcdedit /store %BCD% /enum all
dir /s /b S:\EFI\Boot\bootaa64.efi %BCD%
echo.
echo DONE. Now: wpeutil shutdown, remove the USB stick, power on.
