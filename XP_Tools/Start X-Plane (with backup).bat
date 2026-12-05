@echo off
rem Saves a backup of your X-Plane settings and the last flight's Log.txt, then starts X-Plane.
rem Tip: right-click this file > Show more options > Send to > Desktop (create shortcut), and start X-Plane from that shortcut.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0XP-Backup-and-Launch.ps1"
if errorlevel 1 pause
