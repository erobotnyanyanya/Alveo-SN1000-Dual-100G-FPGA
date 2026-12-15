@echo off
setlocal
pushd "%~dp0" || exit /b 1
set "VSROOT="
for /f "usebackq tokens=*" %%i in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "VSROOT=%%i"
if not defined VSROOT (
    echo MSVC x64 not found
    goto fail
)
call "%VSROOT%\Common7\Tools\VsDevCmd.bat" -no_logo -arch=x64 -host_arch=x64 || goto fail
if not exist out mkdir out
cl /nologo /TC /std:c17 /W4 /WX /O2 /sdl /MT /Foout\ /Feout\test_abi.exe onic_abi.c test_abi.c || goto fail
out\test_abi.exe || goto fail
cl /nologo /TC /std:c17 /W4 /WX /O2 /sdl /MT /Foout\ /Feout\example.exe onic_abi.c example.c || goto fail
out\example.exe || goto fail
popd
exit /b 0
:fail
popd
exit /b 1
