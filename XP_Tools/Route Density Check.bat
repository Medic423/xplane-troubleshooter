@echo off
REM Predicts airport object loads along a route. Keep this file next to XP-Route-Density.ps1.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0XP-Route-Density.ps1"
pause
