@echo off
rem Builds XPLoadMonitor in Release with Visual Studio's own build tools - no need to open Visual Studio.
rem The finished win.xpl is copied into X-Plane's plugins folder automatically (see CMakeLists.txt).
rem Quit X-Plane first, or the copy step fails because the plugin file is in use.
setlocal
cd /d "%~dp0"

set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if not exist "%VSWHERE%" (echo Can't find the Visual Studio installer tools. & goto fail)
for /f "usebackq delims=" %%i in (`"%VSWHERE%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "VS=%%i"
if not defined VS (echo Can't find a Visual Studio with the C++ tools installed. & goto fail)
echo Using Visual Studio in: %VS%

call "%VS%\VC\Auxiliary\Build\vcvars64.bat" >nul || (echo The C++ build setup failed. & goto fail)
set "CMAKE=%VS%\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe"
set "NINJA=%VS%\Common7\IDE\CommonExtensions\Microsoft\CMake\Ninja\ninja.exe"
if not exist "%CMAKE%" (echo Can't find cmake.exe in Visual Studio. & goto fail)

echo.
echo === Setting up the Release build ===
"%CMAKE%" -S . -B "out\build\x64-Release" -G Ninja -DCMAKE_BUILD_TYPE=Release "-DCMAKE_MAKE_PROGRAM=%NINJA%" || goto fail
echo.
echo === Building ===
"%CMAKE%" --build "out\build\x64-Release" || goto fail
echo.
echo BUILD SUCCEEDED.  out\build\x64-Release\win.xpl
pause
exit /b 0

:fail
echo.
echo BUILD FAILED - copy everything in this window into your bug report.
pause
exit /b 1
