@echo off
:: Use the program's own tools; when opened directly, save downloads in the main folder
set "PATH=%~dp0;%~dp0..;%PATH%"
if /i "%CD%\"=="%~dp0" cd /d "%~dp0..\.."
chcp 65001 >nul
setlocal

:loop
set "url="
set /p "url=Enter video URL (or press Enter to exit): "
if not defined url goto end

set "filename="
set /p "filename=Enter desired filename (without extension, Enter = video title): "
if not defined filename set "filename=%%(title)s"

:: Smallest audio stream is enough, it gets converted to 33kbps anyway (faster download)
yt-dlp --no-playlist -4 --downloader aria2c ^
  --downloader-args "aria2c:-x 16 -s 16 -k 1M --console-log-level=warn --summary-interval=0 --file-allocation=none" ^
  -f "wa[protocol^=https]/wa/ba/b" -x --audio-format mp3 --audio-quality 33 ^
  --retries 10 --fragment-retries 10 ^
  -o "%filename%.%%(ext)s" "%url%"

echo Download finished.
goto loop

:end
exit
