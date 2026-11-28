@echo off
rem Builds the compiler from its Marvin sources (src/main.marv) with itself, on Windows.
rem
rem   build.bat            seed compiler -> stage 1 -> stage 2 -> stage 3; stages 2 and 3 must be
rem                        byte-identical (the compiler reproduces itself); installs build\marvin.exe,
rem                        and build\marvin: the same compiler for Linux (built by stage 2); then
rem                        builds the test runner tests\run.marv with it: build\marvtest.exe and
rem                        build\marvtest
rem   build.bat --quick    seed compiler -> build\marvin.exe only (no self-check, no build\marvin), and
rem                        build\marvtest.exe
rem   build.bat --reseed   after a full build, also replaces the seeds with the new compilers
rem   build.bat --runner   only builds the test runner build\marvtest.exe with build\marvin.exe
rem                        (tests\run.bat does this before every run)
rem
rem A test run in progress keeps build\marvtest.exe and build\marvin.exe open, and Windows writes no
rem file of a running program. So each is built under another name and installed: one whose
rem bytes did not change (unchanged sources) is left as it is; a changed one replaces it, and a
rem running one is renamed away first (Windows allows that), as build\NAME.old*.exe, which a
rem later build removes once nothing runs it.
rem The seed is bootstrap\marvin.exe, a committed build of an earlier version of this same compiler
rem (override with MARVIN_SEED=path\to\marvin.exe). No other tool takes part in building the compiler.
rem build.sh is the same script for Linux; both produce byte-identical compilers.
setlocal
cd /d "%~dp0"
set "SEED=%MARVIN_SEED%"
if "%SEED%"=="" set "SEED=bootstrap\marvin.exe"
set "MODE="

:args
if "%~1"=="" goto run
if "%~1"=="--quick" (
  set "MODE=quick"
) else if "%~1"=="--reseed" (
  set "MODE=reseed"
) else if "%~1"=="--runner" (
  set "MODE=runner"
) else (
  echo usage: build.bat [--quick ^| --reseed ^| --runner]
  exit /b 2
)
shift
goto args

:run
if not exist build mkdir build
if "%MODE%"=="runner" (
  call :runner build\marvtest.exe
  if errorlevel 1 goto norunner
  exit /b 0
)
if not exist "%SEED%" (
  echo build: no seed compiler at %SEED%
  exit /b 1
)
rem the sources name the standard library relative to src/, so build from the repository root
"%SEED%" build --target windows src/main.marv -o build\marvin-stage1.exe
if errorlevel 1 (
  echo build: the seed compiler failed
  exit /b 1
)
if "%MODE%"=="quick" (
  call :install build\marvin-stage1.exe build\marvin.exe
  if errorlevel 1 exit /b 1
  call :runner build\marvtest.exe
  if errorlevel 1 goto norunner
  echo build: build\marvin.exe ^(quick, not self-checked^)
  exit /b 0
)
build\marvin-stage1.exe build --target windows src/main.marv -o build\marvin-stage2.exe
if errorlevel 1 (
  echo build: stage 1 failed to compile the compiler
  exit /b 1
)
build\marvin-stage2.exe build --target windows src/main.marv -o build\marvin-stage3.exe
if errorlevel 1 (
  echo build: stage 2 failed to compile the compiler
  exit /b 1
)
rem the Linux compiler, from the same stage
build\marvin-stage2.exe build --target linux src/main.marv -o build\marvin.new
if errorlevel 1 (
  echo build: stage 2 failed to compile the compiler for Linux
  exit /b 1
)
rem fc /b: 0 = identical, 1 = different, 2 = could not compare (Wine's fc does not support /b)
set "SAME=checked"
fc /b build\marvin-stage2.exe build\marvin-stage3.exe >nul
if errorlevel 2 (
  set "SAME=not compared"
  echo build: warning: fc could not compare stage 2 and stage 3
) else if errorlevel 1 (
  echo build: FAIL: stage 2 and stage 3 differ ^(the compiler does not reproduce itself^)
  exit /b 1
)
call :install build\marvin-stage2.exe build\marvin.exe
if errorlevel 1 exit /b 1
call :install build\marvin.new build\marvin
if errorlevel 1 exit /b 1
del build\marvin-stage1.exe build\marvin-stage3.exe
rem the test runner (tests\run.bat starts it), built by the new compiler
call :runner build\marvtest.exe
if errorlevel 1 goto norunner
call :runner build\marvtest --target linux
if errorlevel 1 goto norunner
if "%SAME%"=="checked" (
  echo build: build\marvin.exe, self-compiled, stages 2 and 3 identical; build\marvin ^(Linux^)
) else (
  echo build: build\marvin.exe, self-compiled ^(stages 2 and 3 not compared^); build\marvin ^(Linux^)
)
if "%MODE%"=="reseed" (
  if not "%SAME%"=="checked" (
    echo build: FAIL: refusing to --reseed when stage 2 and stage 3 were not compared
    exit /b 1
  )
  if not exist bootstrap mkdir bootstrap
  copy /y build\marvin.exe bootstrap\marvin.exe >nul
  copy /y build\marvin bootstrap\marvin >nul
  echo build: bootstrap\marvin.exe and bootstrap\marvin updated
)
exit /b 0

:norunner
echo build: FAIL: build\marvin.exe does not compile the test runner tests\run.marv
exit /b 1

rem the test runner %1 (build\marvtest.exe, build\marvtest), built by build\marvin.exe with the options
rem %2 %3 and installed; errorlevel 1 if it cannot be built or installed
:runner
build\marvin.exe build %2 %3 tests/run.marv -o "%~dpn1.new%~x1"
if errorlevel 1 exit /b 1
call :install "%~dpn1.new%~x1" "%~1"
exit /b %errorlevel%

rem moves the new file %1 to %2 as described at the top (the same bytes: %1 is removed and %2
rem stays as it is); errorlevel 1 if %2 cannot be replaced
:install
del "%~dpn2.old*%~x2" >nul 2>&1
fc /b "%~1" "%~2" >nul 2>&1
if errorlevel 1 goto install_new
del "%~1"
exit /b 0
:install_new
move /y "%~1" "%~2" >nul 2>&1
if not errorlevel 1 exit /b 0
move /y "%~2" "%~dpn2.old%RANDOM%%~x2" >nul 2>&1
move /y "%~1" "%~2" >nul
if errorlevel 1 (
  echo build: FAIL: cannot replace %~2 ^(the new file is %~1^)
  exit /b 1
)
exit /b 0
