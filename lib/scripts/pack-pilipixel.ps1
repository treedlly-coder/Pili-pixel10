$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$kit = New-Item -ItemType Directory -Path 'build/kit' -Force
New-Item -ItemType Directory -Path "$kit/lib/scripts","$kit/private" -Force | Out-Null
Copy-Item lib/scripts/pilipixel-cert.sha256 "$kit/lib/scripts/"
Copy-Item lib/scripts/Sign-PiliPixel.cmd "$kit/"
Copy-Item build/tools/apksig.jar,build/tools/LICENSE,build/tools/NOTICE "$kit/"
$apk = @(Get-ChildItem -Path 'build/input/*.unsigned' | Sort-Object { [int]($_.Name.Split('-')[2]) } -Descending)[0]
if (!$apk -or (Get-FileHash $apk.FullName).Hash -ne ((Get-Content ($apk.FullName+'.sha256')) -split '\s+')[0]) { throw 'Bad APK input' }
Copy-Item $apk.FullName "$kit/"
Set-Content -Encoding utf8 "$kit/private/说明.txt" @'
请在 Windows 11 x64 上解压整个压缩包，把以下三个文件放在本文件夹中，保持文件名不变。
PiliPixel-signing.p12
PiliPixel-keystore-password.txt
上次安装的原签名 PiliPixel-版本号-构建号-arm64-v8a.apk（只能放一个，不要改名）
返回上一级双击 Sign-PiliPixel.cmd。签名和验证均在本机完成，无需安装 Java。
看到 Verified 后只把生成的 .apk 复制到手机。完成后移走私密文件，保留个人备份。
请勿上传本目录、私钥或密码。不要使用其他签名，也不需要卸载原版。
'@
javac -encoding UTF-8 --release 17 -cp "$kit/apksig.jar" -d "$kit" lib/scripts/PiliPixelSigner.java
jlink --add-modules java.base,java.logging,java.xml,java.naming,jdk.crypto.ec,jdk.zipfs,jdk.unsupported --strip-debug --no-header-files --no-man-pages --compress=2 --output "$kit/runtime"

function Write-FileList {
  Get-ChildItem -File -Recurse | Where-Object { $_.Name -ne 'checksums.txt' -and $_.FullName -notlike '*\private\*' } |
    ForEach-Object { (Get-FileHash -LiteralPath $_.FullName).Hash + '  ' + (Resolve-Path -Relative -LiteralPath $_.FullName) } |
    Set-Content -Encoding ascii checksums.txt
}
Push-Location $kit.FullName
Write-FileList
Pop-Location
# Exercise both signature verification and packaging with a disposable certificate.
# Only the original clean kit is uploaded.
$test = Join-Path $env:RUNNER_TEMP 'test-signer'
Copy-Item -Recurse -Path $kit.FullName -Destination $test
Copy-Item build/tools/PiliPixel-0.1.0-401-arm64-v8a.unsigned "$test/private/"
Copy-Item build/tools/PiliPixel-0.21.0-3201-arm64-v8a.unsigned "$test/private/"
Push-Location $test
try {
  keytool -genkeypair -storetype PKCS12 -keystore private/PiliPixel-signing.p12 -alias pilipixel -keyalg RSA -storepass android -keypass android -validity 2 -dname 'CN=Disposable Package Test'
  keytool -exportcert -keystore private/PiliPixel-signing.p12 -alias pilipixel -storepass android -file private/test.der
  (Get-FileHash private/test.der).Hash.ToLowerInvariant() | Set-Content -Encoding ascii lib/scripts/pilipixel-cert.sha256
  'android' | Set-Content -Encoding ascii private/PiliPixel-keystore-password.txt
  .\runtime\bin\java.exe -cp '.;apksig.jar' PiliPixelSigner private/PiliPixel-0.1.0-401-arm64-v8a.unsigned private
  .\runtime\bin\java.exe -cp '.;apksig.jar' PiliPixelSigner private/PiliPixel-0.21.0-3201-arm64-v8a.unsigned private private/PiliPixel-0.1.0-401-arm64-v8a.apk
  Remove-Item private/PiliPixel-0.1.0-401-arm64-v8a.apk
  Write-FileList
  function Assert-SigningRejected([string]$reason) {
    $PSNativeCommandUseErrorActionPreference = $false
    .\Sign-PiliPixel.cmd --test
    if ($LASTEXITCODE -eq 0 -or (Test-Path ($apk.BaseName+'.apk'))) { throw "Unexpected success for $reason" }
    Write-Host "Rejected as expected: $reason"
  }
  $previous = 'private/PiliPixel-0.21.0-3201-arm64-v8a.apk'
  $other = 'private/PiliPixel-0.21.0-3202-arm64-v8a.apk'
  Copy-Item $previous $other
  Assert-SigningRejected 'multiple previous files'
  Remove-Item $previous
  Assert-SigningRejected 'incorrect manifest code in filename'
  Move-Item $other 'private/hold.tmp'
  Assert-SigningRejected 'no previous file'
  Move-Item 'private/hold.tmp' $previous
  .\Sign-PiliPixel.cmd --test
  if (!(Test-Path ($apk.BaseName+'.apk'))) { throw 'Missing signed test APK' }
} finally {
  Pop-Location
  Remove-Item -LiteralPath $test -Recurse -Force
}
if ((Get-ChildItem "$kit/private").Count -ne 1 -or (Get-ChildItem "$kit" -Recurse -Include *.p12,*.apk,*password*)) { throw 'Unexpected files' }
