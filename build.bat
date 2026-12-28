@echo off
rem Starts build.py. Gets Python first if this computer has none. You can also drop snaptic.exe on this file.
setlocal
set "PYTHON=%~dp0deps\python\python.exe"
if exist "%PYTHON%" goto run
py -3 -c "import sys; sys.exit(sys.version_info < (3, 8))" >nul 2>nul
if not errorlevel 1 (
	py -3 "%~dp0build.py" %*
	goto end
)
echo Getting Python
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol='Tls12'; $d=Join-Path '%~dp0.' 'deps'; New-Item -ItemType Directory -Force $d | Out-Null; $z=Join-Path $d 'python.zip'; Invoke-WebRequest -UseBasicParsing 'https://www.python.org/ftp/python/3.13.11/python-3.13.11-embed-amd64.zip' -OutFile $z; if ((Get-FileHash $z -Algorithm SHA256).Hash -ne '1EC066FB61BA5E8C73E29E048CD07C26850F74585E3A116005135B31B8004890') { throw 'Python is damaged, try again' }; Expand-Archive -Force $z (Join-Path $d 'python'); Remove-Item $z"
if errorlevel 1 goto end
:run
"%PYTHON%" "%~dp0build.py" %*
:end
set "CODE=%ERRORLEVEL%"
if not defined CI pause
exit /b %CODE%
