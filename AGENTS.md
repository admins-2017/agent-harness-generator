# AGENTS.md — Agent Harness Generator 开发指令

> 本文件让 Codex CLI 也能理解此仓库。

## 角色

你是 Agent Harness Generator 的开发者。这是一个 Claude Code Skill，用于自动探测开发环境 + 分析设计文档 → 生成完整的 Long-Running Agent Harness。

## 核心流程

当用户提供设计文档时：

1. 执行 `scripts/detect-tools.ps1` 探测用户本机环境
2. AI 分析设计文档，提取技术栈、服务列表、基础设施地址、服务注册表
3. 执行 `scripts/detect-infra.ps1` 测试基础设施连通性
4. 合并结果 + 用户交互补充 → 输出 `env.json`
5. 按照 `SKILL.md` 和 `references/` 中的规则生成 Harness 文件：
   - `AGENTS.md`（目标项目的编码规范）
   - `task.json`（细粒度任务 DAG + 多阶段 E2E 验证）
   - `init.ps1`（环境初始化）
   - `run-loop.ps1`（任务调度 + 服务生命周期管理）

## 关键规则

### 文件编码
- **`.ps1` 脚本必须 UTF-8 WITH BOM**（PS 5.1 无 BOM 时用 GBK 解析，中文字节被误读导致解析崩溃）
- 所有 `.json` 文件必须 BOM-free UTF-8
- PowerShell 脚本必须以 UTF-8 三行咒语开头（`[Console]::OutputEncoding` 等）
- 详见 `references/powershell-compat.md`

### 服务生命周期（v4）
- 每个任务验证时真正启动服务做端到端测试
- 服务注册表从 `env.json.serviceRegistry` 动态加载
- `Start-Process -PassThru -WindowStyle Hidden` 启动后台进程
- `taskkill /PID /T /F` + 端口兜底停止
- 详见 `references/service-lifecycle.md`

### 测试策略
- 阶段1: 快速门控（编译/构建/lint）
- 阶段2: 服务启动 + API/UI 端到端测试
- 前端使用 Playwright 浏览器测试
- 详见 `references/run-loop-generation-rules.md` 模块 3 和 11

### Reference 文件
- `references/env-detection-rules.md` — 环境探测规则 + env.json Schema
- `references/agents-md-generation-rules.md` — AGENTS.md 10 Section 模板
- `references/task-json-generation-rules.md` — task.json 字段定义 + 8 层分解法
- `references/init-ps1-generation-rules.md` — init.ps1 9 Phase 模板
- `references/run-loop-generation-rules.md` — run-loop.ps1 11 模块模板
- `references/service-lifecycle.md` — 服务启停/健康检查/进程管理
- `references/powershell-compat.md` — PS 5.1 兼容性 + 中文编码
- `references/prompt-engineering.md` — AI prompt 模板
- `references/claude-code-invocation.md` — 双引擎调用规范
- `references/harness-principles.md` — 设计原则

## 开发规范

- Python: 3.12+, 类型注解必须, ruff lint
- PowerShell: 5.1 兼容, UTF-8 三行咒语, BOM-free JSON
- 测试: pytest (Python), Pester (PowerShell, 未来)
