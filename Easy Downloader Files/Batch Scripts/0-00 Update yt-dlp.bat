@echo off
:: Use the program's own tools; when opened directly, save downloads in the main folder
set "PATH=%~dp0;%~dp0..;%PATH%"
if /i "%CD%\"=="%~dp0" cd /d "%~dp0..\.."
echo Updating yt-dlp to the latest version...
yt-dlp --update-to nightly
echo Update complete.
pause
