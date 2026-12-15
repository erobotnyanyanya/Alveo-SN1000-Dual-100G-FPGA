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
if not exist out\ring\kernel mkdir out\ring\kernel
rem Compile the library with kernel restrictions. No driver is linked or installed.
cl /nologo /TC /std:c17 /W4 /WX /O2 /kernel /Zl /c /Foout\ring\kernel\ onic_abi.c ring.c || goto fail
cl /nologo /TC /std:c17 /W4 /WX /O2 /sdl /MT /Foout\ring\ /Feout\ring\test_ring.exe onic_abi.c ring.c test_ring.c || goto fail
out\ring\test_ring.exe || goto fail
popd
exit /b 0
:fail
popd
exit /b 1
