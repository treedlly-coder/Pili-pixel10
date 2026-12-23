@echo off
setlocal EnableExtensions DisableDelayedExpansion
cd /d "%~dp0" || exit /b 1
set "JAVA_TOOL_OPTIONS="
set "_JAVA_OPTIONS="
set "JDK_JAVA_OPTIONS="
set "KEYDIR=%~dp0private"
if not exist "%KEYDIR%\PiliPixel-signing.p12" goto missing
if not exist "%KEYDIR%\PiliPixel-keystore-password.txt" goto missing
if not exist "%KEYDIR%\PiliPixel-0.13.0-1201-arm64-v8a.apk" goto missing
powershell.exe -NoProfile -NonInteractive -Command "$ErrorActionPreference='Stop'; foreach($line in Get-Content -LiteralPath 'checksums.txt'){ $hash,$file=$line -split '  ',2; if ((Get-FileHash -LiteralPath $file).Hash -ne $hash){throw ('Check failed: '+$file)} }"
if errorlevel 1 goto fail
for %%F in (PiliPixel-*.unsigned) do (
  "runtime\bin\java.exe" -cp ".;apksig.jar" PiliPixelSigner "%%F" "%KEYDIR%" "%KEYDIR%\PiliPixel-0.13.0-1201-arm64-v8a.apk"
  if errorlevel 1 goto fail
  if not exist "%%~nF.apk" goto fail
  echo Verified. Copy only %%~nF.apk to your phone.
)
if not "%~1"=="--test" pause
exit /b 0
:missing
echo Place the two original signing files and the previous 0.13 APK in private.
:fail
echo Signing stopped. Keep the installed app and check the files.
if not "%~1"=="--test" pause
exit /b 1
