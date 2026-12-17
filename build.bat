@echo off
cd /d "%~dp0"
"%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:winexe /optimize+ /win32icon:icona-ts.ico /out:InvioTS.exe /r:System.Windows.Forms.dll InvioTS.cs
if errorlevel 1 (echo Compilazione fallita.) else (echo Creato InvioTS.exe)
