@echo off
:: Use the program's own tools; when opened directly, save downloads in the main folder
set "PATH=%~dp0;%~dp0..;%PATH%"
if /i "%CD%\"=="%~dp0" cd /d "%~dp0..\.."
chcp 65001 >nul
setlocal

:menu
cls
echo ================================================================
echo   Cleanup tools - works on this folder and all its subfolders
echo   IMPORTANT: close any running download window first!
echo ================================================================
echo.
echo   1 - Delete broken / unfinished download leftovers
echo       (.part  .ytdl  .aria2  .part-Frag  .temp files)
echo   2 - Delete empty folders
echo   3 - Clear yt-dlp cache (helps with some YouTube errors like 403)
echo   4 - Reset "already downloaded" memory (archive-*.txt files)
echo       so the scripts can download the same videos again
echo   0 - Exit
echo.
set "c="
set /p "c=Choose: "
if "%c%"=="1" goto junk
if "%c%"=="2" goto empty
if "%c%"=="3" goto cache
if "%c%"=="4" goto archive
if "%c%"=="0" exit
goto menu

:junk
echo.
powershell -NoProfile -Command "$f = @(Get-ChildItem -Recurse -File -Force -Include *.part,*.ytdl,*.aria2,*.part-Frag*,*.temp.* -ErrorAction SilentlyContinue); $f | ForEach-Object { $_.FullName }; exit $f.Count"
set "found=%errorlevel%"
echo.
if "%found%"=="0" (
    echo Nothing to clean. All good.
    goto done
)
choice /c YN /m "Delete these %found% file(s)"
if errorlevel 2 goto menu
powershell -NoProfile -Command "Get-ChildItem -Recurse -File -Force -Include *.part,*.ytdl,*.aria2,*.part-Frag*,*.temp.* -ErrorAction SilentlyContinue | Remove-Item -Force"
echo Deleted.
goto done

:empty
echo.
powershell -NoProfile -Command "$n = 0; Get-ChildItem -Recurse -Directory -Force -ErrorAction SilentlyContinue | Sort-Object { $_.FullName.Length } -Descending | ForEach-Object { if (-not (Get-ChildItem -LiteralPath $_.FullName -Force)) { Remove-Item -LiteralPath $_.FullName; 'Removed: ' + $_.FullName; $n++ } }; 'Empty folders removed: ' + $n"
goto done

:cache
echo.
yt-dlp --rm-cache-dir
goto done

:archive
echo.
if not exist "archive-*.txt" (
    echo No archive files here.
    goto done
)
dir /b "archive-*.txt"
echo.
choice /c YN /m "Delete these archive files"
if errorlevel 2 goto menu
del /q "archive-*.txt"
echo Deleted.
goto done

:done
echo.
pause
goto menu
