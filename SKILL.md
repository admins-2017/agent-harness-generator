---
name: agent-harness-generator
description: >
  This skill should be used when the user asks to "generate harness",
  "create agent harness", "generate AGENTS.md", "generate task.json",
  "create init script", "create run loop", "scaffold long-running agent",
  "生成 harness", "生成自动化脚本", "初始化自动编码环境",
  or provides a design/architecture document and wants to set up
  an automated coding pipeline.
---

# Agent Harness Generator Skill

自动探测开发环境 + 分析设计文档 → 生成完整的 Long-Running Agent Harness。

**MVP 范围**：仅 Windows（PowerShell 5.1）。

## 生成产物

| 文件 | 作用 |
|------|------|
| `AGENTS.md` | AI 代理编码规范（10 个 Section） |
| `task.json` | 细粒度任务 DAG + 多阶段 E2E 验证字段 |
| `init.ps1` | 环境初始化脚本（9 Phase） |
| `run-loop.ps1` | 任务调度 + AI 引擎 + 服务生命周期管理（11 模块） |
| `env.json` | 环境快照（工具 + 基础设施 + 服务注册表） |

## 全局约束（生成所有文件前必须遵守）

### 文件编码规则（PS 5.1 已知 Bug，参考 Microsoft Q&A #3850223）

| 文件类型 | 编码 | 原因 |
|---------|------|------|
| **`.ps1` 脚本** | **UTF-8 WITH BOM** (`0xEF 0xBB 0xBF`) | PS 5.1 无 BOM 时用 GBK 解析，中文字节被误读导致解析崩溃 |
| **`.json` 文件** | UTF-8 **无 BOM** | JSON RFC 8259 禁止 BOM |
| **`.md` 文件** | UTF-8（BOM 可选） | 多数工具兼容 |

生成 `.ps1` 文件的写入代码：

```powershell
$utf8Bom = New-Object System.Text.UTF8Encoding($true)
[System.IO.File]::WriteAllText($path, $content, $utf8Bom)
```

### PS 5.1 语法限制

生成的所有 `.ps1` 脚本必须遵守 `references/powershell-compat.md` 中的全部规则，特别是：
- 不使用 `&&` / `||`
- 不使用 `$var = if () {} else {}`（PS 7+ 赋值表达式）
- `} else {` 和 `} catch {` 必须与前一个 `}` 在同一行
- 详见 `references/powershell-compat.md`

---

## 执行流程

### Phase 0a — 本机工具探测

执行 `scripts/detect-tools.ps1`，自动探测：
- OS 版本、架构、PowerShell 版本
- Java/Python/Node/Git/Maven/CUDA/FFmpeg 路径和版本
- 编码环境（console code page、MAVEN_OPTS、PYTHONIOENCODING）
- 镜像源（pip/npm/Maven）

输出 `tools.json`。

### Phase 0b — 设计文档分析

读取用户提供的设计/架构文档，AI 提取：
- 技术栈清单（Java 版本、Spring Boot 版本、Python 框架、前端框架等）
- 服务列表（名称 + 端口 + 职责）→ 填充 `serviceRegistry`
- 服务间依赖关系 → 填充 `serviceDependencyGraph`
- 数据库表结构、通信协议、API 路由
- 基础设施地址（MySQL/Redis/RabbitMQ/MinIO/Nacos 等）
- MVP 范围和禁令

输出 `doc-analysis.json`。

### Phase 0c — 基础设施连通性测试

从 Phase 0b 的分析结果中提取 `infrastructure[]` 数组，写入临时 JSON 文件，然后执行：

```powershell
scripts/detect-infra.ps1 -InfraJsonFile <临时JSON> -OutputFile infra-result.json
```

测试内容：
- MySQL/Redis: TCP 端口测试
- RabbitMQ: TCP + Management HTTP API
- MinIO: HTTP 健康检查 `/minio/health/live`
- Nacos: HTTP 健康检查 `/nacos/v1/console/health`

输出 `infra-result.json`。

### Phase 0d — 合并 + 用户交互

1. 合并 `tools.json` + `doc-analysis.json` + `infra-result.json`
2. 对缺失信息交互提问（加载 `templates/env-questions.md`）
3. 确认服务注册表端口分配和依赖关系
4. 输出完整 `env.json`

### Phase 1 — 生成 AGENTS.md

加载 `references/agents-md-generation-rules.md`，生成包含 10 个 Section 的编码规范：

1. **角色与上下文** — 必读文档、域切换规则
2. **Java 后端规范** — 技术约束、模块结构、代码风格、Flyway、错误码
3. **Python AI 服务规范** — FastAPI、Celery、Pydantic v2、MinIO 操作
4. **前端规范** — Vue 3 Composition API、Element Plus、Konva.js
5. **MCP 工具使用规范** — mysql/redis/playwright MCP
6. **E2E 测试门控** — ★ 多阶段验证（编译→单元测试→启动服务→API/UI 测试→停止）
7. **Git 提交规范** — commit 格式、排除文件
8. **严格禁止** — 不修改基座、不硬编码地址
9. **任务执行流程** — 8 步流程
10. **沟通偏好** — 语言、命名风格

从 `env.json` 注入：Python 路径、Java 版本、基础设施地址等。

### Phase 2 — 生成 task.json

加载 `references/task-json-generation-rules.md`，按 8 层分解法拆分任务：

L1(骨架) → L2(公共) → L3(框架集成) → L4(DDL) → L5(服务骨架) → L6(CRUD) → L7(业务) → L8(测试)

每个任务包含：
- `e2e_test`: 快速门控命令（编译/构建/lint）
- `e2e_services`: 需启动的服务列表（从 serviceDependencyGraph 推断）
- `e2e_api_test`: API 端到端测试命令
- `e2e_playwright`: Playwright 浏览器测试命令（仅 frontend/e2e）
- `e2e_db_verify`: 数据库验证 SQL（可选）

### Phase 3 — 生成 init.ps1

加载 `references/init-ps1-generation-rules.md` + `references/powershell-compat.md`，生成 9 Phase 初始化脚本：

> ❗ 生成的 init.ps1 必须以 **UTF-8 WITH BOM** 编码写入，否则 PS 5.1 无法解析中文。

- **Phase A** — 工具版本验证 + 编码环境变量设置
- **Phase B** — Java 模块结构验证
- **Phase C** — Python venv 初始化（含镜像源处理）
- **Phase D** — 前端 npm install（含镜像源处理）
- **Phase D2** — ★ Playwright 安装（`npx playwright install chromium`）
- **Phase E** — 基础设施连接测试（失败则 EXIT 1）
- **Phase E2** — ★ 端口可用性检查（检查所有服务端口是否被占用）
- **Phase F** — Git 初始化 + 中文配置 + CRLF + .gitattributes
- **Phase G** — 环境摘要输出

### Phase 4 — 生成 run-loop.ps1

加载 `references/run-loop-generation-rules.md` + `references/service-lifecycle.md` + `references/powershell-compat.md`，生成 11 模块调度脚本：

> ❗ 生成的 run-loop.ps1 必须以 **UTF-8 WITH BOM** 编码写入，否则 PS 5.1 无法解析中文。

1. **CLI 参数** — StartFrom/DryRun/MaxRetries/MaxTasks/Model/Level/Engine
2. **辅助函数** — 彩色输出/日志/BOM-free 写入
3. **Run-Verify** — ★ 多阶段验证（快速门控→服务启动→API/UI 测试→停止）
4. **Codex 调用链** — stdin 管道 + Tee-Object + 限流检测
5. **Claude 调用链** — -p promptFile + allowedTools
6. **主循环** — DAG 依赖解析 + 僵尸恢复 + 安全阀
7. **Git 提交** — 排除 task.json/progress.log
8. **重试逻辑** — 错误截取 + 重试 prompt
9. **统计** — completed/failed/pending 计数
10. **限流保护** — 任务间隔 + API 429/503 等待
11. **★ 服务生命周期** — 注册表加载 + Start/Wait/Stop + 进程清理 + try/finally

### Phase 5 — 验证

- DAG 合法性校验（无环、依赖存在）
- e2e_services 引用校验（所有引用的服务都在 serviceRegistry 中）
- 文件完整性（BOM 检查、编码检查）
- 端口不冲突校验

## Reference 文件索引

| 文件 | 何时加载 | 内容 |
|------|---------|------|
| `references/env-detection-rules.md` | Phase 0 | 三层探测策略 + env.json Schema |
| `references/harness-principles.md` | 全程 | Anthropic 原则提炼 |
| `references/agents-md-generation-rules.md` | Phase 1 | AGENTS.md 10 Section 模板 |
| `references/task-json-generation-rules.md` | Phase 2 | task.json Schema + 8 层分解法 |
| `references/init-ps1-generation-rules.md` | Phase 3 | init.ps1 9 Phase 模板 |
| `references/run-loop-generation-rules.md` | Phase 4 | run-loop.ps1 11 模块模板 |
| `references/service-lifecycle.md` | Phase 4 | 服务启停/健康检查/进程管理 |
| `references/powershell-compat.md` | Phase 3-4 | PS 5.1 兼容性 + 中文编码 |
| `references/prompt-engineering.md` | Phase 4 | 首次/重试 prompt 模板 |
| `references/claude-code-invocation.md` | Phase 4 | Claude Code CLI 规范 |

## 增量更新策略

当用户已有 harness 文件时，支持增量更新：

| 文件 | 策略 |
|------|------|
| AGENTS.md | 可覆盖重生成 |
| task.json | 合并更新（保留 completed/failed 状态） |
| init.ps1 | 幂等设计（已存在的 venv 不重建） |
| run-loop.ps1 | 可覆盖重生成 |
| env.json | 合并更新（重新探测工具，保留已验证的连通性） |
