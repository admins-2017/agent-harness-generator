# PowerShell 5.1 兼容性 + 中文编码规则（powershell-compat.md）

生成的所有 .ps1 脚本必须遵守以下规则。

---

## 0. 文件编码：UTF-8 WITH BOM（最关键规则）

> **PS 5.1 已知 Bug（Microsoft Q&A #3850223, PowerShell/PowerShell#26642）：**
> PS 5.1 读取 .ps1 文件时，若无 UTF-8 BOM，会用系统默认编码（中文 Windows = GBK）解析。
> UTF-8 中文字节被误读为 GBK 后，某些字节恰好是 `0x22`（双引号），导致解析器报
> **"字符串缺少终止符"** 级联错误。

### 编码规则表

| 文件类型 | 编码 | 原因 |
|---------|------|------|
| **`.ps1` 脚本** | **UTF-8 WITH BOM** (`0xEF 0xBB 0xBF`) | PS 5.1 需要 BOM 才能识别 UTF-8 |
| **`.json` 文件** | UTF-8 **无 BOM** | JSON RFC 8259 禁止 BOM |
| **`.md` 文件** | UTF-8（BOM 可选） | 多数工具兼容 |

### 生成代码写入 .ps1 时必须使用

```powershell
# 写 .ps1 → 带 BOM
$utf8Bom = New-Object System.Text.UTF8Encoding($true)
[System.IO.File]::WriteAllText($path, $content, $utf8Bom)

# 写 .json → 无 BOM
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($path, $json, $utf8NoBom)
```

---

## 1. 脚本头部强制模板

**每个生成的 .ps1 文件必须以此开头**（`param()` 块之后紧跟）：

```powershell
# ★ UTF-8 三行咒语（缺任何一行中文都会乱码）
[Console]::InputEncoding  = [System.Text.Encoding]::UTF8  # ← 管道输入（prompt→codex）
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8  # ← 控制台输出（中文任务标题）
$OutputEncoding = [System.Text.Encoding]::UTF8             # ← 外部程序管道（git/mvn/npm）
```

### 每行的作用

| 行 | 缺失时的后果 |
|----|------------|
| `[Console]::InputEncoding = UTF8` | 中文 prompt 通过管道传给 codex.cmd 时乱码 |
| `[Console]::OutputEncoding = UTF8` | 控制台显示中文任务标题、错误信息乱码 |
| `$OutputEncoding = UTF8` | git commit -m 的中文、mvn 编译错误等管道输出乱码 |

---

## 2. PS 5.1 语法限制

| 问题 | PS 5.1 行为 | 解决方案 |
|------|------------|---------|
| **`&&` / `\|\|`** | 语法错误（PS 7+ 才支持） | 用 `;` 或 `if ($LASTEXITCODE -eq 0) { }` |
| **stderr 终止** | `java -version` 写 stderr → 终止性错误 | 临时 `$ErrorActionPreference = "Continue"` |
| **heredoc `<<`** | 不支持 | 用 here-string `@"..."@` |
| **here-string** | `@'` 后不能有任何字符，`'@` 必须在行首 | 严格换行格式 |
| **.ps1 包装器** | `codex` 可能解析为 `codex.ps1` 而非 `codex.cmd` | 始终使用 `codex.cmd` |
| **`$LASTEXITCODE` null** | 某些命令不设退出码 | `if ($null -eq $exitCode) { $exitCode = 0 }` |
| **cmd /c 路径** | cmd.exe 需要反斜杠 | `$cmd -replace '/', '\\'` |
| **嵌套 PS 调用** | `-Command` 中套 `-Command` 出错 | 拆分为独立调用 |
| **目录不存在** | 写文件到不存在的目录报错 | `New-Item -ItemType Directory -Force` |
| **`&&` 在字符串中** | task.json 的 e2e_test 含 `&&` | 委托 `cmd /c "$cmd"` 执行 |

### `&&` 处理模板

```powershell
# task.json 中的 e2e_test 可能含 &&（如 "cd ml-admin && npm run build"）
# PS 5.1 不支持 &&，必须委托 cmd /c
if ($cmd -match '&&') {
    # 分离 "cd xxx && rest" 模式
    if ($cmd -match '^cd\s+(\S+)\s*&&\s*(.+)$') {
        $workDir = $Matches[1]
        $restCmd = $Matches[2]
        Push-Location $workDir
        $restCmd -split '&&' | ForEach-Object {
            $sub = $_.Trim()
            if ($sub) { cmd /c $sub }
        }
        Pop-Location
    } else {
        cmd /c $cmd
    }
} else {
    Invoke-Expression $cmd
}
```

---

## 3. BOM 策略表

| 文件类型 | BOM 策略 | 写入方式 |
|---------|---------|---------|
| **task.json** | ★ 必须 BOM-free | `[System.IO.File]::WriteAllText($path, $json, (New-Object System.Text.UTF8Encoding($false)))` |
| **env.json** | ★ 必须 BOM-free | 同上 |
| **prompt 临时文件** | ★ 必须 BOM-free | 同上（Codex/Claude 可能误读 BOM 字节） |
| **.gitignore** | ★ 必须 BOM-free | 同上（Git 首行匹配可能异常） |
| **.gitattributes** | ★ 必须 BOM-free | 同上 |
| **progress.log** | 可容忍 BOM | `Add-Content -Encoding UTF8`（PS 5.1 默认带 BOM） |
| **AGENTS.md** | 可容忍 BOM | Markdown 渲染无影响 |
| **init.ps1** | 可容忍 BOM | PS 脚本执行不受 BOM 影响 |
| **run-loop.ps1** | 可容忍 BOM | 同上 |

### BOM-free 写入辅助函数

```powershell
function Write-Utf8NoBom {
    param(
        [string]$Path,
        [string]$Content
    )
    $dir = Split-Path $Path -Parent
    if ($dir -and -not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Content, $utf8NoBom)
}
```

---

## 4. 编码环境变量

生成的 init.ps1 Phase A 必须设置以下环境变量：

```powershell
# Maven 中文编译输出
if (-not $env:MAVEN_OPTS -or $env:MAVEN_OPTS -notmatch 'file\.encoding') {
    $env:MAVEN_OPTS = "$env:MAVEN_OPTS -Dfile.encoding=UTF-8"
}

# Python 中文输出
$env:PYTHONIOENCODING = "utf-8"

# Node.js 内存限制（大项目构建需要）
$env:NODE_OPTIONS = "--max-old-space-size=4096"
```

---

## 5. 后台进程管理（v4 新增）

### 5.1 启动方式选择

| 方案 | 优点 | 缺点 | 推荐 |
|------|------|------|------|
| `Start-Job` | PS 原生 | 输出捕获复杂；Java 子进程残留 | ❌ |
| `Start-Process -PassThru` | 获得 PID；窗口可隐藏 | 需 `cmd /c` 包装 | ✅ |
| `[Diagnostics.Process]::Start()` | 完全控制 | 代码复杂 | 仅特殊场景 |

### 5.2 推荐的后台启动模板

```powershell
function Start-ServiceBackground {
    param(
        [string]$ServiceName,
        [string]$Command,
        [string]$WorkDir,
        [int]$Port
    )

    # 确保日志目录存在
    $logsDir = Join-Path $ProjectRoot "logs"
    if (-not (Test-Path $logsDir)) {
        New-Item -ItemType Directory -Path $logsDir -Force | Out-Null
    }

    $logFile = Join-Path $logsDir "$ServiceName.log"

    # 使用 cmd /c 包装，确保工作目录正确
    $proc = Start-Process -FilePath "cmd.exe" `
        -ArgumentList "/c cd /d `"$WorkDir`" && $Command > `"$logFile`" 2>&1" `
        -WindowStyle Hidden `
        -PassThru

    $script:RunningProcesses[$ServiceName] = @{
        PID  = $proc.Id
        Port = $Port
        Name = $ServiceName
    }

    Write-INFO "已启动 $ServiceName (PID=$($proc.Id), Port=$Port)"
}
```

### 5.3 停止方式（双重保险）

```powershell
function Stop-ServiceByName {
    param([string]$ServiceName)

    if (-not $script:RunningProcesses.ContainsKey($ServiceName)) { return }

    $info = $script:RunningProcesses[$ServiceName]

    # 方式1: 杀进程树（/T 包含子进程）
    $null = & taskkill /PID $info.PID /T /F 2>&1

    # 方式2: 按端口兜底（Java 的 cmd→mvn→java 进程链可能导致 PID 变化）
    $portPid = (Get-NetTCPConnection -LocalPort $info.Port -State Listen -ErrorAction SilentlyContinue).OwningProcess
    if ($portPid -and $portPid -ne $info.PID) {
        Stop-Process -Id $portPid -Force -ErrorAction SilentlyContinue
    }

    $script:RunningProcesses.Remove($ServiceName)
    Write-INFO "已停止 $ServiceName"
}

function Stop-AllServices {
    $names = @($script:RunningProcesses.Keys)
    foreach ($name in $names) {
        Stop-ServiceByName $name
    }
}
```

### 5.4 脚本退出清理

```powershell
# 在脚本开头注册退出钩子
$script:RunningProcesses = @{}
$null = Register-EngineEvent PowerShell.Exiting -Action {
    Stop-AllServices
}

# 主循环用 try/finally 包裹
try {
    # ... main loop ...
} finally {
    Stop-AllServices
}
```

---

## 6. 脚本执行方式

生成的 README 中必须说明：

```powershell
# ★ 正确执行方式（必须加 -ExecutionPolicy Bypass）
powershell -ExecutionPolicy Bypass -File init.ps1
powershell -ExecutionPolicy Bypass -File run-loop.ps1

# ❌ 错误方式（可能被执行策略拦截）
.\init.ps1
```

---

## 7. 特殊字符处理

### 路径中的空格

```powershell
# ❌ 错误
cd $path
# ✅ 正确
Push-Location "$path"
```

### 路径中的中文

```powershell
# Git 操作前确保 quotepath 关闭
git config core.quotepath false
```

### JSON 中的中文

```powershell
# ConvertTo-Json 在 PS 5.1 中会转义非 ASCII 字符为 \uXXXX
# 需要反转义（如果需要可读性）
$json = $obj | ConvertTo-Json -Depth 10
# PS 5.1 的 ConvertTo-Json 默认会转义中文，这通常不影响解析
# 但如果需要人类可读，可以用正则替换
$json = [System.Text.RegularExpressions.Regex]::Unescape($json)
```
