[![License](https://img.shields.io/badge/License-Apache--2.0-blue.svg)](./LICENSE)

# Agent Harness Generator

> 自动探测开发环境 + 分析设计文档 → 生成完整的 Long-Running Agent Harness（AGENTS.md + task.json + init.ps1 + run-loop.ps1），兼容 Claude Code 和 OpenAI Codex CLI。

## MVP 范围

- **仅支持 Windows**（PowerShell 5.1）
- Linux/Mac 支持标记为 Phase 2

## 安装

### 作为 Claude Code Skill 安装

将本项目目录复制或符号链接到 Claude Code 的 skills 目录：

```powershell
# 方式一：符号链接（推荐，保持与 Git 仓库同步）
New-Item -ItemType SymbolicLink -Path "$env:USERPROFILE\.claude\skills\agent-harness-generator" -Target "D:\kang\work-app\project\agent-harness-generator"

# 方式二：直接复制
Copy-Item -Recurse .\agent-harness-generator "$env:USERPROFILE\.claude\skills\agent-harness-generator"
```

安装后重启 Claude Code，在任何会话中即可使用。

## 快速开始

### 在 Claude Code 中使用（推荐）

```
> 我有一份新项目的设计文档 @architecture.md，帮我生成 harness
```

Skill 会自动触发，按以下流程执行：

1. **Phase 0a** — 探测本机工具（Java/Python/Node/Git/Maven 路径和版本）
2. **Phase 0b** — 分析设计文档（提取技术栈、服务列表、基础设施地址、服务注册表）
3. **Phase 0c** — 测试基础设施连通性（TCP/HTTP 健康检查）
4. **Phase 0d** — 合并结果 + 交互补充缺失信息 → 输出 `env.json`
5. **Phase 1** — 生成 `AGENTS.md`（10 个 Section 编码规范）
6. **Phase 2** — 生成 `task.json`（细粒度任务 DAG + 多阶段 E2E 验证字段）
7. **Phase 3** — 生成 `init.ps1`（9 Phase 环境初始化 + Playwright 安装）
8. **Phase 4** — 生成 `run-loop.ps1`（11 模块 + 服务生命周期管理 + 多阶段 Run-Verify）
9. **Phase 5** — 验证生成文件的完整性和一致性

### 在 Codex CLI 中使用

```bash
codex exec -C . -s danger-full-access --model gpt-5.4 --level xhigh --ephemeral - <<< \
  "读取 AGENTS.md，按照 Skill 规则为 @architecture.md 生成 harness"
```

## 执行生成的脚本

```powershell
# ★ 必须加 -ExecutionPolicy Bypass
powershell -ExecutionPolicy Bypass -File init.ps1
powershell -ExecutionPolicy Bypass -File run-loop.ps1
```

## 核心特性

### 端到端测试（v4）

每个任务验证时真正启动服务做 API/UI 端到端测试，而非仅编译/构建检查：

| Domain | 测试流程 |
|--------|---------|
| **Java** | 编译 → 单元测试 → 启动 Spring Boot → API 调用验证 → mysql MCP → 停止 |
| **Frontend** | 构建 → 启动后端 + dev server → Playwright 浏览器测试 + 截图 → 停止 |
| **Python** | lint → 单元测试 → 启动 FastAPI → API 调用验证 → 停止 |
| **E2E** | 启动所有服务 → 全链路 API → Playwright → mysql/redis MCP → 停止 |

### 中文环境支持（v3）

- UTF-8 三行咒语（InputEncoding + OutputEncoding + $OutputEncoding）
- BOM-free 文件写入策略
- Git 中文配置（quotepath + i18n 编码）
- Maven/Python/npm 编码环境变量
- pip/npm/Maven 镜像源自动检测

### 环境自适应

- 自动探测工具路径和版本，不硬编码
- 从设计文档提取基础设施地址并测试连通性
- 服务注册表 + 依赖图动态生成

## 仓库结构

```
agent-harness-generator/           ← 整个目录即为 Skill，安装到 ~/.claude/skills/
├── README.md                              # 本文件
├── AGENTS.md                              # Codex CLI 兼容入口
├── SKILL.md                               # Claude Code Skill 入口
│
├── references/                            # 生成规则与模板
│   ├── harness-principles.md              # Anthropic 原则提炼
│   ├── env-detection-rules.md             # 环境探测规则
│   ├── agents-md-generation-rules.md      # AGENTS.md 生成规则
│   ├── task-json-generation-rules.md      # task.json 生成规则
│   ├── init-ps1-generation-rules.md       # init.ps1 生成规则
│   ├── run-loop-generation-rules.md       # run-loop.ps1 生成规则
│   ├── powershell-compat.md               # PS 5.1 兼容性 + 中文编码
│   ├── prompt-engineering.md              # prompt 模板
│   ├── claude-code-invocation.md          # Claude Code CLI 规范
│   └── service-lifecycle.md               # 服务启停/健康检查/进程管理
│
├── scripts/                               # 执行脚本
│   ├── detect-tools.ps1                   # Phase 0a: 本机工具探测
│   ├── detect-infra.ps1                   # Phase 0c: 基础设施连通性测试
│   ├── validate-task-json.py              # DAG 校验
│   └── validate-harness.ps1               # 完整性校验
│
├── examples/                              # 参考案例
│   ├── gddi-automl/                       # GDDi AutoML 项目示例
│   └── env-json-schema.json               # env.json 的 JSON Schema
│
└── templates/                             # 交互式提问模板
    └── env-questions.md                   # 补充提问清单
```

## 版本历史

- **v4** — 端到端测试完整版（服务生命周期管理 + Playwright + 多阶段 Run-Verify）
- **v3** — Windows 中文环境完整版（UTF-8 编码 + 镜像源 + Git 中文）
- **v2** — 环境探测 + 双引擎支持
- **v1** — 初始版本

## License

This project is licensed under the Apache License 2.0. See [LICENSE](./LICENSE) for details.
