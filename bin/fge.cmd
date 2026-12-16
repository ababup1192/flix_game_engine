@echo off
rem fge — bin/ の検査・要約ツールの呼び口 (Windows の cmd / PowerShell 用)。
rem 隣の bin/fge (sh) と同じことをする。中身は全部 bin\fge-go.exe が持っている。
rem
rem WhyNot: sh の方に任せないのは、Windows の素の cmd に sh が無いため
rem (Git Bash からは bin/fge の方が呼ばれる)。
setlocal
set "here=%~dp0"
set "fge_cli=%here%fge-go.exe"

if exist "%fge_cli%" goto run
if not exist "%here%..\go\go.mod" (
  echo fge: fge-go.exe is missing from this distribution. Restore it from your engine package. 1>&2
  exit /b 127
)
where.exe go.exe >nul 2>&1
if errorlevel 1 (
  echo fge: Install the Go toolchain specified in go/go.mod to build fge-go.exe. 1>&2
  exit /b 127
)
setlocal
set "CGO_ENABLED=0"
go.exe -C "%here%..\go" build -ldflags="-s -w" -o "%fge_cli%" .
if errorlevel 1 exit /b %ERRORLEVEL%
endlocal

:run
"%fge_cli%" %*
exit /b %ERRORLEVEL%
