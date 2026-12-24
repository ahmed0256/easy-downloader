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

:: Best quality, MP4 output WITHOUT re-encoding (old --recode-video was very slow)
:: Prefers H.264/AAC streams when available at the same resolution, then remuxes to MP4
yt-dlp -4 --downloader aria2c ^
  --downloader-args "aria2c:-x 16 -s 16 -k 1M --console-log-level=warn --summary-interval=0 --file-allocation=none" ^
  -f "bv*+ba/b" -S "res,fps,vcodec:h264,acodec:aac" ^
  --merge-output-format mp4 --remux-video mp4 ^
  --download-archive "archive-video-mp4.txt" ^
  --retries 10 --fragment-retries 10 ^
  -o "%%(playlist_title|.)s/%%(title)s.%%(ext)s" "%url%"

goto loop

:end
echo Download finished.
pause
exit
