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

set "from="
set "to="
set /p "from=Start time (e.g. 1:30 or 1:02:30): "
set /p "to=End time   (e.g. 2:45 or 1:05:00): "
if not defined from goto loop
if not defined to goto loop

:: Downloads only the part you need (max 1080p), not the whole video
yt-dlp -4 --no-playlist ^
  -f "bv*[height<=1080]+ba/b[height<=1080]" -S "res,vcodec:h264,acodec:aac" ^
  --merge-output-format mp4 ^
  --download-sections "*%from%-%to%" ^
  --retries 10 --fragment-retries 10 ^
  -o "%%(title)s - clip %%(section_start)d-%%(section_end)d sec.%%(ext)s" "%url%"

goto loop

:end
echo Download finished.
pause
exit
