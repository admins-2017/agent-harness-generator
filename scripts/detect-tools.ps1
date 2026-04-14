# =============================================================================
# detect-tools.ps1 — Phase 0a: 本机工具探测
# 输出: tools.json (BOM-free UTF-8)
# 执行: powershell -ExecutionPolicy Bypass -File detect-tools.ps1 [-OutputFile tools.json]
# =============================================================================

param([string]$OutputFile = "tools.json")

[Console]::InputEncoding  = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = "Stop"

function Write-OK   { param($msg) Write-Host "  [OK] $msg" -ForegroundColor Green }
function Write-WARN { param($msg) Write-Host "  [WARN] $msg" -ForegroundColor Yellow }
function Write-INFO { param($msg) Write-Host "  [INFO] $msg" -ForegroundColor Cyan }

# ===== OS =====
Write-INFO "探测操作系统..."
$archVal = "x86"
if ([System.Environment]::Is64BitOperatingSystem) { $archVal = "x64" }

$osInfo = @{}
$osInfo.type      = "windows"
$osInfo.version   = [System.Environment]::OSVersion.VersionString
$osInfo.arch      = $archVal
$osInfo.psVersion = $PSVersionTable.PSVersion.ToString()
Write-OK "OS: $($osInfo.type) $($osInfo.version) ($($osInfo.arch)), PS $($osInfo.psVersion)"

# ===== Tools =====
Write-INFO "探测开发工具..."
$savedEAP = $ErrorActionPreference
$ErrorActionPreference = "Continue"

$tools = @{}

# java
$r = @{}; $r.name = "java"; $r.detected = $false; $r.path = $null; $r.version = $null
$cmd = Get-Command "java" -ErrorAction SilentlyContinue
if ($cmd) {
    $r.detected = $true; $r.path = $cmd.Source
    $out = java -version 2>&1 | Out-String
    if ($out -match '(\d+\.\d+[\.\d]*)') { $r.version = $Matches[1] }
}
$tools.java = $r

# javac
$r = @{}; $r.name = "javac"; $r.detected = $false; $r.path = $null; $r.version = $null
$cmd = Get-Command "javac" -ErrorAction SilentlyContinue
if ($cmd) {
    $r.detected = $true; $r.path = $cmd.Source
    $out = javac -version 2>&1 | Out-String
    if ($out -match '(\d+\.\d+[\.\d]*)') { $r.version = $Matches[1] }
}
$tools.javac = $r

# maven
$r = @{}; $r.name = "maven"; $r.detected = $false; $r.path = $null; $r.version = $null
$cmd = Get-Command "mvn" -ErrorAction SilentlyContinue
if ($cmd) {
    $r.detected = $true; $r.path = $cmd.Source
    $out = mvn --version 2>&1 | Out-String
    if ($out -match 'Apache Maven (\d+\.\d+[\.\d]*)') { $r.version = $Matches[1] }
}
$tools.maven = $r

# python
$r = @{}; $r.name = "python"; $r.detected = $false; $r.path = $null; $r.version = $null
$cmd = Get-Command "python" -ErrorAction SilentlyContinue
if ($cmd) {
    $r.detected = $true; $r.path = $cmd.Source
    $out = python --version 2>&1 | Out-String
    if ($out -match 'Python (\d+\.\d+[\.\d]*)') { $r.version = $Matches[1] }
}
$tools.python = $r

# node
$r = @{}; $r.name = "node"; $r.detected = $false; $r.path = $null; $r.version = $null
$cmd = Get-Command "node" -ErrorAction SilentlyContinue
if ($cmd) {
    $r.detected = $true; $r.path = $cmd.Source
    $out = node --version 2>&1 | Out-String
    if ($out -match 'v?(\d+\.\d+[\.\d]*)') { $r.version = $Matches[1] }
}
$tools.node = $r

# npm
$r = @{}; $r.name = "npm"; $r.detected = $false; $r.path = $null; $r.version = $null
$cmd = Get-Command "npm" -ErrorAction SilentlyContinue
if ($cmd) {
    $r.detected = $true; $r.path = $cmd.Source
    $out = npm --version 2>&1 | Out-String
    if ($out -match '(\d+\.\d+[\.\d]*)') { $r.version = $Matches[1] }
}
$tools.npm = $r

# git
$r = @{}; $r.name = "git"; $r.detected = $false; $r.path = $null; $r.version = $null
$cmd = Get-Command "git" -ErrorAction SilentlyContinue
if ($cmd) {
    $r.detected = $true; $r.path = $cmd.Source
    $out = git --version 2>&1 | Out-String
    if ($out -match 'git version (\d+\.\d+[\.\d]*)') { $r.version = $Matches[1] }
}
$tools.git = $r

# cuda (optional)
$r = @{}; $r.name = "cuda"; $r.detected = $false; $r.path = $null; $r.version = $null
$cmd = Get-Command "nvcc" -ErrorAction SilentlyContinue
if ($cmd) {
    $r.detected = $true; $r.path = $cmd.Source
    $out = nvcc --version 2>&1 | Out-String
    if ($out -match 'release (\d+\.\d+)') { $r.version = $Matches[1] }
}
$tools.cuda = $r

# ffmpeg (optional)
$r = @{}; $r.name = "ffmpeg"; $r.detected = $false; $r.path = $null; $r.version = $null
$cmd = Get-Command "ffmpeg" -ErrorAction SilentlyContinue
if ($cmd) {
    $r.detected = $true; $r.path = $cmd.Source
    $out = ffmpeg -version 2>&1 | Out-String
    if ($out -match 'ffmpeg version (\d+\.\d+[\.\d]*)') { $r.version = $Matches[1] }
}
$tools.ffmpeg = $r

$ErrorActionPreference = $savedEAP

foreach ($key in $tools.Keys) {
    $t = $tools[$key]
    if ($t.detected) {
        Write-OK "$($t.name): $($t.version) -> $($t.path)"
    } else {
        Write-WARN "$($t.name): 未检测到"
    }
}

# ===== Encoding =====
Write-INFO "探测编码环境..."
$cp = [Console]::OutputEncoding.CodePage

$chcpVal = $null
$savedEAP = $ErrorActionPreference
$ErrorActionPreference = "Continue"
$chcpRaw = chcp 2>&1 | Out-String
$ErrorActionPreference = $savedEAP
$chcpDig = $chcpRaw -replace '\D', ''
if ($chcpDig) { $chcpVal = [int]$chcpDig }

$mvnOpts = $env:MAVEN_OPTS
$mvnVal = $null; if ($mvnOpts) { $mvnVal = $mvnOpts }
$mvnU8 = $false; if ($mvnOpts) { if ($mvnOpts -match 'file\.encoding') { $mvnU8 = $true } }
$pyIo = $env:PYTHONIOENCODING
$pyVal = $null; if ($pyIo) { $pyVal = $pyIo }

$encoding = @{}
$encoding._source          = "auto"
$encoding.consoleCodePage  = [int]$cp
$encoding.chcpCodePage     = $chcpVal
$encoding.mavenOpts        = $mvnVal
$encoding.mavenHasUtf8     = $mvnU8
$encoding.pythonIoEncoding = $pyVal
$encoding.needsUtf8Fix     = ($cp -ne 65001)

if ($encoding.needsUtf8Fix) {
    Write-WARN "控制台编码非 UTF-8 (当前: $cp)"
} else {
    Write-OK "控制台编码: UTF-8 ($cp)"
}

# ===== Mirrors =====
Write-INFO "探测镜像源..."

# pip
$pipMirror = @{}
$pipMirror._source      = "auto"
$pipMirror.needsMirror  = $false
$pipMirror.suggested    = $null
$pipMirror.currentIndex = $null

if ($tools.python.detected) {
    $pyPath = $tools.python.path
    $savedEAP = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $pipCfg = & $pyPath -m pip config get global.index-url 2>&1 | Out-String
    $ErrorActionPreference = $savedEAP
    if ($pipCfg -match 'http') { $pipMirror.currentIndex = $pipCfg.Trim() }
}

$pypiReachable = $false
try {
    $null = Invoke-WebRequest "https://pypi.org/simple/" -TimeoutSec 5 -UseBasicParsing
    $pypiReachable = $true
} catch { $pypiReachable = $false }

if ($pypiReachable) {
    Write-OK "PyPI 连通性: OK"
} else {
    $pipMirror.needsMirror = $true
    $pipMirror.suggested   = "https://mirrors.aliyun.com/pypi/simple/"
    Write-WARN "PyPI 不可达，建议阿里云镜像"
}

# npm
$npmMirror = @{}
$npmMirror._source         = "auto"
$npmMirror.currentRegistry = $null
$npmMirror.needsMirror     = $false
$npmMirror.suggested       = $null

if ($tools.npm.detected) {
    $savedEAP = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $npmReg = npm config get registry 2>&1 | Out-String
    $ErrorActionPreference = $savedEAP
    $npmMirror.currentRegistry = $npmReg.Trim()
}

$npmChecked = $false
if ($npmMirror.currentRegistry) {
    if ($npmMirror.currentRegistry -match 'npmmirror|taobao|cnpm') {
        Write-OK "npm registry: 国内镜像"
        $npmChecked = $true
    }
}

if ((-not $npmChecked) -and $tools.npm.detected) {
    $npmReachable = $false
    try {
        $null = Invoke-WebRequest "https://registry.npmjs.org/" -TimeoutSec 5 -UseBasicParsing
        $npmReachable = $true
    } catch { $npmReachable = $false }

    if ($npmReachable) {
        Write-OK "npm registry: 官方源可达"
    } else {
        $npmMirror.needsMirror = $true
        $npmMirror.suggested   = "https://registry.npmmirror.com"
        Write-WARN "npm 官方源不可达"
    }
}

# maven
$mavenMirror = @{}
$mavenMirror._source         = "auto"
$mavenMirror.settingsXml     = $null
$mavenMirror.hasAliyunMirror = $false

$m2Path = Join-Path $env:USERPROFILE ".m2\settings.xml"
if (Test-Path $m2Path) {
    $mavenMirror.settingsXml = $m2Path
    $m2Content = Get-Content $m2Path -Raw -ErrorAction SilentlyContinue
    if ($m2Content -match 'aliyun') {
        $mavenMirror.hasAliyunMirror = $true
        Write-OK "Maven: 已配置阿里云镜像"
    } else {
        Write-WARN "Maven settings.xml 未检测到阿里云镜像"
    }
} else {
    Write-WARN "Maven settings.xml 不存在"
}

$mirrors = @{}
$mirrors.pip   = $pipMirror
$mirrors.npm   = $npmMirror
$mirrors.maven = $mavenMirror

# ===== Output =====
$meta = @{}
$meta.generatedAt = (Get-Date -Format "yyyy-MM-ddTHH:mm:ssZ")
$meta.generatedBy = "detect-tools.ps1"
$meta.version     = "4.0"

$output = @{}
$output._meta    = $meta
$output.os       = $osInfo
$output.tools    = $tools
$output.encoding = $encoding
$output.mirrors  = $mirrors

$json = $output | ConvertTo-Json -Depth 10
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$outPath = Join-Path (Get-Location) $OutputFile
[System.IO.File]::WriteAllText($outPath, $json, $utf8NoBom)

Write-OK "工具探测完成，输出: $OutputFile"
