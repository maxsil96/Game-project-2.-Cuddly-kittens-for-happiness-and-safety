@echo off
cd /d "%~dp0"
where py >nul 2>nul
if not errorlevel 1 (
  py -3 tools\network_authoring\server.py
) else (
  python tools\network_authoring\server.py
)
if errorlevel 1 pause
