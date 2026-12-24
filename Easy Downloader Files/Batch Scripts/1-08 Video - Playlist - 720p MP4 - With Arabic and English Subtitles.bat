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

:: Max 720p MP4 + Arabic/English subtitles (real or auto-generated) embedded inside the video
yt-dlp -4 --downloader aria2c ^
  --downloader-args "aria2c:-x 16 -s 16 -k 1M --console-log-level=warn --summary-interval=0 --file-allocation=none" ^
  -f "bv*[height<=720]+ba/b[height<=720]" -S "res,vcodec:h264,acodec:aac" ^
  --merge-output-format mp4 ^
  --write-subs --write-auto-subs --ignore-errors --sub-langs "ar,ar-(SA|EG),en,en-(US|GB|orig)" --embed-subs --compat-options no-keep-subs --sleep-subtitles 1 ^
  --download-archive "archive-video-720-subs.txt" ^
  --retries 10 --fragment-retries 10 ^
  -o "%%(playlist_title|.)s/%%(playlist_index&{:03d} - |)s%%(title)s.%%(ext)s" "%url%"

goto loop

:end
echo Download finished.
pause
exit
