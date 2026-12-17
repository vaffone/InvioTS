@echo off
cd /d "%~dp0"
title Invio spese sanitarie 730 - Sistema TS
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0invio-730.ps1" -Ambiente Produzione
echo.
pause
