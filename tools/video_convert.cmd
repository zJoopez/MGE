@echo off
rem Atmo video converter: drag a video file onto this, or double-click it. Needs ffmpeg (winget install Gyan.FFmpeg)
rem After each one it offers another (a new PowerShell each time: a failed one doesn't end it)
set "video=%~1"
:convert
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0video_convert.ps1" -Ask "%video%"
echo.
choice /c yn /n /m "Convert another one? [y/n] "
if errorlevel 2 goto :eof
set "video="
goto convert
