@echo off
setlocal EnableExtensions DisableDelayedExpansion
cd /d "%~dp0" || exit /b 1
set "JAVA_TOOL_OPTIONS="
set "_JAVA_OPTIONS="
set "JDK_JAVA_OPTIONS="
set "KEYDIR=%~dp0private"
if not exist "%KEYDIR%\PiliPixel-signing.p12" goto missing
if not exist "%KEYDIR%\PiliPixel-keystore-password.txt" goto missing
if not exist "%KEYDIR%\PiliPixel-0.16.0-1901-arm64-v8a.apk" goto missing
powershell.exe -NoProfile -NonInteractive -Command "$ErrorActionPreference='Stop'; [Environment]::CurrentDirectory=$PWD.Path; $sha=[Security.Cryptography.SHA256]::Create(); foreach($line in [IO.File]::ReadAllLines('checksums.txt')){ $hash,$file=$line -split '  ',2; $stream=[IO.File]::OpenRead($file); try { $actual=[BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','') } finally { $stream.Dispose() }; if ($actual -ne $hash){throw ('Check failed: '+$file)} }"
if errorlevel 1 goto fail
for %%F in (PiliPixel-*.unsigned) do (
  "runtime\bin\java.exe" -cp ".;apksig.jar" PiliPixelSigner "%%F" "%KEYDIR%" "%KEYDIR%\PiliPixel-0.16.0-1901-arm64-v8a.apk"
  if errorlevel 1 goto fail
  if not exist "%%~nF.apk" goto fail
  echo Verified. Copy only %%~nF.apk to your phone.
)
if not "%~1"=="--test" pause
exit /b 0
:missing
echo Place the two original signing files and the previous 0.16 APK in private.
:fail
echo Signing stopped. Keep the installed app and check the files.
if not "%~1"=="--test" pause
exit /b 1
