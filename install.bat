@echo off
rem P13Tweaks installer and updater for WoW Forever. No Git needed.
rem First time: on GitHub click Code > Download ZIP, extract it, double-click install.bat.
rem To update later: double-click the same install.bat again. It always downloads the newest version
rem from GitHub and copies it into WoW Forever's Interface\AddOns\P13Tweaks folder.
rem It ends with a full-window banner:
rem    GREEN  = the newest version is installed
rem    YELLOW = GitHub could not be reached: installed the version in this folder, may not be newest
rem    RED    = not installed, and why
rem and then says whether WoW needs a full restart, a /reload, or nothing.
rem WoW not found? Drag the World of Warcraft folder onto this file.
rem The developer's Git folder is linked into WoW with link.bat instead; install.bat does nothing there.
setlocal EnableDelayedExpansion
title P13Tweaks installer
set "HERE=%~dp0"
set "HERE=!HERE:~0,-1!"
set "ZIPURL=https://codeload.github.com/Parad0x13/P13Tweaks/zip/refs/heads/main"
set "WORK=%TEMP%\P13Tweaks_install"
set "BAD="
set "WHY="
set "WHY2="
set "ONLINE=0"
set "CHANGED=0"
set "RESTART=0"
set "RUNNING=0"
set "OLDVER=none"
set "NEWVER=?"
set "SRC="
set "FOREVER="

echo ==================================================================
echo    P13Tweaks installer for WoW Forever
echo ==================================================================
echo.

if not exist "!HERE!\.git\" goto notdev
echo This is the developer's Git folder. It is linked into WoW with link.bat,
echo so install.bat does nothing here. Use "git pull" to update it.
echo.
pause
exit /b
:notdev

rem ---- 1. Get the newest version from GitHub; if that fails, use the files next to this script
echo Downloading the newest P13Tweaks from GitHub...
if exist "!WORK!\" rd /s /q "!WORK!"
mkdir "!WORK!"
curl.exe -s -f -L -o "!WORK!\p13.zip" "!ZIPURL!"
if errorlevel 1 goto offline
tar -xf "!WORK!\p13.zip" -C "!WORK!"
if errorlevel 1 goto offline
for /d %%D in ("!WORK!\*") do if exist "%%D\P13Tweaks.toc" set "SRC=%%D"
if not defined SRC goto offline
set "ONLINE=1"
goto havesrc
:offline
echo Could not download from GitHub.
if exist "!HERE!\P13Tweaks.toc" if exist "!HERE!\Core.lua" set "SRC=!HERE!"
if not defined SRC goto nosrc
echo Installing the version in this folder instead.
goto havesrc
:nosrc
set "BAD=NOT INSTALLED"
set "WHY=Could not download P13Tweaks from GitHub, and there are no addon files next to install.bat."
set "WHY2=Check the internet connection and run install.bat again."
goto report
:havesrc
call :tocver NEWVER "!SRC!\P13Tweaks.toc"
echo Version to install: !NEWVER!

rem ---- 2. Find WoW Forever: dragged-on folder, registry, usual folders on every drive, or ask
if not "%~1"=="" call :root "%~1"
for %%K in ("HKLM\SOFTWARE\WOW6432Node\Blizzard Entertainment\World of Warcraft" "HKLM\SOFTWARE\Blizzard Entertainment\World of Warcraft") do (
    for /f "tokens=2,*" %%A in ('reg query %%K /v InstallPath 2^>nul ^| findstr /i "InstallPath"') do call :root "%%B"
)
for %%D in (C D E F G H I J K L M N O P Q R S T U V W X Y Z) do (
    if exist "%%D:\" (
        call :root "%%D:\Program Files (x86)\World of Warcraft"
        call :root "%%D:\Program Files\World of Warcraft"
        call :root "%%D:\World of Warcraft"
        call :root "%%D:\Games\World of Warcraft"
    )
)
if defined FOREVER goto havewow
echo.
echo Couldn't find WoW Forever - a _forever_ folder - on this PC.
set "ASK="
set /p "ASK=Paste your World of Warcraft folder path and press Enter: "
if defined ASK set "ASK=!ASK:"=!"
if defined ASK call :root "!ASK!"
if defined FOREVER goto havewow
set "BAD=NOT INSTALLED"
set "WHY=Could not find WoW Forever on this PC."
set "WHY2=Drag the World of Warcraft folder onto install.bat, or paste its path when asked."
goto report
:havewow
set "ADDONS=!FOREVER!\Interface\AddOns"
set "T=!ADDONS!\P13Tweaks"
echo WoW Forever AddOns folder: !ADDONS!
if not exist "!ADDONS!\" mkdir "!ADDONS!"
tasklist /FI "IMAGENAME eq Wow.exe" /NH 2>nul | find /i "Wow.exe" >nul && set "RUNNING=1"

rem ---- 3. An old Git-era link at AddOns\P13Tweaks: remove only the link (never what it points to)
set "LINE="
for /f "delims=" %%L in ('dir /AL "!ADDONS!" 2^>nul ^| findstr /L /I /C:" P13Tweaks ["') do set "LINE=%%L"
if not defined LINE goto nolink
set "LT=!LINE:*[=!"
set "LT=!LT:~0,-1!"
echo Found a link to "!LT!" from the old Git setup - replacing it with a normal copy.
rd "!T!"
if not exist "!T!\" goto nolink
set "BAD=NOT INSTALLED"
set "WHY=Could not remove the old link at !T!"
set "WHY2=Close WoW and run install.bat again."
goto report
:nolink
if exist "!T!\P13Tweaks.toc" call :tocver OLDVER "!T!\P13Tweaks.toc"

rem ---- 4. What will change? New files or a changed file list in the .toc need a full WoW restart.
set "EXCL=/XD .git tools /XF *.bat *.md .git*"
set "NEWFILES=0"
set "ANYFILES=0"
for /f %%C in ('robocopy "!SRC!" "!T!" /MIR /L /NJH /NJS /NDL /NP !EXCL! ^| findstr /I /C:"New File" ^| find /c /v ""') do set "NEWFILES=%%C"
for /f %%C in ('robocopy "!SRC!" "!T!" /MIR /L /NJH /NJS /NDL /NP !EXCL! ^| findstr /I /C:"File" /C:"Newer" /C:"Older" /C:"Changed" ^| find /c /v ""') do set "ANYFILES=%%C"
if !ANYFILES! gtr 0 set "CHANGED=1"
if !NEWFILES! gtr 0 set "RESTART=1"
if "!OLDVER!"=="none" set "RESTART=1"
if "!OLDVER!"=="none" goto copy
findstr /V /B /C:"## Version:" "!T!\P13Tweaks.toc" > "!WORK!\old.toc"
findstr /V /B /C:"## Version:" "!SRC!\P13Tweaks.toc" > "!WORK!\new.toc"
fc /b "!WORK!\old.toc" "!WORK!\new.toc" >nul 2>nul || set "RESTART=1"

rem ---- 5. Copy. /MIR also deletes files that newer versions no longer have.
:copy
if "!CHANGED!"=="0" goto copied
echo Copying the addon into WoW...
robocopy "!SRC!" "!T!" /MIR /R:2 /W:1 /NJH /NJS /NDL /NFL /NP !EXCL! >nul
if errorlevel 8 (
    set "BAD=NOT INSTALLED"
    set "WHY=Copying the files into !T! failed."
    set "WHY2=Close WoW and run install.bat again. Still failing? Right-click install.bat and choose Run as administrator."
    goto report
)
:copied
set "HAVE=?"
if exist "!T!\P13Tweaks.toc" call :tocver HAVE "!T!\P13Tweaks.toc"
if "!HAVE!"=="!NEWVER!" goto report
set "BAD=NOT INSTALLED"
set "WHY=After copying, WoW's AddOns folder has version !HAVE! instead of !NEWVER!."
set "WHY2=Close WoW and run install.bat again."

rem ---- 6. The verdict
:report
if exist "!WORK!\" rd /s /q "!WORK!" 2>nul
echo.
echo.
if defined BAD goto report_bad
if "!ONLINE!"=="0" goto report_offline
color 2F
echo ##################################################################
echo #
echo #     YOU HAVE THE LATEST VERSION OF P13Tweaks:   !NEWVER!
echo #
echo ##################################################################
if "!OLDVER!"=="none" echo    Freshly installed.
if "!OLDVER!"=="none" goto nextsteps
if "!CHANGED!"=="0" echo    It was already up to date - nothing was changed.
if "!CHANGED!"=="1" if "!OLDVER!"=="!NEWVER!" echo    Repaired: some files were missing or different.
if "!CHANGED!"=="1" if not "!OLDVER!"=="!NEWVER!" echo    Updated from !OLDVER! to !NEWVER!.
goto nextsteps

:report_offline
color E0
echo ##################################################################
echo #
echo #     COULD NOT CHECK FOR UPDATES
echo #
echo ##################################################################
echo    GitHub could not be reached, so the version in this folder was installed:
echo    !NEWVER! - this may NOT be the newest version.
echo    Check the internet connection, then run install.bat again.
goto nextsteps

:report_bad
color 4F
echo ##################################################################
echo #
echo #     !BAD!
echo #
echo ##################################################################
echo    !WHY!
echo    !WHY2!
goto end

:nextsteps
echo.
echo ------------------------------------------------------------------
echo    WHAT TO DO NOW
echo ------------------------------------------------------------------
if "!CHANGED!"=="0" goto next_nothing
if "!RUNNING!"=="0" echo    Just start WoW as usual. Nothing else to do.
if "!RUNNING!"=="0" goto check
if "!RESTART!"=="1" goto next_restart
echo    WoW IS OPEN:  type  /reload  in the chat box to load the new version.
echo    No full restart needed.
goto check
:next_restart
echo    WoW IS OPEN:  QUIT WoW COMPLETELY AND START IT AGAIN.
echo    /reload is NOT enough this time: new addon files were added,
echo    and WoW only picks those up when it starts.
goto check
:next_nothing
if "!RUNNING!"=="1" echo    WoW is open: no /reload or restart needed.
if "!RUNNING!"=="0" echo    Just start WoW as usual.
:check
echo.
echo    To double-check in game: type /p13 - the window title shows v!NEWVER!
echo    Older number there? Type /reload. Still old? Quit WoW completely and restart it.
echo.
echo    To update in the future, just double-click this install.bat again.

:end
echo.
pause
exit /b


rem ======================================================================== helpers

rem ---- %1 = a WoW folder, or a _flavor_ folder inside it: sets FOREVER to its _forever_ folder
:root
if defined FOREVER exit /b
set "R=%~1"
if "!R:~-1!"=="\" set "R=!R:~0,-1!"
for %%P in ("!R!") do (
    set "LEAF=%%~nxP"
    set "PARENT=%%~dpP"
)
if "!LEAF:~0,1!!LEAF:~-1!"=="__" set "R=!PARENT:~0,-1!"
if exist "!R!\_forever_\" set "FOREVER=!R!\_forever_"
exit /b

rem ---- %1 = variable to receive the version, %2 = a .toc file
:tocver
set "TV=?"
for /f "tokens=2 delims=:" %%V in ('findstr /B /C:"## Version:" "%~2" 2^>nul') do set "TV=%%V"
set "%~1=!TV: =!"
exit /b
