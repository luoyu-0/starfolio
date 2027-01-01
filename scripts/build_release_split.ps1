<#
.SYNOPSIS
    星匣相册（Starfolio）分 ABI Release APK 瘦身构建脚本。

.DESCRIPTION
    封装 `flutter build apk --release --split-per-abi --no-pub`，在不修改默认
    `android/app/build.gradle.kts` 配置的前提下按 CPU 架构拆分安装包体积。
    支持通过 `-ProxyUrl` 或当前会话 `HTTPS_PROXY`/`HTTP_PROXY` 自动注入 Gradle 代理参数，
    并在构建完成后汇总各 ABI 包体大小与安装建议。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\scripts\build_release_split.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\scripts\build_release_split.ps1 -ProxyUrl http://127.0.0.1:7897
#>
[CmdletBinding()]
param(
    [string]$ProxyUrl = '',
    [switch]$RunPubGet
)

$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$effectiveProxy = $ProxyUrl.Trim()
if ([string]::IsNullOrWhiteSpace($effectiveProxy)) {
    if (-not [string]::IsNullOrWhiteSpace($env:HTTPS_PROXY)) {
        $effectiveProxy = $env:HTTPS_PROXY.Trim()
    } elseif (-not [string]::IsNullOrWhiteSpace($env:HTTP_PROXY)) {
        $effectiveProxy = $env:HTTP_PROXY.Trim()
    }
}

$prevHttpProxy = $env:HTTP_PROXY
$prevHttpsProxy = $env:HTTPS_PROXY
$prevGradleOpts = $env:GRADLE_OPTS
$prevJavaToolOpts = $env:JAVA_TOOL_OPTIONS

Push-Location $repoRoot
try {
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host ' 星匣相册 (Starfolio) 分 ABI Release 瘦身构建' -ForegroundColor Cyan
    Write-Host " 工程目录: $repoRoot"
    Write-Host '============================================================' -ForegroundColor Cyan

    if (-not [string]::IsNullOrWhiteSpace($effectiveProxy)) {
        try {
            $uri = [System.Uri]$effectiveProxy
            $proxyHost = $uri.Host
            $proxyPort = $uri.Port
            if (-not [string]::IsNullOrWhiteSpace($proxyHost) -and $proxyPort -gt 0) {
                $env:HTTP_PROXY = $effectiveProxy
                $env:HTTPS_PROXY = $effectiveProxy
                $gradleProxyArgs = "-Dhttp.proxyHost=$proxyHost -Dhttp.proxyPort=$proxyPort -Dhttps.proxyHost=$proxyHost -Dhttps.proxyPort=$proxyPort"
                $env:GRADLE_OPTS = $gradleProxyArgs
                $env:JAVA_TOOL_OPTIONS = $gradleProxyArgs
                Write-Host "[代理] 已自动配置本地代理与 Gradle JVM 参数: $proxyHost`:$proxyPort" -ForegroundColor Yellow
            }
        } catch {
            Write-Warning "无法解析代理地址 '$effectiveProxy'，将直接尝试直连构建。"
        }
    } else {
        Write-Host '[代理] 未检测到环境变量代理，使用直连构建（如需代理可传 -ProxyUrl http://127.0.0.1:7897）' -ForegroundColor DarkGray
    }

    if ($RunPubGet) {
        Write-Host "`n[1/2] 正在执行 flutter pub get ..." -ForegroundColor Green
        & flutter pub get
        if ($LASTEXITCODE -ne 0) {
            throw "flutter pub get 执行失败（退出码 $LASTEXITCODE）。"
        }
    }

    Write-Host "`n[构建] 正在执行 flutter build apk --release --split-per-abi --no-pub ..." -ForegroundColor Green
    & flutter build apk --release --split-per-abi --no-pub
    if ($LASTEXITCODE -ne 0) {
        throw "分 ABI Release 构建失败（退出码 $LASTEXITCODE）。"
    }

    $apkDir = Join-Path $repoRoot 'build\app\outputs\flutter-apk'
    if (-not (Test-Path $apkDir)) {
        throw "未找到输出目录：$apkDir"
    }

    $apks = Get-ChildItem -Path $apkDir -Filter 'app-*-release.apk' -File | Sort-Object Name
    if ($apks.Count -eq 0) {
        Write-Warning "未在 $apkDir 中找到 app-*-release.apk 文件。"
        exit 0
    }

    Write-Host "`n============================================================" -ForegroundColor Cyan
    Write-Host ' 分 ABI 构建产物与体积汇总' -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor Cyan

    $arm64Apk = $null
    foreach ($apk in $apks) {
        $sizeMb = [Math]::Round($apk.Length / 1MB, 2)
        $note = ''
        if ($apk.Name -like '*arm64-v8a*') {
            $note = '  <-- 推荐：主流 64 位 Android 真机优先安装'
            $arm64Apk = $apk
        } elseif ($apk.Name -like '*armeabi-v7a*') {
            $note = '  (老旧 32 位 ARM 设备)'
        } elseif ($apk.Name -like '*x86_64*') {
            $note = '  (x86_64 模拟器 / 平板)'
        }
        Write-Host ("  {0,-32} {1,7:N2} MB{2}" -f $apk.Name, $sizeMb, $note)
    }

    Write-Host "`n[安装提示]" -ForegroundColor Green
    Write-Host '  • 绝大多数现代 Android 手机/平板请安装 app-arm64-v8a-release.apk（体积显著瘦身且原生 64 位性能最佳）。'
    if ($null -ne $arm64Apk) {
        Write-Host "  • 真机快速覆盖安装命令: adb install -r `"$($arm64Apk.FullName)`""
    }
} finally {
    $env:HTTP_PROXY = $prevHttpProxy
    $env:HTTPS_PROXY = $prevHttpsProxy
    $env:GRADLE_OPTS = $prevGradleOpts
    $env:JAVA_TOOL_OPTIONS = $prevJavaToolOpts
    Pop-Location
}
