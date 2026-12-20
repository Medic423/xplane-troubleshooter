@echo off
rem X-Plane Troubleshooter - main menu. Keep this file in the XP_Tools folder, inside your X-Plane 12 folder.
setlocal
title X-Plane Troubleshooter
set "TOOLS=%~dp0"
cd /d "%TOOLS%"
if not exist "%TOOLS%..\X-Plane.exe" goto notinstalled

:menu
cls
echo.
echo   X-PLANE TROUBLESHOOTER  (1.0 beta 3)
echo   ====================================
echo   A flight data recorder for X-Plane 12 performance.
echo.
echo   FLYING
echo     1  Start X-Plane  (saves a backup of your settings first)
echo     2  Flight report  (what happened on a recent flight - opens in your browser)
echo.
echo   CHECK AND FIX YOUR ADD-ONS  (quit X-Plane first)
echo     3  Install Check  (looks for problems - changes nothing)
echo     4  Fix install problems  (asks before every change)
echo     5  Undo the last fix
echo     6  Delete the holding folder  (frees disk space - can't be undone)
echo.
echo   WHEN SOMETHING IS WRONG  (quit X-Plane first)
echo     7  Safe Mode  (take add-on plugins out, or put them back)
echo     8  Restore your settings from a backup
echo.
echo     H  Help - open the README
echo     Q  Quit
echo.
choice /c 12345678HQ /n /m "  Type a number or letter: "
set k=%errorlevel%
if %k%==10 goto :eof
if %k%==9 (start "" notepad "%TOOLS%README.txt" & goto menu)
if %k%==1 (call :run XP-Backup-and-Launch.ps1 & goto menu)
if %k%==2 (call :run XP-Flight-Report.ps1 -Pick & goto menu)
if %k%==3 (call :run XP-Install-Check.ps1 & goto menu)
if %k%==4 (call :run XP-Fix-Install.ps1 & goto menu)
if %k%==5 (call :run XP-Undo-Fix.ps1 & goto menu)
if %k%==6 (call :run XP-Delete-Holding.ps1 & goto menu)
if %k%==7 (call :run XP-Safe-Mode.ps1 & goto menu)
if %k%==8 (call :run XP-Restore.ps1 & goto menu)
goto menu

:run
cls
powershell -NoProfile -ExecutionPolicy Bypass -File "%TOOLS%%~1" %2
echo.
echo   Press any key to go back to the menu.
pause >nul
goto :eof

:notinstalled
cls
echo.
echo   This copy of the X-Plane Troubleshooter isn't installed yet.
echo   It is in:  %TOOLS%
echo.
echo   Copy the XP_Tools folder into your X-Plane 12 folder - the folder that has
echo   X-Plane.exe in it - and run "X-Plane Troubleshooter.bat" from there.
echo   README section 1 has the steps.
echo.
choice /c HQ /n /m "  H = open the README,  Q = quit: "
if errorlevel 2 goto :eof
start "" notepad "%TOOLS%README.txt"
goto :eof
