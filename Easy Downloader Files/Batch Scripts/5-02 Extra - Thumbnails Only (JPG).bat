@echo off
:: Use the program's own tools; when opened directly, save downloads in the main folder
set "PATH=%~dp0;%~dp0..;%PATH%"
if /i "%CD%\"=="%~dp0" cd /d "%~dp0..\.."
chcp 65001 >nul
setlocal

:loop
set "url="
set /p "url=Enter playlist or video URL (or press Enter to exit): "
if not defined url goto end

:: Video cover images only (no video), saved as JPG
yt-dlp -4 --skip-download --write-thumbnail --convert-thumbnails jpg ^
  --retries 10 ^
  -o "%%(playlist_title|.)s/%%(playlist_index&{:03d} - |)s%%(title)s.%%(ext)s" "%url%"

goto loop

:end
echo Download finished.
pause
exit
