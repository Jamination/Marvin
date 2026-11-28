@echo off
rem Conformance test runner on Windows. The runner itself is the Marvin program tests\run.marv (its
rem top describes the tests, the options and the targets); this script builds it with
rem build\marvin.exe as build\marvtest.exe (build.bat --runner) and starts it in the repository root.
rem Usage: tests\run.bat [-j N] [-v] [--target windows|linux] [path\to\marvin.exe] [filter]
rem One word alone is the filter unless it names a file: tests\run.bat -j 4 shaderc. The
rem arguments go to the runner unchanged.
rem On Linux: tests/run.sh.
setlocal
cd /d "%~dp0.."
if not exist build\marvin.exe (
  echo tests\run.bat: no build\marvin.exe: run build.bat first
  exit /b 2
)
rem (build.bat --runner leaves an unchanged runner as it is: another run may be using it)
call "%~dp0..\build.bat" --runner
if errorlevel 1 (
  echo tests\run.bat: build\marvin.exe cannot build the test runner tests\run.marv
  exit /b 2
)
build\marvtest.exe %*
exit /b %errorlevel%
