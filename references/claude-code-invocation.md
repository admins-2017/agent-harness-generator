# Claude Code CLI 完整调用规范（claude-code-invocation.md）

与 Codex CLI 对等的 Claude Code 调用规范，用于 run-loop.ps1 的 `-Engine claude` 模式。

---

## 1. 双引擎对照表

| 项目 | Codex CLI | Claude Code |
|------|-----------|-------------|
| **命令** | `codex.cmd` | `claude` |
| **执行模式** | `exec -s danger-full-access` | `code --dangerously-skip-permissions` |
| **prompt 传入** | stdin 管道 | `-p $promptFile` |
| **工作目录** | `-C $ProjectRoot` | `--cwd $ProjectRoot` |
| **输出捕获** | `2>&1 \| Tee-Object` | `2>&1 \| Tee-Object` |
| **工具权限** | 内置全权限 | `--allowedTools Edit,Read,Bash,Write,...` |
| **临时文件** | BOM-free UTF-8 | BOM-free UTF-8 |
| **限流检测** | `status (409\|503\|429)` | `rate_limit\|overloaded` |
| **模型选择** | `--model gpt-5.4` | 通过 API 配置 |
| **推理等级** | `-c model_reasoning_effort="xhigh"` | N/A |

---

## 2. Codex CLI 调用链

```powershell
function Invoke-Codex {
    param([string]$PromptContent, [string]$LogFile)

    # 1. 写 prompt 临时文件（BOM-free UTF-8）
    $promptFile = Join-Path $ProjectRoot ".tmp-codex-prompt.md"
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($promptFile, $PromptContent, $utf8NoBom)

    # 2. 通过 stdin 管道传给 codex.cmd
    # 注意：Codex CLI 0.125+ 不支持 --level，推理等级必须通过 -c model_reasoning_effort=... 传入。
    # 使用数组参数，避免 .Split(' ') 破坏带空格/引号的路径和 -c 配置值。
    $codexArgs = @(
        "exec",
        "-C", $ProjectRoot,
        "-s", "danger-full-access",
        "--model", $Model,
        "-c", "model_reasoning_effort=`"$Level`"",
        "--ephemeral",
        "-"
    )

    $oldPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"

    Get-Content $promptFile -Raw | & codex.cmd @codexArgs 2>&1 | Tee-Object -FilePath $LogFile

    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = $oldPref

    if ($null -eq $exitCode) { $exitCode = 0 }

    # 3. 检测 API 限流
    $logContent = Get-Content $LogFile -Raw -ErrorAction SilentlyContinue
    if ($logContent -match 'status (409|503|429)') {
        Write-WARN "检测到 API 限流，等待 ${RateLimitWaitSec}s..."
        Start-Sleep -Seconds $RateLimitWaitSec
        return @{ Success = $false; RateLimited = $true; ExitCode = $exitCode }
    }

    return @{ Success = ($exitCode -eq 0); RateLimited = $false; ExitCode = $exitCode }
}
```

### 关键注意点

1. **`codex.cmd`（不是 `codex`）**：PS 5.1 会将 `codex` 解析为 `codex.ps1` 包装器，导致 NativeCommandError
2. **stdin 管道**：prompt 通过管道传入，不是命令行参数（prompt 可能很长）
3. **`Tee-Object`**：同时输出到控制台和日志文件
4. **`--ephemeral -`**：临时模式 + 从 stdin 读取
5. **`-c model_reasoning_effort="..."`**：Codex CLI 使用配置项传入推理等级，不生成已废弃/不支持的 `--level`
6. **`$ErrorActionPreference = "Continue"`**：codex 的 stderr 输出不应终止脚本

---

## 3. Claude Code 调用链

```powershell
function Invoke-Claude {
    param([string]$PromptContent, [string]$LogFile)

    # 1. 写 prompt 文件（BOM-free UTF-8）
    $promptFile = Join-Path $ProjectRoot ".tmp-claude-prompt.md"
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($promptFile, $PromptContent, $utf8NoBom)

    # 2. 调用 claude code
    $allowedTools = "Edit,Read,Bash,Write,MultiEdit,Glob,Grep,LS"
    $claudeArgs = @(
        "code"
        "--dangerously-skip-permissions"
        "-p", $promptFile
        "--cwd", $ProjectRoot
        "--allowedTools", $allowedTools
    )

    $oldPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"

    & claude $claudeArgs 2>&1 | Tee-Object -FilePath $LogFile

    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = $oldPref

    if ($null -eq $exitCode) { $exitCode = 0 }

    # 3. 检测限流
    $logContent = Get-Content $LogFile -Raw -ErrorAction SilentlyContinue
    if ($logContent -match 'rate_limit|overloaded') {
        Write-WARN "检测到 Claude API 限流，等待 ${RateLimitWaitSec}s..."
        Start-Sleep -Seconds $RateLimitWaitSec
        return @{ Success = $false; RateLimited = $true; ExitCode = $exitCode }
    }

    return @{ Success = ($exitCode -eq 0); RateLimited = $false; ExitCode = $exitCode }
}
```

---

## 4. 统一调用接口

```powershell
function Invoke-AIEngine {
    param([string]$PromptContent, [string]$LogFile)

    switch ($Engine) {
        "codex" {
            return Invoke-Codex -PromptContent $PromptContent -LogFile $LogFile
        }
        "claude" {
            return Invoke-Claude -PromptContent $PromptContent -LogFile $LogFile
        }
        default {
            Write-FAIL "未知引擎: $Engine"
            return @{ Success = $false; RateLimited = $false; ExitCode = 1 }
        }
    }
}
```

---

## 5. 引擎切换配置

run-loop.ps1 通过 `param()` 中的 `-Engine` 参数切换：

```powershell
param(
    [ValidateSet("codex", "claude")]
    [string]$Engine = "codex",        # 默认使用 Codex
    [string]$Model = "gpt-5.4",       # Codex 模型
    [string]$Level = "xhigh",         # Codex 推理等级
    [int]$RateLimitWaitSec = 30       # 限流等待时间
)
```

### 使用示例

```powershell
# Codex 模式（默认）
powershell -ExecutionPolicy Bypass -File run-loop.ps1

# Claude 模式
powershell -ExecutionPolicy Bypass -File run-loop.ps1 -Engine claude

# 指定模型
powershell -ExecutionPolicy Bypass -File run-loop.ps1 -Engine codex -Model gpt-5.4 -Level xhigh
```

---

## 6. 日志管理

每次 AI 调用的日志保存在 `logs/` 目录：

```
logs/
├── codex-W01-J01-attempt1.log
├── codex-W01-J01-attempt2.log    # 重试
├── claude-W04-F01-attempt1.log
└── ...
```

命名格式: `{engine}-{taskId}-attempt{n}.log`
