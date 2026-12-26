@echo off
rem Starts sleep-doctor. Windows asks for administrator rights.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0sleepdoc.ps1"
