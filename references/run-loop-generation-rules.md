# run-loop.ps1 生成规则（run-loop-generation-rules.md）

定义 run-loop.ps1 的 11 个功能模块模板，对标实际 500+ 行脚本。

---

## 模块 1 — CLI 参数定义

```powershell
param(
    [string]$StartFrom = "",
    [switch]$DryRun = $false,
    [int]$MaxRetries = 2,
    [int]$MaxTasks = 0,
    [string]$Model = "{{aiEngine.codex.defaultModel}}",
    [string]$Level = "{{aiEngine.codex.defaultLevel}}",
    [ValidateSet("codex","claude")]
    [string]$Engine = "codex"
)

# ★ UTF-8 三行咒语
[Console]::InputEncoding  = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

$ErrorActionPreference = "Stop"
$ProjectRoot = $PSScriptRoot
$RateLimitWaitSec = 30
```

---

## 模块 2 — 辅助函数集

```powershell
# 彩色输出
function Write-Step ($msg) { Write-Host "`n=== STEP: $msg ===" -ForegroundColor Cyan }
function Write-OK   ($msg) { Write-Host "  [OK]   $msg" -ForegroundColor Green }
function Write-FAIL ($msg) { Write-Host "  [FAIL] $msg" -ForegroundColor Red }
function Write-WARN ($msg) { Write-Host "  [WARN] $msg" -ForegroundColor Yellow }
function Write-INFO ($msg) { Write-Host "  [INFO] $msg" -ForegroundColor DarkGray }

# 时间戳
function Get-Timestamp { (Get-Date -Format "yyyy-MM-dd HH:mm:ss") }

# 进度日志
function Log-Progress {
    param([string]$TaskId, [string]$Status, [string]$Detail = "")
    $line = "$(Get-Timestamp) | $TaskId | $Status | $Detail"
    Add-Content -Path (Join-Path $ProjectRoot "progress.log") -Value $line -Encoding UTF8
}

# ★ BOM-free UTF-8 写回 task.json
function Save-Tasks {
    param($tasks, $taskJsonPath)
    $obj = Get-Content $taskJsonPath -Raw | ConvertFrom-Json
    $obj.tasks = $tasks
    $json = $obj | ConvertTo-Json -Depth 10
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($taskJsonPath, $json, $utf8NoBom)
}

# DAG 依赖解析器
function Get-NextTask {
    param($tasks)
    foreach ($t in $tasks) {
        if ($t.status -ne "pending") { continue }
        $depsOk = $true
        foreach ($dep in $t.dependencies) {
            $depTask = $tasks | Where-Object { $_.id -eq $dep }
            if (-not $depTask -or $depTask.status -ne "completed") {
                $depsOk = $false
                break
            }
        }
        if ($depsOk) { return $t }
    }
    return $null
}

# 验证命令构建（快速门控回退）
function Build-VerifyCommand {
    param($task)
    if ($task.e2e_test -and $task.e2e_test -ne "") {
        return $task.e2e_test
    }
    switch ($task.domain) {
        "java" {
            $svc = $task.service
            if ($svc -eq "root") { return "mvn clean compile" }
            if (Test-Path "$ProjectRoot\$svc\$svc-server") {
                return "mvn compile -pl $svc/$svc-server -am"
            }
            return "mvn compile -pl $svc -am"
        }
        "python" {
            $svc = $task.service
            $venvPython = "$ProjectRoot\$svc\.venv\Scripts\python.exe"
            if (Test-Path $venvPython) {
                return "& `"$venvPython`" -m pytest `"$ProjectRoot\$svc\tests`" -v --tb=short"
            }
            return "echo 'Python venv not found for $svc'"
        }
        "frontend" {
            return "Push-Location `"$ProjectRoot\{{frontendProject.name}}`"; npm run build; Pop-Location"
        }
        default {
            return "echo 'No verify command for domain: $($task.domain)'"
        }
    }
}
```

---

## 模块 3 — Run-Verify 多阶段验证器（★★ v4 重写）

```powershell
function Run-Command {
    param([string]$Cmd)
    Write-INFO "执行: $Cmd"

    # Maven -U 注入
    if ($Cmd -match '\bmvn\s') {
        $Cmd = $Cmd -replace '\bmvn\s', 'mvn -U '
    }

    $exitCode = 0
    $oldPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"

    try {
        if ($Cmd -match '&&') {
            if ($Cmd -match '^cd\s+(\S+)\s*&&\s*(.+)$') {
                $workDir = $Matches[1]
                $restCmd = $Matches[2]
                Push-Location (Join-Path $ProjectRoot $workDir)
                cmd /c $restCmd
                $exitCode = $LASTEXITCODE
                Pop-Location
            } else {
                cmd /c $Cmd
                $exitCode = $LASTEXITCODE
            }
        } else {
            Invoke-Expression $Cmd
            $exitCode = $LASTEXITCODE
        }
    } catch {
        Write-FAIL "命令异常: $_"
        $exitCode = 1
    }

    $ErrorActionPreference = $oldPref
    if ($null -eq $exitCode) { $exitCode = 0 }
    return ($exitCode -eq 0)
}

function Run-MultiStageVerify {
    param([object]$Task)

    # ===== 阶段1: 快速门控 =====
    Write-Step "验证阶段1: 快速门控 ($($Task.domain))"
    $gateCmd = Build-VerifyCommand $Task
    if ($gateCmd) {
        $gateOk = Run-Command $gateCmd
        if (-not $gateOk) {
            Write-FAIL "快速门控失败"
            return $false
        }
        Write-OK "快速门控通过"
    }

    # ===== 阶段2: 服务启动 + E2E =====
    $services = Get-RequiredServices $Task

    if ($services.Count -eq 0) {
        Write-OK "无需启动服务，验证完成"
        return $true
    }

    Write-Step "验证阶段2: 启动服务 ($($services -join ', '))"
    $startOk = Start-RequiredServices $services
    if (-not $startOk) {
        Write-FAIL "服务启动失败"
        Stop-AllServices
        return $false
    }

    try {
        $e2eOk = $true

        # 阶段3a: API 端到端测试
        if ($Task.e2e_api_test) {
            Write-Step "验证阶段3a: API 测试"
            $apiOk = Run-Command $Task.e2e_api_test
            if (-not $apiOk) {
                Write-FAIL "API 测试失败"
                $e2eOk = $false
            } else {
                Write-OK "API 测试通过"
            }
        }

        # 阶段3b: Playwright 测试
        if ($e2eOk -and $Task.e2e_playwright) {
            Write-Step "验证阶段3b: Playwright 浏览器测试"
            $pwOk = Run-Command $Task.e2e_playwright
            if (-not $pwOk) {
                Write-FAIL "Playwright 测试失败"
                $e2eOk = $false
            } else {
                Write-OK "Playwright 测试通过"
            }
        }

        return $e2eOk
    }
    finally {
        Write-Step "验证阶段4: 停止服务"
        Stop-AllServices
    }
}
```

---

## 模块 4 — Codex 调用链

参见 `references/claude-code-invocation.md` → `Invoke-Codex` 函数。

关键要点：
- `codex.cmd`（不是 `codex`）
- stdin 管道传 prompt
- BOM-free UTF-8 临时文件
- `Tee-Object` 双输出
- 限流检测 `status (409|503|429)`

---

## 模块 5 — Claude 调用链

参见 `references/claude-code-invocation.md` → `Invoke-Claude` 函数。

关键要点：
- `-p $promptFile` 方式传 prompt
- `--dangerously-skip-permissions`
- `--allowedTools` 白名单
- 限流检测 `rate_limit|overloaded`

---

## 模块 6 — 主循环

```powershell
# 加载 task.json
$taskJsonPath = Join-Path $ProjectRoot "task.json"
$taskData = Get-Content $taskJsonPath -Raw | ConvertFrom-Json
$tasks = @($taskData.tasks)

# 僵尸恢复
$zombies = @($tasks | Where-Object { $_.status -eq "in_progress" })
foreach ($z in $zombies) {
    Write-WARN "恢复僵尸任务: $($z.id) → pending"
    $z.status = "pending"
}
if ($zombies.Count -gt 0) { Save-Tasks $tasks $taskJsonPath }

function Reset-StartFromTask {
    param(
        [object[]]$Tasks,
        [string]$TaskId
    )

    if (-not $TaskId) { return $false }

    $matched = $Tasks | Where-Object { $_.id -eq $TaskId } | Select-Object -First 1
    if (-not $matched) {
        Write-WARN "StartFrom 指定任务不存在: $TaskId"
        return $false
    }

    if ($matched.status -eq "completed") {
        Write-WARN "StartFrom 指定任务已完成，不会重置: $TaskId"
        return $true
    }

    if ($matched.status -ne "pending") {
        Write-WARN "重置 StartFrom 任务状态: $TaskId ($($matched.status) → pending)"
        $matched.status = "pending"
        Save-Tasks $Tasks $taskJsonPath
    }

    return $true
}

if ($StartFrom) {
    $null = Reset-StartFromTask -Tasks $tasks -TaskId $StartFrom
}

# DryRun 模式
if ($DryRun) {
    Write-Step "DryRun 模式 — 任务执行顺序预览"
    $preview = @()
    $simTasks = $tasks | ForEach-Object { $_.PSObject.Copy() }
    while ($true) {
        $next = Get-NextTask $simTasks
        if (-not $next) { break }
        $preview += $next
        $next.status = "completed"
    }
    $i = 1
    foreach ($p in $preview) {
        Write-Host "  $i. [$($p.domain)] $($p.id): $($p.title)"
        $i++
    }
    Write-Host "`n共 $($preview.Count) 个可执行任务"
    exit 0
}

# StartFrom 处理
$skipMode = ($StartFrom -ne "")
$completedCount = 0
$failedCount = 0
$maxLoops = $tasks.Count * ($MaxRetries + 1)
$loopCount = 0

# ===== 主循环 =====
while ($true) {
    $loopCount++
    if ($loopCount -gt $maxLoops) {
        Write-FAIL "安全阀触发: 循环次数超过 $maxLoops"
        break
    }

    # 重新加载 task.json（防止外部修改）
    $taskData = Get-Content $taskJsonPath -Raw | ConvertFrom-Json
    $tasks = @($taskData.tasks)

    $task = Get-NextTask $tasks
    if (-not $task) {
        Write-INFO "没有更多可执行的任务"
        break
    }

    # StartFrom 跳过
    if ($skipMode) {
        if ($task.id -eq $StartFrom) {
            $skipMode = $false
        } else {
            continue
        }
    }

    # MaxTasks 限制
    if ($MaxTasks -gt 0 -and $completedCount -ge $MaxTasks) {
        Write-INFO "已达到 MaxTasks=$MaxTasks 限制"
        break
    }

    Write-Step "任务 $($task.id): $($task.title) [$($task.domain)]"

    # 标记 in_progress
    $task.status = "in_progress"
    Save-Tasks $tasks $taskJsonPath
    Log-Progress $task.id "STARTED"

    # 构建 prompt
    $prompt = Build-Prompt $task
    $logFile = Join-Path $ProjectRoot "logs\$Engine-$($task.id)-attempt1.log"

    # 调用 AI 引擎
    $result = Invoke-AIEngine -PromptContent $prompt -LogFile $logFile

    if ($result.RateLimited) {
        Write-WARN "API 限流，等待后重试..."
        $task.status = "pending"
        Save-Tasks $tasks $taskJsonPath
        continue
    }

    if (-not $result.Success) {
        Write-FAIL "AI 引擎执行失败，跳过验证阶段"
        $task.status = "failed"
        Save-Tasks $tasks $taskJsonPath
        Log-Progress $task.id "FAILED" "ai_engine_failed"
        $failedCount++
        continue
    }

    # 多阶段验证
    $verifyOk = Run-MultiStageVerify $task

    if ($verifyOk) {
        # ===== 验证通过 =====
        $task.status = "completed"
        Save-Tasks $tasks $taskJsonPath
        Log-Progress $task.id "COMPLETED"
        $completedCount++

        # Git 提交（模块 7）
        Git-Commit $task
    } else {
        # ===== 验证失败 → 重试 =====
        $retrySuccess = $false
        for ($retry = 1; $retry -le $MaxRetries; $retry++) {
            Write-WARN "重试 $retry/$MaxRetries..."
            Log-Progress $task.id "RETRY" "attempt $($retry + 1)"

            $retryPrompt = Build-RetryPrompt $task $logFile
            $retryLog = Join-Path $ProjectRoot "logs\$Engine-$($task.id)-attempt$($retry + 1).log"

            $retryResult = Invoke-AIEngine -PromptContent $retryPrompt -LogFile $retryLog
            if ($retryResult.RateLimited) {
                Write-WARN "API 限流，停止当前任务重试"
                $task.status = "pending"
                Save-Tasks $tasks $taskJsonPath
                break
            }

            if (-not $retryResult.Success) {
                Write-WARN "AI 引擎重试失败，跳过本轮验证"
                continue
            }

            $retryVerify = Run-MultiStageVerify $task

            if ($retryVerify) {
                $retrySuccess = $true
                break
            }
        }

        if ($retrySuccess) {
            $task.status = "completed"
            Save-Tasks $tasks $taskJsonPath
            Log-Progress $task.id "COMPLETED" "after retry"
            $completedCount++
            Git-Commit $task
        } else {
            $task.status = "failed"
            Save-Tasks $tasks $taskJsonPath
            Log-Progress $task.id "FAILED" "after $MaxRetries retries"
            $failedCount++
        }
    }

    # 任务间隔（限流保护）
    Start-Sleep -Seconds 10
}
```

---

## 模块 7 — Git 提交

```powershell
function Git-Commit {
    param($task)
    Push-Location $ProjectRoot
    git add -A
    git reset -- task.json progress.log
    $commitMsg = "feat($($task.service)): $($task.title)"
    $hasChanges = (git diff --cached --name-only) -ne $null
    if ($hasChanges) {
        git commit -m $commitMsg
        Write-OK "Git 提交: $commitMsg"
    } else {
        Write-INFO "无文件变更，跳过提交"
    }
    Pop-Location
}
```

---

## 模块 8 — 重试逻辑

```powershell
function Build-RetryPrompt {
    param($task, $lastLogFile)

    $errorOutput = ""
    if (Test-Path $lastLogFile) {
        $errorOutput = Get-Content $lastLogFile -Raw -ErrorAction SilentlyContinue
    }

    $maxChars = 2000
    $errorSnippet = $errorOutput
    if ($errorOutput.Length -gt $maxChars) {
        $errorSnippet = "...(截断)...`n" + $errorOutput.Substring($errorOutput.Length - $maxChars)
    }

    # 加载 prompt-engineering.md 重试模板并注入变量
    $retryPrompt = @"
上次执行任务 $($task.id) 后验证失败。请修复以下错误:

## 错误信息（最后 2000 字符）
$errorSnippet

## 原始任务
**$($task.title)**: $($task.description)

## 验收标准
$($task.acceptance -join "`n- ")

## 修复要求
1. 分析错误原因
2. 修复代码，确保验证命令通过: $($task.e2e_test)
3. 不要引入新的问题

## Windows PowerShell 5.1 限制
- 不要使用 && 或 ||
- 文件写入用 BOM-free UTF-8
"@

    return $retryPrompt
}
```

---

## 模块 9 — 最终统计

```powershell
# 在主循环结束后
$taskData = Get-Content $taskJsonPath -Raw | ConvertFrom-Json
$tasks = @($taskData.tasks)

$stats = @{
    completed = ($tasks | Where-Object { $_.status -eq "completed" }).Count
    failed    = ($tasks | Where-Object { $_.status -eq "failed" }).Count
    pending   = ($tasks | Where-Object { $_.status -eq "pending" }).Count
    skipped   = ($tasks | Where-Object { $_.status -eq "skipped" }).Count
}

Write-Host "`n===== 执行统计 =====" -ForegroundColor Cyan
Write-Host "  完成: $($stats.completed)" -ForegroundColor Green
Write-Host "  失败: $($stats.failed)" -ForegroundColor Red
Write-Host "  待执行: $($stats.pending)" -ForegroundColor Yellow
Write-Host "  跳过: $($stats.skipped)" -ForegroundColor DarkGray

if ($stats.failed -gt 0) {
    Write-Host "`n失败任务:" -ForegroundColor Red
    $failedTasks = $tasks | Where-Object { $_.status -eq "failed" }
    foreach ($ft in $failedTasks) {
        Write-Host "  - $($ft.id): $($ft.title)" -ForegroundColor Red
    }
    $firstFailed = $failedTasks[0].id
    Write-Host "`n重启命令:" -ForegroundColor Yellow
    Write-Host "  powershell -ExecutionPolicy Bypass -File run-loop.ps1 -StartFrom $firstFailed" -ForegroundColor Green
}

Log-Progress "SUMMARY" "DONE" "completed=$($stats.completed) failed=$($stats.failed) pending=$($stats.pending)"
```

---

## 模块 10 — 限流保护

```powershell
# 任务间隔: 每个任务之间等待 10s
Start-Sleep -Seconds 10

# API 限流检测（在 Invoke-Codex / Invoke-Claude 中实现）
# 409/503/429 → 额外等待 30s
# rate_limit/overloaded → 额外等待 30s
```

---

## 模块 11 — 服务生命周期管理（★★★ v4 核心）

完整规范见 `references/service-lifecycle.md`，此处列出 run-loop.ps1 中必须包含的代码骨架：

```powershell
# ===== 服务生命周期初始化 =====
$script:ServiceRegistry = @{}
$script:ServiceDeps = @{}
$script:RunningProcesses = @{}

# 从 env.json 加载服务注册表
$envJsonPath = Join-Path $ProjectRoot "env.json"
if (Test-Path $envJsonPath) {
    $envJson = Get-Content $envJsonPath -Raw | ConvertFrom-Json

    # 加载 Java 服务
    foreach ($svc in $envJson.serviceRegistry.java) {
        $script:ServiceRegistry[$svc.name] = @{
            type = "java"; port = $svc.port; module = $svc.module
            healthPath = $svc.healthPath; startupTimeout = $svc.startupTimeout
            workDir = $ProjectRoot
            cmd = "mvn spring-boot:run -pl $($svc.module) -Dspring-boot.run.jvmArguments=`"-Dfile.encoding=UTF-8`""
        }
    }

    # 加载 Python 服务
    foreach ($svc in $envJson.serviceRegistry.python) {
        $venvPy = Join-Path $ProjectRoot "$($svc.name)\.venv\Scripts\python.exe"
        $script:ServiceRegistry[$svc.name] = @{
            type = "python"; port = $svc.port
            healthPath = $svc.healthPath; startupTimeout = $svc.startupTimeout
            workDir = Join-Path $ProjectRoot $svc.name
            cmd = "`"$venvPy`" -m uvicorn app.main:app --host 0.0.0.0 --port $($svc.port)"
        }
    }

    # 加载 Frontend
    foreach ($svc in $envJson.serviceRegistry.frontend) {
        $script:ServiceRegistry[$svc.name] = @{
            type = "frontend"; port = $svc.port
            healthPath = $svc.healthPath; startupTimeout = $svc.startupTimeout
            workDir = Join-Path $ProjectRoot $svc.name
            cmd = "npm run dev"
        }
    }

    # 加载依赖图
    foreach ($prop in $envJson.serviceDependencyGraph.PSObject.Properties) {
        $script:ServiceDeps[$prop.Name] = @($prop.Value)
    }
}

# ===== 必须包含的函数 =====
# Start-ServiceBackground($ServiceName)   — 见 service-lifecycle.md §3
# Wait-ForHealth($ServiceName)             — 见 service-lifecycle.md §4
# Stop-ServiceByName($ServiceName)         — 见 service-lifecycle.md §5
# Stop-AllServices()                        — 见 service-lifecycle.md §5
# Get-RequiredServices($Task)              — 见 service-lifecycle.md §2
# Start-RequiredServices($ServiceNames)    — 见 service-lifecycle.md §11

# ===== 退出清理 =====
$null = Register-EngineEvent PowerShell.Exiting -Action { Stop-AllServices }
try {
    # ... 主循环（模块 6）...
} finally {
    Stop-AllServices
}
```

---

## 生成注意事项

1. **所有 11 个模块必须完整生成**，缺少任何模块都会导致运行失败
2. **模块 11 是 v4 核心**，必须从 env.json 动态加载服务注册表
3. **UTF-8 三行咒语**必须在 param() 之后立即出现
4. **run-loop.ps1 文件本身**：必须以 **UTF-8 WITH BOM** 编码写入（PS 5.1 无 BOM 时中文字节被误读导致解析崩溃）
5. **脚本内生成的文件**：task.json、prompt 文件、env.json 用 BOM-free UTF-8（`UTF8Encoding($false)`）
6. **codex.cmd（不是 codex）**：避免 PS 5.1 的 .ps1 包装器解析
7. **try/finally**：确保服务在脚本异常退出时也能被清理
8. **PS 5.1 语法**：必须遵守 `references/powershell-compat.md` 的全部规则（不用 `&&`、不用 `$var = if(){}`、`} else {` 同行）
9. **目标行数**：500-600 行（过长影响可读性）
