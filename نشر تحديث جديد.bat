@echo off
chcp 65001 >nul
title Easy Downloader - Publish
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Easy Downloader Files\Build Tools\Publish Update.ps1"
pause
