# validate-harness.ps1 — Harness 文件完整性校验
# 检查: 文件存在性 + BOM + 编码 + 服务注册表完整性
# 用法: powershell -ExecutionPolicy Bypass -File validate-harness.ps1 [-ProjectRoot .]

param(
    [string]$ProjectRoot = "."
)

# ★ UTF-8 三行咒语
[Console]::InputEncoding  = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

$ErrorActionPreference = "Stop"

# ---------- 辅助函数 ----------

$script:ErrorCount = 0
$script:WarnCount = 0

function Write-OK   ($msg) { Write-Host "  [OK]   $msg" -ForegroundColor Green }
function Write-WARN ($msg) { Write-Host "  [WARN] $msg" -ForegroundColor Yellow; $script:WarnCount++ }
function Write-ERR  ($msg) { Write-Host "  [ERR]  $msg" -ForegroundColor Red; $script:ErrorCount++ }
function Write-Step ($msg) { Write-Host "`n=== $msg ===" -ForegroundColor Cyan }

function Test-HasBOM {
    param([string]$FilePath)
    $bytes = [System.IO.File]::ReadAllBytes($FilePath)
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        return $true
    }
    return $false
}

function Test-IsUtf8 {
    param([string]$FilePath)
    try {
        $content = [System.IO.File]::ReadAllText($FilePath, [System.Text.Encoding]::UTF8)
        return $true
    } catch {
        return $false
    }
}

# ---------- 1. 文件存在性检查 ----------

Write-Step "1/5 文件存在性检查"

$requiredFiles = @(
    "AGENTS.md",
    "task.json",
    "init.ps1",
    "run-loop.ps1",
    "env.json"
)

$optionalFiles = @(
    "progress.log",
    "architecture.md",
    ".gitignore",
    ".gitattributes"
)

foreach ($f in $requiredFiles) {
    $path = Join-Path $ProjectRoot $f
    if (Test-Path $path) {
        Write-OK "$f 存在"
    } else {
        Write-ERR "$f 不存在（必需文件）"
    }
}

foreach ($f in $optionalFiles) {
    $path = Join-Path $ProjectRoot $f
    if (Test-Path $path) {
        Write-OK "$f 存在"
    } else {
        Write-WARN "$f 不存在（可选文件）"
    }
}

# ---------- 2. BOM 检查 ----------

Write-Step "2/5 BOM 检查"

# 必须有 BOM 的文件（PS 5.1 要求 .ps1 带 BOM 才能正确解析中文）
$bomRequired = @("init.ps1", "run-loop.ps1")

foreach ($f in $bomRequired) {
    $path = Join-Path $ProjectRoot $f
    if (Test-Path $path) {
        if (Test-HasBOM $path) {
            Write-OK "$f UTF-8 WITH BOM（正确）"
        } else {
            Write-ERR "$f 缺少 BOM（PS 5.1 无法解析中文，必须 UTF-8 WITH BOM）"
        }
    }
}

# 必须 BOM-free 的文件
$bomFreeRequired = @("task.json", "env.json", ".gitignore", ".gitattributes")

foreach ($f in $bomFreeRequired) {
    $path = Join-Path $ProjectRoot $f
    if (Test-Path $path) {
        if (Test-HasBOM $path) {
            Write-ERR "$f 包含 BOM（必须 BOM-free）"
        } else {
            Write-OK "$f BOM-free"
        }
    }
}

# BOM 可选的文件
$bomOptional = @("AGENTS.md", "progress.log")

foreach ($f in $bomOptional) {
    $path = Join-Path $ProjectRoot $f
    if (Test-Path $path) {
        if (Test-HasBOM $path) {
            Write-OK "$f UTF-8 WITH BOM（可选）"
        } else {
            Write-OK "$f BOM-free（可选）"
        }
    }
}

# ---------- 3. UTF-8 编码检查 ----------

Write-Step "3/5 UTF-8 编码检查"

$allFiles = $requiredFiles + $optionalFiles
foreach ($f in $allFiles) {
    $path = Join-Path $ProjectRoot $f
    if (Test-Path $path) {
        if (Test-IsUtf8 $path) {
            Write-OK "$f UTF-8 编码"
        } else {
            Write-ERR "$f 非 UTF-8 编码"
        }
    }
}

# ---------- 4. task.json 结构检查 ----------

Write-Step "4/5 task.json 结构检查"

$taskJsonPath = Join-Path $ProjectRoot "task.json"
if (Test-Path $taskJsonPath) {
    try {
        $taskData = Get-Content $taskJsonPath -Raw | ConvertFrom-Json

        # 版本检查
        if ($taskData.version) {
            Write-OK "version: $($taskData.version)"
        } else {
            Write-WARN "缺少 version 字段"
        }

        # 任务数量
        $taskCount = $taskData.tasks.Count
        Write-OK "任务数量: $taskCount"

        if ($taskData.totalTasks -and $taskData.totalTasks -ne $taskCount) {
            Write-WARN "totalTasks ($($taskData.totalTasks)) 与实际任务数 ($taskCount) 不一致"
        }

        # v4 字段检查
        $v4FieldCount = 0
        $noV4Count = 0
        foreach ($t in $taskData.tasks) {
            if ($t.e2e_services -ne $null) {
                $v4FieldCount++
            } else {
                $noV4Count++
            }
        }

        if ($v4FieldCount -gt 0) {
            Write-OK "v4 e2e_services 字段: $v4FieldCount 个任务有此字段"
        }
        if ($noV4Count -gt 0) {
            Write-WARN "$noV4Count 个任务缺少 e2e_services 字段（v4 要求）"
        }

        # 状态统计
        $stats = $taskData.tasks | Group-Object -Property status
        foreach ($g in $stats) {
            Write-OK "  status=$($g.Name): $($g.Count)"
        }

    } catch {
        Write-ERR "task.json 解析失败: $_"
    }
} else {
    Write-ERR "task.json 不存在，跳过结构检查"
}

# ---------- 5. 服务注册表完整性（v4） ----------

Write-Step "5/5 服务注册表完整性 (v4)"

$envJsonPath = Join-Path $ProjectRoot "env.json"
if (Test-Path $envJsonPath) {
    try {
        $envData = Get-Content $envJsonPath -Raw | ConvertFrom-Json

        # 检查 serviceRegistry 存在
        if ($envData.serviceRegistry) {
            $javaCount = 0
            if ($envData.serviceRegistry.java) { $javaCount = $envData.serviceRegistry.java.Count }
            $pythonCount = 0
            if ($envData.serviceRegistry.python) { $pythonCount = $envData.serviceRegistry.python.Count }
            $frontendCount = 0
            if ($envData.serviceRegistry.frontend) { $frontendCount = $envData.serviceRegistry.frontend.Count }

            Write-OK "serviceRegistry: Java=$javaCount, Python=$pythonCount, Frontend=$frontendCount"

            # 端口唯一性检查
            $ports = @{}
            $allServices = @()
            if ($envData.serviceRegistry.java) { $allServices += $envData.serviceRegistry.java }
            if ($envData.serviceRegistry.python) { $allServices += $envData.serviceRegistry.python }
            if ($envData.serviceRegistry.frontend) { $allServices += $envData.serviceRegistry.frontend }

            $portConflict = $false
            foreach ($svc in $allServices) {
                if ($ports.ContainsKey($svc.port)) {
                    Write-ERR "端口冲突: $($svc.name) 和 $($ports[$svc.port]) 都使用端口 $($svc.port)"
                    $portConflict = $true
                }
                $ports[$svc.port] = $svc.name
            }
            if (-not $portConflict) {
                Write-OK "端口无冲突 ($($ports.Count) 个端口)"
            }
        } else {
            Write-ERR "env.json 缺少 serviceRegistry（v4 必需）"
        }

        # 检查 serviceDependencyGraph 存在
        if ($envData.serviceDependencyGraph) {
            $depCount = ($envData.serviceDependencyGraph | Get-Member -MemberType NoteProperty).Count
            Write-OK "serviceDependencyGraph: $depCount 个服务"
        } else {
            Write-ERR "env.json 缺少 serviceDependencyGraph（v4 必需）"
        }

        # 检查 testing 配置
        if ($envData.testing) {
            Write-OK "testing 配置存在"
            if ($envData.testing.playwright) {
                Write-OK "  playwright: installed=$($envData.testing.playwright.installed)"
            }
        } else {
            Write-WARN "env.json 缺少 testing 配置"
        }

    } catch {
        Write-ERR "env.json 解析失败: $_"
    }
} else {
    Write-WARN "env.json 不存在，跳过服务注册表检查"
}

# ---------- 汇总 ----------

Write-Host "`n$('='*50)" -ForegroundColor Cyan
if ($script:ErrorCount -eq 0) {
    Write-Host "校验通过 (警告: $($script:WarnCount))" -ForegroundColor Green
    exit 0
} else {
    Write-Host "校验失败: $($script:ErrorCount) 个错误, $($script:WarnCount) 个警告" -ForegroundColor Red
    exit 1
}
