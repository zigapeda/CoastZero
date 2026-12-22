@echo off
rem Startet den Client direkt aus dem Projekt.
set "GODOT=%~dp0..\.tools\godot\Godot_v4.8-stable_win64.exe"
if not exist "%GODOT%" (
  echo Godot 4.8 fehlt in .tools\godot
  pause
  exit /b 1
)
start "" "%GODOT%" --path "%~dp0..\client"
