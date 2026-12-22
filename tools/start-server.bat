@echo off
rem Startet den Server; ohne --map fragt er nach der Map. Optionen werden durchgereicht.
set "BIN=%~dp0..\build\server\coastzero-server.exe"
set "NEW=%~dp0..\server\target\release\coastzero-server.exe"
rem Einen neueren Build aus server\target uebernehmen.
if exist "%NEW%" xcopy /D /Y /Q "%NEW%" "%~dp0..\build\server\" >nul
if not exist "%BIN%" (
  echo Server fehlt - zuerst bauen: cargo build --release --manifest-path server\Cargo.toml
  pause
  exit /b 1
)
"%BIN%" %*
if errorlevel 1 pause
