# init.ps1 生成规则（init-ps1-generation-rules.md）

定义 init.ps1 的 9 个 Phase 模板，所有路径和地址从 env.json 注入。

---

## 脚本头部（强制）

```powershell
param(
    [switch]$SkipInfra = $false    # 跳过基础设施检测（离线开发用）
)

# ★ UTF-8 三行咒语
[Console]::InputEncoding  = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

$ErrorActionPreference = "Stop"
$ProjectRoot = $PSScriptRoot

# 辅助函数
function Write-Step ($msg) { Write-Host "`n=== $msg ===" -ForegroundColor Cyan }
function Write-OK   ($msg) { Write-Host "  [OK]   $msg" -ForegroundColor Green }
function Write-WARN ($msg) { Write-Host "  [WARN] $msg" -ForegroundColor Yellow }
function Write-FAIL ($msg) { Write-Host "  [FAIL] $msg" -ForegroundColor Red }
```

---

## Phase A — 工具版本验证 + 编码环境

```powershell
Write-Step "Phase A: 工具版本验证"

# 编码环境变量
if (-not $env:MAVEN_OPTS -or $env:MAVEN_OPTS -notmatch 'file\.encoding') {
    $env:MAVEN_OPTS = "$env:MAVEN_OPTS -Dfile.encoding=UTF-8"
}
$env:PYTHONIOENCODING = "utf-8"
$env:NODE_OPTIONS = "--max-old-space-size=4096"

# Java
$javaVer = & java -version 2>&1 | Out-String
if ($javaVer -match '(\d+)\.') {
    $major = [int]$Matches[1]
    if ($major -lt {{tools.java.version | major}}) {
        Write-FAIL "Java 版本过低: 需要 {{tools.java.version}}+"
        exit 1
    }
    Write-OK "Java: $major"
} else {
    Write-FAIL "Java 未安装"; exit 1
}

# Maven
$mvnVer = & mvn --version 2>&1 | Out-String
if ($mvnVer -match 'Apache Maven (\d+\.\d+)') {
    Write-OK "Maven: $($Matches[1])"
} else {
    Write-FAIL "Maven 未安装"; exit 1
}

# Python（仅有 Python 服务时检查）
{{#if pythonServices}}
$pyPath = "{{tools.python.path}}"
if (Test-Path $pyPath) {
    $pyVer = & $pyPath --version 2>&1 | Out-String
    Write-OK "Python: $($pyVer.Trim())"
} else {
    Write-FAIL "Python 不存在: $pyPath"; exit 1
}
{{/if}}

# Node（仅有前端项目时检查）
{{#if frontendProject}}
$nodeVer = & node --version 2>&1 | Out-String
Write-OK "Node: $($nodeVer.Trim())"
$npmVer = & npm --version 2>&1 | Out-String
Write-OK "npm: $($npmVer.Trim())"
{{/if}}

# Git
$gitVer = & git --version 2>&1 | Out-String
Write-OK "Git: $($gitVer.Trim())"
```

---

## Phase B — Java 模块结构验证

```powershell
Write-Step "Phase B: Java 模块结构验证"

# 验证 pom.xml 存在
if (-not (Test-Path (Join-Path $ProjectRoot "pom.xml"))) {
    Write-WARN "根 pom.xml 不存在，将在任务中创建"
}

# 验证各模块目录
$modules = @({{javaModules.modules | map("name") | join(", ")}})
foreach ($mod in $modules) {
    $modDir = Join-Path $ProjectRoot $mod
    if (Test-Path $modDir) {
        Write-OK "模块目录存在: $mod"
    } else {
        Write-WARN "模块目录不存在: $mod（将在任务中创建）"
    }
}
```

---

## Phase C — Python venv 初始化

**条件**：仅当有 Python 服务时生成。

```powershell
{{#if pythonServices}}
Write-Step "Phase C: Python 虚拟环境初始化"

$pyExe = "{{tools.python.path}}"

{{#if mirrors.pip.needsMirror}}
$pipMirror = "-i {{mirrors.pip.suggested}} --trusted-host {{mirrors.pip.suggested | host}}"
{{else}}
$pipMirror = ""
{{/if}}

{{#each pythonServices.services}}
$svcDir = Join-Path $ProjectRoot "{{this.name}}"
$venvDir = Join-Path $svcDir ".venv"

if (-not (Test-Path $venvDir)) {
    Write-OK "创建 venv: {{this.name}}"
    & $pyExe -m venv $venvDir
    $venvPip = Join-Path $venvDir "Scripts\pip.exe"

    # 安装依赖
    $deps = @({{this.deps | map(quote) | join(", ")}})
    foreach ($dep in $deps) {
        & $venvPip install $dep $pipMirror.Split(' ')
    }

    {{#if this.extraPkgs}}
    # 额外包（如 PyTorch）
    {{#each this.extraPkgs}}
    & $venvPip install {{this}} $pipMirror.Split(' ')
    {{/each}}
    {{/if}}

    # 开发工具
    $devTools = @({{pythonServices.devTools | map(quote) | join(", ")}})
    foreach ($tool in $devTools) {
        & $venvPip install $tool $pipMirror.Split(' ')
    }
} else {
    Write-OK "venv 已存在: {{this.name}}"
}
{{/each}}
{{/if}}
```

---

## Phase C2 — Playwright 安装（★ v4 新增）

**条件**：仅当有前端项目时生成。

```powershell
{{#if frontendProject}}
Write-Step "Phase C2: Playwright 安装"

$frontendDir = Join-Path $ProjectRoot "{{frontendProject.name}}"

Push-Location $frontendDir

# 检查 @playwright/test 是否已安装
$pwInstalled = $false
$pkgJsonPath = Join-Path $frontendDir "package.json"
if (Test-Path $pkgJsonPath) {
    $pkgJson = Get-Content $pkgJsonPath -Raw | ConvertFrom-Json
    if ($pkgJson.devDependencies -and $pkgJson.devDependencies.'@playwright/test') {
        $pwInstalled = $true
    }
}

if (-not $pwInstalled) {
    Write-OK "安装 @playwright/test..."
    npm install -D "@playwright/test" --silent
}

# 检查 chromium 浏览器
$pwBrowserPath = Join-Path $env:LOCALAPPDATA "ms-playwright\chromium-*"
if (-not (Test-Path $pwBrowserPath)) {
    Write-OK "安装 Playwright chromium 浏览器..."
    npx playwright install chromium --with-deps
} else {
    Write-OK "Playwright chromium 已安装"
}

Pop-Location
{{/if}}
```

---

## Phase D — 前端 npm install

**条件**：仅当有前端项目时生成。

```powershell
{{#if frontendProject}}
Write-Step "Phase D: 前端依赖安装"

$frontendDir = Join-Path $ProjectRoot "{{frontendProject.name}}"
$nodeModules = Join-Path $frontendDir "node_modules"

{{#if mirrors.npm.needsMirror}}
Write-WARN "配置 npm 镜像: {{mirrors.npm.suggested}}"
npm config set registry {{mirrors.npm.suggested}}
{{/if}}

if (-not (Test-Path $nodeModules)) {
    Push-Location $frontendDir
    Write-OK "执行 npm install..."
    npm install
    Pop-Location
} else {
    Write-OK "node_modules 已存在"
}
{{/if}}
```

---

## Phase E — 基础设施连接测试

```powershell
if (-not $SkipInfra) {
    Write-Step "Phase E: 基础设施连接测试"

    $infraOk = $true

    {{#each infrastructure}}
    {{#if (eq this.phase "mvp")}}
    # {{this.name}}
    try {
        $tcp = New-Object System.Net.Sockets.TcpClient
        $ar = $tcp.BeginConnect("{{this.host}}", {{this.port}}, $null, $null)
        $wait = $ar.AsyncWaitHandle.WaitOne(3000, $false)
        if ($wait -and $tcp.Connected) {
            Write-OK "{{this.name}}: {{this.host}}:{{this.port}} 连通"
        } else {
            Write-FAIL "{{this.name}}: {{this.host}}:{{this.port}} 不可达"
            $infraOk = $false
        }
        $tcp.Close()
    } catch {
        Write-FAIL "{{this.name}}: {{this.host}}:{{this.port}} 连接异常"
        $infraOk = $false
    }
    {{/if}}
    {{/each}}

    if (-not $infraOk) {
        Write-FAIL "基础设施连接失败，请检查网络后重试"
        exit 1
    }
} else {
    Write-WARN "跳过基础设施检测 (-SkipInfra)"
}
```

---

## Phase E2 — 端口可用性检查（★ v4 新增）

```powershell
Write-Step "Phase E2: 服务端口可用性检查"

$portsToCheck = @(
    {{#each serviceRegistry.java}}
    @{ Name = "{{this.name}}"; Port = {{this.port}} },
    {{/each}}
    {{#each serviceRegistry.python}}
    @{ Name = "{{this.name}}"; Port = {{this.port}} },
    {{/each}}
    {{#each serviceRegistry.frontend}}
    @{ Name = "{{this.name}}"; Port = {{this.port}} }
    {{/each}}
)

$portConflict = $false
foreach ($entry in $portsToCheck) {
    $inUse = Get-NetTCPConnection -LocalPort $entry.Port -State Listen -ErrorAction SilentlyContinue
    if ($inUse) {
        $pid = $inUse.OwningProcess
        $procName = (Get-Process -Id $pid -ErrorAction SilentlyContinue).ProcessName
        Write-WARN "端口 $($entry.Port) ($($entry.Name)) 被 $procName (PID=$pid) 占用"
        $portConflict = $true
    } else {
        Write-OK "端口 $($entry.Port) ($($entry.Name)) 可用"
    }
}

if ($portConflict) {
    Write-WARN "部分端口被占用，服务启动时可能失败，请手动释放端口"
}
```

---

## Phase F — Git 初始化 + 中文配置

```powershell
Write-Step "Phase F: Git 初始化"

if (-not (Test-Path (Join-Path $ProjectRoot ".git"))) {
    Push-Location $ProjectRoot
    git init
    Pop-Location
    Write-OK "Git 仓库已初始化"
} else {
    Write-OK "Git 仓库已存在"
}

# 中文配置
git config core.quotepath false
git config i18n.commitEncoding utf-8
git config i18n.logOutputEncoding utf-8

# CRLF
git config core.autocrlf {{gitConfig.crlf}}

# .gitattributes
$gitattributes = Join-Path $ProjectRoot ".gitattributes"
if (-not (Test-Path $gitattributes)) {
    $content = @"
* text=auto eol=lf
*.ps1 text eol=crlf
*.bat text eol=crlf
*.cmd text eol=crlf
*.sln text eol=crlf
"@
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($gitattributes, $content, $utf8NoBom)
    Write-OK ".gitattributes 已创建"
}

# .gitignore
$gitignore = Join-Path $ProjectRoot ".gitignore"
if (-not (Test-Path $gitignore)) {
    $content = @"
# Java
target/
*.class
*.jar

# Python
__pycache__/
*.pyc
.venv/

# Node
node_modules/
dist/

# IDE
.idea/
.vscode/
*.iml

# OS
.DS_Store
Thumbs.db

# Project
logs/
*.log
.tmp-*
env.json
tools.json
infra-result.json
doc-analysis.json
"@
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($gitignore, $content, $utf8NoBom)
    Write-OK ".gitignore 已创建"
}

# Maven 镜像检查
{{#if (not mirrors.maven.hasAliyunMirror)}}
Write-WARN "Maven 未检测到阿里云镜像，建议配置 ~/.m2/settings.xml 以加速下载"
{{/if}}

# 创建 progress.log
$progressLog = Join-Path $ProjectRoot "progress.log"
if (-not (Test-Path $progressLog)) {
    $header = "# Progress Log - {{project.name}}`n# Generated by Agent Harness Generator v4`n# $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')`n"
    Add-Content -Path $progressLog -Value $header -Encoding UTF8
    Write-OK "progress.log 已创建"
}

# 创建 tests/e2e/ 目录
$e2eDir = Join-Path $ProjectRoot "tests\e2e"
if (-not (Test-Path $e2eDir)) {
    New-Item -ItemType Directory -Path $e2eDir -Force | Out-Null
    Write-OK "tests/e2e/ 目录已创建"
}

# 创建 logs/ 目录
$logsDir = Join-Path $ProjectRoot "logs"
if (-not (Test-Path $logsDir)) {
    New-Item -ItemType Directory -Path $logsDir -Force | Out-Null
    Write-OK "logs/ 目录已创建"
}
```

---

## Phase G — 环境摘要

```powershell
Write-Step "Phase G: 环境摘要"

Write-Host ""
Write-Host "项目根目录:   $ProjectRoot" -ForegroundColor White
{{#if project.baseFrameworkRoot}}
Write-Host "基座路径:     {{project.baseFrameworkRoot}}" -ForegroundColor White
{{/if}}
Write-Host "Java 模块:    {{javaModules.modules | map('name') | join(', ')}}" -ForegroundColor White
{{#if pythonServices}}
Write-Host "Python 服务:  {{pythonServices.services | map('name') | join(', ')}}" -ForegroundColor White
{{/if}}
{{#if frontendProject}}
Write-Host "前端项目:     {{frontendProject.name}}" -ForegroundColor White
{{/if}}

$taskCount = (Get-Content (Join-Path $ProjectRoot "task.json") -Raw | ConvertFrom-Json).tasks.Count
Write-Host "任务总数:     $taskCount" -ForegroundColor White

Write-Host ""
Write-Host "下一步操作:" -ForegroundColor Yellow
Write-Host "  powershell -ExecutionPolicy Bypass -File run-loop.ps1" -ForegroundColor Green
Write-Host "  或手动执行第一个任务" -ForegroundColor Green
Write-Host ""
Write-OK "初始化完成!"
```

---

## 生成注意事项

1. **所有 `{{}}` 标记必须从 env.json 注入**，不留模板标记
2. **条件生成**：Python/Frontend 相关 Phase 仅在对应工具 detected=true 时生成
3. **幂等设计**：所有操作先检查是否已存在，避免重复执行
4. **init.ps1 文件本身**：必须以 **UTF-8 WITH BOM** 编码写入（PS 5.1 无 BOM 时中文字节被误读导致解析崩溃）
5. **脚本内生成的文件**：.gitignore、.gitattributes、prompt 文件用 BOM-free UTF-8（`UTF8Encoding($false)`）
6. **错误即退出**：关键工具缺失或基础设施不通 → exit 1
7. **端口检查（v4）**：Phase E2 检查所有服务端口是否被占用，仅警告不阻止
8. **PS 5.1 语法**：必须遵守 `references/powershell-compat.md` 的全部规则
