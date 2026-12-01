@echo off
rem Startet den CapCut-MCP-Server unter Windows (Pfad zu dieser Datei in der
rem MCP-Konfiguration eintragen). Braucht keine Anpassung mehr: der Ordner
rem wird aus dem Speicherort dieser Datei ermittelt.
rem
rem Bevorzugt ein vorgebautes Release (schneller Start, kein Kompilieren):
rem   set MIX_ENV=prod
rem   mix release --overwrite
rem Ohne Release wird `mix run --no-halt` verwendet.
setlocal
cd /d "%~dp0"

set "REL=%~dp0_build\prod\rel\capcut_mcp\bin\capcut_mcp.bat"
if exist "%REL%" (
  call "%REL%" start
  exit /b %ERRORLEVEL%
)

set "MIX=mix"
if exist "%USERPROFILE%\elixir\bin\mix.bat" set "MIX=%USERPROFILE%\elixir\bin\mix.bat"
call "%MIX%" run --no-halt
