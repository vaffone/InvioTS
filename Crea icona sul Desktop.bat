@echo off
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$d=[Environment]::GetFolderPath('Desktop'); $s=(New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $d 'InvioTS.lnk')); $s.TargetPath=(Join-Path '%~dp0' 'InvioTS.exe'); $s.WorkingDirectory='%~dp0'; $s.IconLocation=(Join-Path '%~dp0' 'InvioTS.exe')+',0'; $s.Description='Invio delle spese sanitarie al Sistema TS'; $s.Save(); Write-Host ('Icona InvioTS creata sul Desktop.')"
echo.
pause
