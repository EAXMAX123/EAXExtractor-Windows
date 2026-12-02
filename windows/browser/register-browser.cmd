@echo off
setlocal
if not exist "%~dp0eax-browser-host.exe" exit /b 1
if not exist "%~dp0com.eaxmax.extractor.json" exit /b 1
for %%K in ("Google\Chrome" "Microsoft\Edge") do (
  reg add "HKCU\Software\%%~K\NativeMessagingHosts\com.eaxmax.extractor" /ve /t REG_SZ /d "%~dp0com.eaxmax.extractor.json" /f
  if errorlevel 1 exit /b 1
)
echo EAX browser host registered for this user.
