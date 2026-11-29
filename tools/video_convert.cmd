@echo off
rem Atmo video converter: drag a video file onto this, or double-click it. Needs ffmpeg (winget install Gyan.FFmpeg)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0video_convert.ps1" -Ask "%~1"
pause
