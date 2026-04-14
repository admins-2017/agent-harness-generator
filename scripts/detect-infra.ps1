# detect-infra.ps1 — Phase 0c: 基础设施连通性测试
# 输入: 包含基础设施地址的 JSON 文件（由 Phase 0b 设计文档分析产生）
# 输出: 将 reachable 结果写回 JSON
# 用法: powershell -ExecutionPolicy Bypass -File detect-infra.ps1 -InfraJsonFile doc-analysis-infra.json [-OutputFile infra-result.json]

param(
    [Parameter(Mandatory=$true)]
    [string]$InfraJsonFile,
    [string]$OutputFile = "infra-result.json"
)

# ★ UTF-8 三行咒语
[Console]::InputEncoding  = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

$ErrorActionPreference = "Stop"

# ---------- 辅助函数 ----------

function Write-OK   ($msg) { Write-Host "[OK]   $msg" -ForegroundColor Green }
function Write-WARN ($msg) { Write-Host "[WARN] $msg" -ForegroundColor Yellow }
function Write-FAIL ($msg) { Write-Host "[FAIL] $msg" -ForegroundColor Red }
function Write-INFO ($msg) { Write-Host "[INFO] $msg" -ForegroundColor Cyan }

function Test-TcpPort {
    param(
        [string]$Host_,
        [int]$Port,
        [int]$TimeoutMs = 3000
    )
    try {
        $tcp = New-Object System.Net.Sockets.TcpClient
        $ar = $tcp.BeginConnect($Host_, $Port, $null, $null)
        $wait = $ar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)
        if ($wait -and $tcp.Connected) {
            $tcp.Close()
            return $true
        }
        $tcp.Close()
        return $false
    } catch {
        return $false
    }
}

function Test-HttpHealth {
    param(
        [string]$Url,
        [int]$TimeoutSec = 5
    )
    try {
        $resp = Invoke-WebRequest -Uri $Url -TimeoutSec $TimeoutSec -UseBasicParsing
        return ($resp.StatusCode -eq 200)
    } catch {
        return $false
    }
}

# ---------- 基础设施探测方式分类 ----------
# TCP 探测: MySQL, Redis, RabbitMQ(AMQP 端口)
# HTTP 探测: RabbitMQ(Management API), MinIO(Health), Nacos(API)

$httpHealthPaths = @{
    "rabbitmq-management" = "/api/overview"
    "minio"               = "/minio/health/live"
    "nacos"               = "/nacos/v1/console/health"
}

# ---------- 加载输入 ----------

Write-INFO "加载基础设施配置: $InfraJsonFile"

if (-not (Test-Path $InfraJsonFile)) {
    Write-FAIL "文件不存在: $InfraJsonFile"
    exit 1
}

$infraJson = Get-Content $InfraJsonFile -Raw | ConvertFrom-Json

# ---------- 逐个测试 ----------

$results = @()

foreach ($component in $infraJson) {
    $name = $component.name
    $host_ = $component.host
    $port = $component.port
    $type = $component.type  # mysql, redis, rabbitmq, minio, nacos, etc.
    $phase = "mvp"
    if ($component.phase) { $phase = $component.phase }

    Write-INFO "测试 $name ($host_`:$port)..."

    $reachable = $false
    $method = "tcp"
    $detail = ""

    switch -Wildcard ($type) {
        "mysql" {
            $reachable = Test-TcpPort -Host_ $host_ -Port $port
            $method = "tcp"
        }
        "redis" {
            $reachable = Test-TcpPort -Host_ $host_ -Port $port
            $method = "tcp"
        }
        "rabbitmq" {
            # 先测 AMQP 端口（TCP）
            $reachable = Test-TcpPort -Host_ $host_ -Port $port
            $method = "tcp"
            # 如果有 management 端口，额外测 HTTP
            if ($component.managementPort) {
                $mgmtUrl = "http://${host_}:$($component.managementPort)$($httpHealthPaths['rabbitmq-management'])"
                $httpOk = Test-HttpHealth -Url $mgmtUrl
                $detail = "management=$httpOk"
            }
        }
        "minio" {
            # MinIO 用 HTTP 健康检查
            $url = "http://${host_}:${port}$($httpHealthPaths['minio'])"
            $reachable = Test-HttpHealth -Url $url
            $method = "http"
            if (-not $reachable) {
                # 回退 TCP
                $reachable = Test-TcpPort -Host_ $host_ -Port $port
                $method = "tcp-fallback"
            }
        }
        "nacos" {
            # Nacos 用 HTTP 健康检查
            $url = "http://${host_}:${port}$($httpHealthPaths['nacos'])"
            $reachable = Test-HttpHealth -Url $url
            $method = "http"
            if (-not $reachable) {
                $reachable = Test-TcpPort -Host_ $host_ -Port $port
                $method = "tcp-fallback"
            }
        }
        default {
            # 未知类型，默认 TCP
            $reachable = Test-TcpPort -Host_ $host_ -Port $port
            $method = "tcp"
        }
    }

    if ($reachable) {
        Write-OK "$name ($host_`:$port) — 连通 [$method] $detail"
    } else {
        Write-FAIL "$name ($host_`:$port) — 不可达 [$method]"
    }

    $results += @{
        name      = $name
        type      = $type
        host      = $host_
        port      = $port
        phase     = $phase
        reachable = $reachable
        method    = $method
        detail    = $detail
        testedAt  = (Get-Date -Format "yyyy-MM-ddTHH:mm:ssZ")
    }
}

# ---------- 输出结果 ----------

$output = @{
    _meta = @{
        generatedAt = (Get-Date -Format "yyyy-MM-ddTHH:mm:ssZ")
        generatedBy = "detect-infra.ps1"
        inputFile   = $InfraJsonFile
    }
    infrastructure = $results
}

# ★ BOM-free UTF-8 输出
$json = $output | ConvertTo-Json -Depth 10
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText(
    (Join-Path (Get-Location) $OutputFile),
    $json,
    $utf8NoBom
)

# 统计
$okCount = ($results | Where-Object { $_.reachable }).Count
$failCount = ($results | Where-Object { -not $_.reachable }).Count
Write-INFO "连通性测试完成: $okCount 通过, $failCount 失败, 输出: $OutputFile"

if ($failCount -gt 0) {
    Write-WARN "有 $failCount 个基础设施不可达，Java 服务启动可能失败"
}
