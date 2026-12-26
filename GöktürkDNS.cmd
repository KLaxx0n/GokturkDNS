@echo off
if not exist "%~dpn0.exe" powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Derle.ps1"
start "" "%~dpn0.exe"
