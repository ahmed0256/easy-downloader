@echo off
:: Use the program's own tools; when opened directly, save downloads in the main folder
set "PATH=%~dp0;%~dp0..;%PATH%"
if /i "%CD%\"=="%~dp0" cd /d "%~dp0..\.."
chcp 65001 >nul
setlocal

:main
set "mode="
echo Choose download type:
echo 1 - Audio (MP3)
echo 2 - Video (original format)
set /p "mode=Enter your choice (1 or 2): "

if "%mode%"=="1" goto audio
if "%mode%"=="2" goto video
echo Invalid choice.
goto main

:audio
set "quality=33"
set /p "quality=Enter audio quality (e.g. 33, 128, 192) [Enter = 33]: "
set "url="
set /p "url=Enter playlist URL: "
if not defined url goto end

yt-dlp -4 --downloader aria2c ^
  --downloader-args "aria2c:-x 16 -s 16 -k 1M --console-log-level=warn --summary-interval=0 --file-allocation=none" ^
  -f "ba/b" -x --audio-format mp3 --audio-quality %quality% ^
  --retries 10 --fragment-retries 10 ^
  -o "%%(playlist_title|.)s/%%(playlist_index&{:03d} - |)s%%(title)s.%%(ext)s" "%url%"
goto end

:video
set "resolution=720"
set /p "resolution=Enter max video resolution (e.g. 144, 360, 720, 1080) [Enter = 720]: "
set "url="
set /p "url=Enter playlist URL: "
if not defined url goto end

yt-dlp -4 --downloader aria2c ^
  --downloader-args "aria2c:-x 16 -s 16 -k 1M --console-log-level=warn --summary-interval=0 --file-allocation=none" ^
  -f "bv*[height<=%resolution%]+ba/b[height<=%resolution%]" ^
  --retries 10 --fragment-retries 10 ^
  -o "%%(playlist_title|.)s/%%(playlist_index&{:03d} - |)s%%(title)s.%%(ext)s" "%url%"
goto end

:end
echo Download finished.
pause
exit
