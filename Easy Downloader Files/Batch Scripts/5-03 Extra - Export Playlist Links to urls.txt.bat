@echo off
:: Use the program's own tools; when opened directly, save downloads in the main folder
set "PATH=%~dp0;%~dp0..;%PATH%"
if /i "%CD%\"=="%~dp0" cd /d "%~dp0..\.."
chcp 65001 >nul
setlocal

:: Saves every video link of a playlist/channel into urls.txt (for the 3-xx Bulk scripts)
:: and a readable list of titles into "playlist titles.txt". Nothing is downloaded.

set "url="
set /p "url=Enter playlist or channel URL: "
if not defined url exit

if exist "urls.txt" (
    choice /c YN /m "urls.txt already exists. Replace it"
    if errorlevel 2 exit
)
if exist "urls.txt" del "urls.txt"
if exist "playlist titles.txt" del "playlist titles.txt"

yt-dlp -4 --flat-playlist --skip-download ^
  --print-to-file "%%(url)s" "urls.txt" ^
  --print-to-file "%%(playlist_index)03d - %%(title)s" "playlist titles.txt" ^
  "%url%"

echo.
echo Done: urls.txt and "playlist titles.txt" are ready.
echo You can delete lines you don't want from urls.txt, then run a 3-xx Bulk script.
pause
exit
