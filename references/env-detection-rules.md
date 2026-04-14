# 环境探测规则（env-detection-rules.md）

本文件定义 Phase 0 环境探测的完整规则，包括三层探测策略、env.json 完整结构、各工具探测命令。

---

## 1. 三层探测策略

| 层级 | 来源 | 字段标注 `_source` | 示例 |
|------|------|-------------------|------|
| **自动探测** | `detect-tools.ps1` / `detect-infra.ps1` | `"auto"` | Java 路径、Python 版本、端口连通性 |
| **文档分析** | AI 分析设计文档提取 | `"doc"` | 服务列表、端口分配、数据库表、技术栈 |
| **用户交互** | 交互式提问补充 | `"user"` | AI 引擎选择、模型版本、基座框架路径 |

### 探测顺序

```
Phase 0a: detect-tools.ps1 → tools.json（OS + 工具 + 编码 + 镜像源）
Phase 0b: AI 分析设计文档 → doc-analysis.json（技术栈 + 服务 + 基础设施 + 服务注册表）
Phase 0c: detect-infra.ps1 → infra-result.json（连通性测试结果）
Phase 0d: 合并 + 用户交互 → env.json（完整环境快照）
```

---

## 2. env.json 完整结构

```json
{
  "_meta": {
    "generatedAt": "2025-01-01T00:00:00Z",
    "generatedBy": "agent-harness-generator v4",
    "version": "4.0",
    "mvpScope": "windows-only"
  },

  "os": {
    "_source": "auto",
    "type": "windows",
    "version": "Microsoft Windows NT 10.0.22631.0",
    "arch": "x64",
    "psVersion": "5.1.22621.4391"
  },

  "tools": {
    "_source": "auto",
    "java":   { "detected": true, "path": "...", "version": "17.0.x" },
    "javac":  { "detected": true, "path": "...", "version": "17.0.x" },
    "maven":  { "detected": true, "path": "...", "version": "3.9.x" },
    "python": { "detected": true, "path": "...", "version": "3.12.x" },
    "node":   { "detected": true, "path": "...", "version": "20.x.x" },
    "npm":    { "detected": true, "path": "...", "version": "10.x.x" },
    "git":    { "detected": true, "path": "...", "version": "2.x.x" },
    "cuda":   { "detected": false, "path": null, "version": null },
    "ffmpeg": { "detected": false, "path": null, "version": null }
  },

  "encoding": {
    "_source": "auto",
    "consoleCodePage": 936,
    "chcpCodePage": 936,
    "mavenOpts": null,
    "mavenHasUtf8": false,
    "pythonIoEncoding": null,
    "needsUtf8Fix": true
  },

  "mirrors": {
    "_source": "auto",
    "pip": {
      "needsMirror": false,
      "suggested": null,
      "currentIndex": null
    },
    "npm": {
      "currentRegistry": "https://registry.npmjs.org/",
      "needsMirror": false,
      "suggested": null
    },
    "maven": {
      "settingsXml": "C:\\Users\\xxx\\.m2\\settings.xml",
      "hasAliyunMirror": true
    }
  },

  "project": {
    "_source": "doc + user",
    "name": "项目名称",
    "root": "D:\\path\\to\\project",
    "baseFrameworkRoot": "D:\\path\\to\\base-framework",
    "description": "项目简述"
  },

  "javaModules": {
    "_source": "doc",
    "parentPom": "pom.xml",
    "modules": [
      { "name": "ml-common", "type": "library" },
      { "name": "ml-framework", "type": "library" },
      { "name": "ml-system", "type": "service", "hasApiServer": true },
      { "name": "ml-gateway", "type": "gateway", "hasApiServer": false }
    ]
  },

  "pythonServices": {
    "_source": "doc",
    "interpreter": "{{tools.python.path}}",
    "services": [
      {
        "name": "ml-train",
        "deps": ["fastapi", "uvicorn", "celery", "redis", "minio", "pydantic-settings"],
        "extraPkgs": ["torch --index-url https://download.pytorch.org/whl/cpu", "ultralytics"]
      }
    ],
    "devTools": ["pytest", "ruff"]
  },

  "frontendProject": {
    "_source": "doc",
    "name": "ml-admin",
    "packageJson": "ml-admin/package.json",
    "framework": "vue3",
    "uiLibrary": "element-plus"
  },

  "infrastructure": [
    {
      "_source": "doc + auto",
      "name": "MySQL",
      "type": "mysql",
      "host": "8.146.233.212",
      "port": 3306,
      "phase": "mvp",
      "reachable": true,
      "database": "amp-pro",
      "username": "root"
    },
    {
      "_source": "doc + auto",
      "name": "Redis",
      "type": "redis",
      "host": "8.146.233.212",
      "port": 6379,
      "phase": "mvp",
      "reachable": true
    },
    {
      "_source": "doc + auto",
      "name": "RabbitMQ",
      "type": "rabbitmq",
      "host": "49.232.209.209",
      "port": 10003,
      "managementPort": 10004,
      "phase": "mvp",
      "reachable": true
    },
    {
      "_source": "doc + auto",
      "name": "MinIO",
      "type": "minio",
      "host": "49.232.209.209",
      "port": 10005,
      "phase": "mvp",
      "reachable": true,
      "bucket": "ml-platform"
    },
    {
      "_source": "doc + auto",
      "name": "Nacos",
      "type": "nacos",
      "host": "8.146.233.212",
      "port": 8848,
      "phase": "mvp",
      "reachable": true,
      "namespace": "ytzy-admin"
    }
  ],

  "gitConfig": {
    "_source": "auto + doc",
    "commitFormat": "feat({service}): {title}",
    "crlf": "input",
    "quotepath": false,
    "i18nCommitEncoding": "utf-8"
  },

  "mcpTools": {
    "_source": "doc",
    "tools": ["mysql", "redis", "playwright"]
  },

  "serviceRegistry": {
    "_source": "doc",
    "java": [
      { "name": "ml-system",  "port": 48080, "module": "ml-system/ml-system-server",   "healthPath": "/actuator/health", "startupTimeout": 120 },
      { "name": "ml-task",    "port": 48081, "module": "ml-task/ml-task-server",       "healthPath": "/actuator/health", "startupTimeout": 90 },
      { "name": "ml-dataset", "port": 48082, "module": "ml-dataset/ml-dataset-server", "healthPath": "/actuator/health", "startupTimeout": 90 },
      { "name": "ml-model",   "port": 48083, "module": "ml-model/ml-model-server",     "healthPath": "/actuator/health", "startupTimeout": 90 },
      { "name": "ml-deploy",  "port": 48084, "module": "ml-deploy/ml-deploy-server",   "healthPath": "/actuator/health", "startupTimeout": 90 },
      { "name": "ml-gateway", "port": 48085, "module": "ml-gateway",                    "healthPath": "/actuator/health", "startupTimeout": 60 }
    ],
    "python": [
      { "name": "ml-train",          "port": 8001, "healthPath": "/health", "startupTimeout": 15 },
      { "name": "ml-inference",       "port": 8002, "healthPath": "/health", "startupTimeout": 15 },
      { "name": "ml-multimodal",      "port": 8003, "healthPath": "/health", "startupTimeout": 15 },
      { "name": "ml-model-convert",   "port": 8005, "healthPath": "/health", "startupTimeout": 15 },
      { "name": "ml-data-quality",    "port": 8006, "healthPath": "/health", "startupTimeout": 15 }
    ],
    "frontend": [
      { "name": "ml-admin", "port": 5173, "healthPath": "/", "startupTimeout": 30 }
    ]
  },

  "serviceDependencyGraph": {
    "_source": "doc",
    "ml-system": [],
    "ml-task": ["ml-system"],
    "ml-dataset": ["ml-system"],
    "ml-model": ["ml-system"],
    "ml-deploy": ["ml-system"],
    "ml-gateway": ["ml-system"],
    "ml-train": [],
    "ml-inference": [],
    "ml-multimodal": [],
    "ml-model-convert": [],
    "ml-data-quality": [],
    "ml-admin": ["ml-gateway", "ml-system"]
  },

  "testing": {
    "_source": "doc + auto",
    "playwright": { "installed": false, "browser": "chromium" },
    "healthCheckInterval": 5,
    "processManagement": "Start-Process -PassThru -WindowStyle Hidden"
  },

  "aiEngine": {
    "_source": "user",
    "codex": {
      "cmd": "codex.cmd",
      "execArgs": "exec -C {projectRoot} -s danger-full-access --model {model} --level {level} --ephemeral -",
      "defaultModel": "gpt-5.4",
      "defaultLevel": "xhigh",
      "promptVia": "stdin-pipe",
      "bomFreeUtf8": true,
      "rateLimitCodes": [409, 503, 429],
      "rateLimitWaitSec": 30
    },
    "claude": {
      "cmd": "claude",
      "execArgs": "code --dangerously-skip-permissions -p {promptFile}",
      "allowedTools": ["Edit", "Read", "Bash", "Write", "MultiEdit", "Glob", "Grep", "LS"],
      "outputFormat": "json"
    }
  }
}
```

---

## 3. 各工具探测命令（Windows）

| 工具 | 探测命令 | 版本提取 |
|------|---------|---------|
| Java | `Get-Command java` → `java -version 2>&1` | 正则 `(\d+\.\d+[\.\d]*)` |
| Maven | `Get-Command mvn` → `mvn --version` | 正则 `Apache Maven (\d+\.\d+[\.\d]*)` |
| Python | `Get-Command python` → `python --version` | 正则 `Python (\d+\.\d+[\.\d]*)` |
| Node | `Get-Command node` → `node --version` | 正则 `v?(\d+\.\d+[\.\d]*)` |
| npm | `Get-Command npm` → `npm --version` | 直接取输出 |
| Git | `Get-Command git` → `git --version` | 正则 `git version (\d+\.\d+[\.\d]*)` |
| CUDA | `Get-Command nvcc` → `nvcc --version` | 正则 `release (\d+\.\d+)` |
| FFmpeg | `Get-Command ffmpeg` → `ffmpeg -version` | 正则 `ffmpeg version (\d+\.\d+[\.\d]*)` |

### 注意事项

- `java -version` 输出到 **stderr**，需 `2>&1` 捕获
- 探测时临时 `$ErrorActionPreference = "Continue"` 防止 stderr 终止脚本
- Python 可能有多个安装（py launcher、conda），优先取 `Get-Command python` 的结果
- 用户可通过 `env-questions.md` 交互指定特定 Python 解释器路径

---

## 4. 基础设施探测方式分类

| 组件 | 探测方式 | 端点 | 备注 |
|------|---------|------|------|
| MySQL | TCP 端口 | `{host}:{port}` | 只测连通性，不测认证 |
| Redis | TCP 端口 | `{host}:{port}` | 只测连通性 |
| RabbitMQ | TCP + HTTP | AMQP `{host}:{port}` + Management `{host}:{mgmtPort}/api/overview` | 双重检测 |
| MinIO | HTTP 健康 | `http://{host}:{port}/minio/health/live` | HTTP 优先，回退 TCP |
| Nacos | HTTP 健康 | `http://{host}:{port}/nacos/v1/console/health` | HTTP 优先，回退 TCP |

---

## 5. 设计文档分析提取规则

AI（Claude/Codex）在 Phase 0b 分析设计文档时，必须提取以下信息：

### 必须提取

| 信息 | 提取来源 | 输出到 env.json 字段 |
|------|---------|---------------------|
| 项目名称 | 文档标题/概述 | `project.name` |
| Java 模块列表 | Maven POM 或架构图 | `javaModules.modules[]` |
| Python 服务列表 | 服务架构描述 | `pythonServices.services[]` |
| 前端项目名 | 前端技术栈描述 | `frontendProject.name` |
| 基础设施地址 | 配置/部署文档 | `infrastructure[]` |
| 服务端口分配 | 服务设计/配置 | `serviceRegistry` |
| 服务间依赖 | 架构图/通信协议 | `serviceDependencyGraph` |
| MCP 工具 | 工具使用描述 | `mcpTools.tools[]` |

### 可选提取

| 信息 | 提取来源 | 默认值 |
|------|---------|-------|
| 数据库名 | DDL 脚本 | `"app"` |
| MinIO bucket | 存储设计 | `"default"` |
| Git commit 格式 | 开发规范 | `"feat({service}): {title}"` |
| 编码语言 | 注释/变量风格 | `"zh-CN"` |

---

## 6. `_source` 标注规则

每个 env.json 的顶层字段都必须有 `_source` 标注，表明数据来源：

| `_source` 值 | 含义 |
|--------------|------|
| `"auto"` | 由脚本自动探测 |
| `"doc"` | 从设计文档分析提取 |
| `"user"` | 用户交互输入 |
| `"auto + doc"` | 脚本探测 + 文档补充 |
| `"doc + user"` | 文档提取 + 用户确认/修改 |
| `"doc + auto"` | 文档中的地址 + 脚本验证连通性 |
