@echo off
:: Use the program's own tools; when opened directly, save downloads in the main folder
set "PATH=%~dp0;%~dp0..;%PATH%"
if /i "%CD%\"=="%~dp0" cd /d "%~dp0..\.."
chcp 65001 >nul
setlocal

:loop
set "url="
set /p "url=Enter playlist URL (or press Enter to exit): "
if not defined url goto end

:: Smallest audio stream is enough, it gets converted to 33kbps anyway (faster download)
yt-dlp -4 --downloader aria2c ^
  --downloader-args "aria2c:-x 16 -s 16 -k 1M --console-log-level=warn --summary-interval=0 --file-allocation=none" ^
  -f "wa[protocol^=https]/wa/ba/b" -x --audio-format mp3 --audio-quality 33 ^
  --download-archive "archive-mp3-playlist.txt" ^
  --retries 10 --fragment-retries 10 ^
  -o "%%(playlist_title|.)s/%%(playlist_index&{:03d} - |)s%%(title)s.%%(ext)s" "%url%"

goto loop

:end
echo Download finished.
pause
exit
