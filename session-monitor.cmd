@echo off
rem Claude Code multi-session monitor launcher (double-click to open in its own window)
chcp 65001 >nul
start "Claude Session Monitor" powershell -NoProfile -ExecutionPolicy Bypass -File "%USERPROFILE%\.claude\tools\session-monitor.ps1" %*
