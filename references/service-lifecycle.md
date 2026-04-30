# 服务生命周期管理规范（service-lifecycle.md）

run-loop.ps1 第 11 模块的完整规范，定义服务启动、健康检查、停止、进程清理的所有规则。

---

## 1. 服务注册表结构

从 `env.json.serviceRegistry` 动态加载，**不硬编码**任何服务信息。

```powershell
$script:ServiceRegistry = @{}
$script:RunningProcesses = @{}

# 从 env.json 加载
$envJson = Get-Content "env.json" -Raw | ConvertFrom-Json

# Java 服务
foreach ($svc in $envJson.serviceRegistry.java) {
    $script:ServiceRegistry[$svc.name] = @{
        type           = "java"
        port           = $svc.port
        module         = $svc.module
        healthPath     = $svc.healthPath
        startupTimeout = $svc.startupTimeout
        workDir        = $ProjectRoot
        cmd            = "mvn spring-boot:run -pl $($svc.module) -Dspring-boot.run.jvmArguments=`"-Dfile.encoding=UTF-8`""
    }
}

# Python 服务
foreach ($svc in $envJson.serviceRegistry.python) {
    $venvPython = Join-Path $ProjectRoot "$($svc.name)\.venv\Scripts\python.exe"
    $script:ServiceRegistry[$svc.name] = @{
        type           = "python"
        port           = $svc.port
        healthPath     = $svc.healthPath
        startupTimeout = $svc.startupTimeout
        workDir        = Join-Path $ProjectRoot $svc.name
        cmd            = "`"$venvPython`" -m uvicorn app.main:app --host 0.0.0.0 --port $($svc.port)"
    }
}

# Frontend
foreach ($svc in $envJson.serviceRegistry.frontend) {
    $script:ServiceRegistry[$svc.name] = @{
        type           = "frontend"
        port           = $svc.port
        healthPath     = $svc.healthPath
        startupTimeout = $svc.startupTimeout
        workDir        = Join-Path $ProjectRoot $svc.name
        cmd            = "npm run dev"
    }
}
```

---

## 2. 服务依赖图

从 `env.json.serviceDependencyGraph` 加载，测试某服务时自动启动其所有依赖。

> 关键语义：如果任务显式写了 `e2e_services`，必须完全尊重该字段。
> `e2e_services: []` 表示“本任务只跑快速门控，不启动任何服务”，不能再从 `Task.service` 或依赖图推断服务。
> 只有旧版任务缺少 `e2e_services` 字段时，才允许按 `serviceDependencyGraph` 做兼容性推断。

```powershell
$script:ServiceDeps = @{}
$depGraph = $envJson.serviceDependencyGraph
foreach ($prop in $depGraph.PSObject.Properties) {
    $script:ServiceDeps[$prop.Name] = @($prop.Value)
}
```

### Get-RequiredServices 函数

```powershell
function Get-RequiredServices {
    param([object]$Task)

    $serviceName = $Task.service
    $required = @()

    # 如果 task 显式声明了 e2e_services，完全尊重声明值。
    # 空数组是合法值，表示无需启动服务；不要再从 serviceDependencyGraph 推断。
    $hasExplicitE2eServices = $Task.PSObject.Properties.Name -contains "e2e_services"
    if ($hasExplicitE2eServices) {
        if ($null -eq $Task.e2e_services) {
            return @()
        }
        return @($Task.e2e_services)
    }

    # 兼容旧版 task.json：缺少 e2e_services 字段时，才从依赖图推断
    if (-not $serviceName) {
        return @()
    }
    if ($script:ServiceDeps.ContainsKey($serviceName)) {
        $deps = $script:ServiceDeps[$serviceName]
        foreach ($dep in $deps) {
            if ($required -notcontains $dep) {
                $required += $dep
            }
        }
    }

    # 添加服务本身
    if ($required -notcontains $serviceName) {
        $required += $serviceName
    }

    # 前端任务额外需要 ml-admin (dev server)
    if ($Task.domain -eq "frontend" -and $required -notcontains "ml-admin") {
        $required += "ml-admin"
    }

    return $required
}
```

---

## 3. 启动方式

使用 `Start-Process -PassThru -WindowStyle Hidden` + `cmd /c` 包装。

```powershell
function Start-ServiceBackground {
    param([string]$ServiceName)

    $svc = $script:ServiceRegistry[$ServiceName]
    if (-not $svc) {
        Write-WARN "服务 $ServiceName 未在注册表中找到，跳过启动"
        return $false
    }

    # 检查是否已在运行
    if ($script:RunningProcesses.ContainsKey($ServiceName)) {
        Write-INFO "$ServiceName 已在运行 (PID=$($script:RunningProcesses[$ServiceName].PID))"
        return $true
    }

    # 检查端口是否被占用
    $portInUse = Get-NetTCPConnection -LocalPort $svc.port -State Listen -ErrorAction SilentlyContinue
    if ($portInUse) {
        $existPid = $portInUse.OwningProcess
        Write-WARN "$ServiceName 端口 $($svc.port) 已被 PID=$existPid 占用，视为已运行"
        $script:RunningProcesses[$ServiceName] = @{
            PID  = $existPid
            Port = $svc.port
            Name = $ServiceName
            External = $true
        }
        return $true
    }

    # 确保日志目录存在
    $logsDir = Join-Path $ProjectRoot "logs"
    if (-not (Test-Path $logsDir)) {
        New-Item -ItemType Directory -Path $logsDir -Force | Out-Null
    }
    $logFile = Join-Path $logsDir "$ServiceName.log"

    # 启动后台进程
    $workDir = $svc.workDir
    $cmd = $svc.cmd

    Write-INFO "启动 $ServiceName (端口: $($svc.port))..."

    $proc = Start-Process -FilePath "cmd.exe" `
        -ArgumentList "/c cd /d `"$workDir`" && $cmd > `"$logFile`" 2>&1" `
        -WindowStyle Hidden `
        -PassThru

    $script:RunningProcesses[$ServiceName] = @{
        PID      = $proc.Id
        Port     = $svc.port
        Name     = $ServiceName
        External = $false
    }

    return $true
}
```

---

## 4. 健康检查

轮询 HTTP 端点，支持自定义超时和间隔。

```powershell
function Wait-ForHealth {
    param(
        [string]$ServiceName,
        [int]$OverrideTimeout = 0
    )

    $svc = $script:ServiceRegistry[$ServiceName]
    if (-not $svc) { return $false }

    $timeout = $svc.startupTimeout
    if ($OverrideTimeout -gt 0) { $timeout = $OverrideTimeout }
    $interval = $envJson.testing.healthCheckInterval
    if (-not $interval -or $interval -lt 1) { $interval = 5 }

    $url = "http://localhost:$($svc.port)$($svc.healthPath)"
    $elapsed = 0

    Write-INFO "等待 $ServiceName 健康检查: $url (超时: ${timeout}s)"

    while ($elapsed -lt $timeout) {
        try {
            $resp = Invoke-WebRequest -Uri $url -TimeoutSec 3 -UseBasicParsing -ErrorAction Stop
            if ($resp.StatusCode -eq 200) {
                Write-OK "$ServiceName 健康检查通过 (${elapsed}s)"
                return $true
            }
        } catch {
            # 尚未就绪，继续等待
        }

        Start-Sleep -Seconds $interval
        $elapsed += $interval

        # 检查进程是否还活着
        if ($script:RunningProcesses.ContainsKey($ServiceName)) {
            $info = $script:RunningProcesses[$ServiceName]
            if (-not $info.External) {
                $proc = Get-Process -Id $info.PID -ErrorAction SilentlyContinue
                if (-not $proc) {
                    Write-FAIL "$ServiceName 进程已退出 (PID=$($info.PID))，查看日志: logs\$ServiceName.log"
                    return $false
                }
            }
        }
    }

    Write-FAIL "$ServiceName 健康检查超时 (${timeout}s)"
    return $false
}
```

---

## 5. 停止方式

`taskkill /PID /T /F` 杀进程树 + 端口兜底。

```powershell
function Stop-ServiceByName {
    param([string]$ServiceName)

    if (-not $script:RunningProcesses.ContainsKey($ServiceName)) { return }

    $info = $script:RunningProcesses[$ServiceName]

    # 外部进程（端口被占用时记录的）不杀
    if ($info.External) {
        Write-INFO "跳过外部进程 $ServiceName (PID=$($info.PID))"
        $script:RunningProcesses.Remove($ServiceName)
        return
    }

    # 方式1: 杀进程树
    $null = & taskkill /PID $info.PID /T /F 2>&1

    # 方式2: 端口兜底
    Start-Sleep -Milliseconds 500
    $portPid = (Get-NetTCPConnection -LocalPort $info.Port -State Listen -ErrorAction SilentlyContinue).OwningProcess
    if ($portPid) {
        Stop-Process -Id $portPid -Force -ErrorAction SilentlyContinue
    }

    $script:RunningProcesses.Remove($ServiceName)
    Write-INFO "已停止 $ServiceName (PID=$($info.PID))"
}

function Stop-AllServices {
    $names = @($script:RunningProcesses.Keys)
    foreach ($name in $names) {
        Stop-ServiceByName $name
    }
    Write-INFO "所有服务已停止"
}
```

---

## 6. 日志收集

每个服务的 stdout/stderr 重定向到 `logs/{service}.log`。

```
项目根目录/
└── logs/
    ├── ml-system.log
    ├── ml-task.log
    ├── ml-dataset.log
    ├── ml-train.log
    ├── ml-admin.log
    └── ...
```

- 启动时自动创建 `logs/` 目录
- 每次启动覆盖旧日志（`>` 而非 `>>`）
- 健康检查失败时提示查看日志文件

---

## 7. Java 特殊处理

### 7.1 JVM 编码参数
```powershell
# mvn spring-boot:run 时注入 UTF-8 编码
$cmd = "mvn spring-boot:run -pl $module -Dspring-boot.run.jvmArguments=`"-Dfile.encoding=UTF-8`""
```

### 7.2 Flyway 迁移顺序
- **ml-system 必须最先启动**：它执行 Flyway 迁移建表
- 等 ml-system 健康检查通过后，再启动其他 Java 服务
- 其他服务的 Flyway 配置为 `spring.flyway.enabled=false`（由 Nacos 配置控制）

### 7.3 Spring Boot 启动慢
- 首次启动：Maven 下载依赖 + 编译 + Flyway + Spring Bean 初始化 → 可能 90-120s
- 后续启动：依赖已缓存 → 约 30-60s
- `startupTimeout` 设为 120s，健康检查间隔 5s

### 7.4 JVM 子进程残留
- `cmd.exe` → `mvn.cmd` → `java.exe` 三层进程链
- `taskkill /PID /T /F` 的 `/T` 参数杀整个进程树
- 端口兜底确保 `java.exe` 被清理

### 7.5 Maven 缓存优化（可选）
```powershell
# 如果重复启动同一服务，可先 package 再 java -jar
# mvn package -pl $module -am -DskipTests -q
# java -jar $module/target/*.jar
# 但 MVP 阶段用 spring-boot:run 更简单可靠
```

---

## 8. Python 特殊处理

### 8.1 venv 激活路径（Windows）
```powershell
$venvPython = Join-Path $ProjectRoot "$serviceName\.venv\Scripts\python.exe"
# 直接使用完整路径，不需要 activate
```

### 8.2 uvicorn 参数
```powershell
$cmd = "`"$venvPython`" -m uvicorn app.main:app --host 0.0.0.0 --port $port"
# --host 0.0.0.0 确保外部可访问（localhost 默认只绑定 127.0.0.1）
```

### 8.3 Celery worker 启动
```powershell
# 仅在 E2E 任务需要异步任务处理时启动
# Windows 必须用 solo pool
$celeryCmd = "`"$venvPython`" -m celery -A app.celery_app worker --pool=solo --concurrency=1 -l info"
```

---

## 9. Frontend 特殊处理

### 9.1 Vite dev server
```powershell
# npm run dev 启动 Vite
$cmd = "npm run dev"
$workDir = Join-Path $ProjectRoot "ml-admin"
```

### 9.2 健康检查注意
- Vite 端口就绪 ≠ 页面就绪（首次编译需要时间）
- 健康检查 URL: `http://localhost:5173/`
- 可能返回 HTML 内容而非标准 200，只要 StatusCode=200 就算通过

### 9.3 API 代理
- Vite 的 `vite.config.ts` 通常配置了 `/api` 代理到后端
- 前端 E2E 测试需要后端服务也在运行

---

## 10. Playwright 集成

### 10.1 安装（init.ps1 Phase D2）
```powershell
Push-Location (Join-Path $ProjectRoot "ml-admin")
npm install -D "@playwright/test" --silent
npx playwright install chromium --with-deps
Pop-Location
```

### 10.2 测试执行
```powershell
# 方式1: npx playwright test（推荐自动化）
$playwrightCmd = "cd /d `"$(Join-Path $ProjectRoot 'ml-admin')`" && npx playwright test tests/e2e/$testFile --reporter=list"
cmd /c $playwrightCmd

# 方式2: playwright MCP（推荐交互式验证）
# 由 AI 代理通过 MCP 工具直接调用
# playwright MCP: 打开 http://localhost:5173/projects → 截图
```

### 10.3 测试文件位置
```
ml-admin/
├── tests/
│   └── e2e/
│       ├── projects.spec.ts     # 项目管理页面
│       ├── tasks.spec.ts        # 任务管理页面
│       ├── datasets.spec.ts     # 数据集管理页面
│       └── full.spec.ts         # 全链路测试
├── playwright.config.ts         # Playwright 配置
└── ...
```

### 10.4 Playwright 配置模板
```typescript
// playwright.config.ts
import { defineConfig } from '@playwright/test';

export default defineConfig({
  testDir: './tests/e2e',
  timeout: 30000,
  use: {
    baseURL: 'http://localhost:5173',
    headless: true,
    screenshot: 'only-on-failure',
  },
  reporter: [['list'], ['html', { open: 'never' }]],
  outputDir: './tests/e2e/results',
});
```

### 10.5 截图输出
```
ml-admin/tests/e2e/
├── results/           # Playwright 测试结果
└── screenshots/       # 手动截图（playwright MCP）
```

---

## 11. 启动顺序管理

### 拓扑排序启动

```powershell
function Start-RequiredServices {
    param([string[]]$ServiceNames)

    # 1. 按依赖关系排序：先启动被依赖的服务
    $sorted = @()
    $visited = @{}

    function Visit-Service($name) {
        if ($visited[$name]) { return }
        $visited[$name] = $true
        if ($script:ServiceDeps.ContainsKey($name)) {
            foreach ($dep in $script:ServiceDeps[$name]) {
                Visit-Service $dep
            }
        }
        if ($ServiceNames -contains $name -or
            $script:ServiceDeps.Values | Where-Object { $_ -contains $name }) {
            $sorted += $name
        }
    }

    foreach ($name in $ServiceNames) {
        Visit-Service $name
    }

    # 2. 按排序顺序启动
    foreach ($name in $sorted) {
        if (-not $script:ServiceRegistry.ContainsKey($name)) { continue }

        $started = Start-ServiceBackground $name
        if (-not $started) {
            Write-FAIL "无法启动 $name"
            return $false
        }

        $healthy = Wait-ForHealth $name
        if (-not $healthy) {
            Write-FAIL "$name 健康检查失败，中止启动链"
            Stop-AllServices
            return $false
        }
    }

    return $true
}
```

### 关键规则

1. **ml-system 始终最先启动**（Flyway 建表）
2. 等 ml-system 健康后再启动其他 Java 服务
3. Python 服务独立于 Java 服务，可并行（但当前用串行简化实现）
4. Frontend dev server 最后启动（需要后端 API 可用）

---

## 12. Run-Verify 多阶段流程

```powershell
function Run-MultiStageVerify {
    param([object]$Task)

    # ===== 阶段1: 快速门控 =====
    Write-Step "阶段1: 快速门控 ($($Task.domain))"

    $gateCmd = $Task.e2e_test
    if ($gateCmd) {
        $gateResult = Run-Command $gateCmd
        if (-not $gateResult) {
            Write-FAIL "快速门控失败，不启动服务"
            return $false
        }
    }

    # ===== 阶段2: 服务启动 + E2E =====
    $services = Get-RequiredServices $Task
    if ($services.Count -eq 0) {
        Write-OK "无需启动服务，快速门控已通过"
        return $true
    }

    Write-Step "阶段2: 启动服务 ($($services -join ', '))"

    $startOk = Start-RequiredServices $services
    if (-not $startOk) {
        Write-FAIL "服务启动失败"
        Stop-AllServices
        return $false
    }

    try {
        # ===== 阶段3: API/UI 端到端测试 =====
        $e2eOk = $true

        # API 测试
        if ($Task.e2e_api_test) {
            Write-Step "阶段3a: API 端到端测试"
            $apiResult = Run-Command $Task.e2e_api_test
            if (-not $apiResult) {
                Write-FAIL "API 端到端测试失败"
                $e2eOk = $false
            }
        }

        # Playwright 测试
        if ($e2eOk -and $Task.e2e_playwright) {
            Write-Step "阶段3b: Playwright 浏览器测试"
            $pwResult = Run-Command $Task.e2e_playwright
            if (-not $pwResult) {
                Write-FAIL "Playwright 测试失败"
                $e2eOk = $false
            }
        }

        return $e2eOk
    }
    finally {
        # ===== 阶段4: 清理 =====
        Write-Step "阶段4: 停止所有服务"
        Stop-AllServices
    }
}
```
