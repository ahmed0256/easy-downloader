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

:: Normal listening quality (128kbps) with title and cover image inside the MP3
yt-dlp -4 --downloader aria2c ^
  --downloader-args "aria2c:-x 16 -s 16 -k 1M --console-log-level=warn --summary-interval=0 --file-allocation=none" ^
  -f "ba/b" -x --audio-format mp3 --audio-quality 128K ^
  --embed-metadata --embed-thumbnail ^
  --download-archive "archive-mp3-128.txt" ^
  --retries 10 --fragment-retries 10 ^
  -o "%%(playlist_title|.)s/%%(playlist_index&{:03d} - |)s%%(title)s.%%(ext)s" "%url%"

goto loop

:end
echo Download finished.
pause
exit
