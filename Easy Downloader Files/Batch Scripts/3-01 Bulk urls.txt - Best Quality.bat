@echo off
:: Use the program's own tools; when opened directly, save downloads in the main folder
set "PATH=%~dp0;%~dp0..;%PATH%"
if /i "%CD%\"=="%~dp0" cd /d "%~dp0..\.."
chcp 65001 >nul
setlocal

set "input_file=urls.txt"
set "output_folder=Bulk Downloads"

if not exist "%input_file%" (
    echo File not found: %input_file%
    pause
    exit /b
)

:: One yt-dlp run for the whole list (faster than one run per link)
:: bv*+ba = real best quality (old "-f best" was limited to 360p on YouTube)
yt-dlp -4 --downloader aria2c ^
  --downloader-args "aria2c:-x 16 -s 16 -k 1M --console-log-level=warn --summary-interval=0 --file-allocation=none" ^
  -f "bv*+ba/b" ^
  --download-archive "archive-bulk-best.txt" ^
  --retries 10 --fragment-retries 10 ^
  -a "%input_file%" ^
  -o "%output_folder%/%%(title)s.%%(ext)s"

echo Download finished.
pause
exit
