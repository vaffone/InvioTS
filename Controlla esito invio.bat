@echo off
cd /d "%~dp0"
title Esito invio 730 - Sistema TS
echo.
echo  Il numero di protocollo lo trovi nella ricevuta o nella finestra dell'invio.
set /p PROT= Numero di protocollo:
if "%PROT%"=="" goto fine
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0invio-730.ps1" -Ambiente Produzione -Protocollo %PROT% -AttesaSecondi 0
:fine
echo.
pause
