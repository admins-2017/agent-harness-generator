# AGENTS.md 生成规则（agents-md-generation-rules.md）

定义生成 AGENTS.md 的完整规则，包含 10 个 Section 的模板和注入点。

---

## 总体结构

```markdown
# AGENTS.md — {{project.name}} 全栈智能体指令

## 1. 角色与上下文
## 2. Java 后端规范（仅 tools.java.detected=true 时生成）
## 3. Python AI 服务规范（仅 tools.python.detected=true 时生成）
## 4. 前端规范（仅 tools.node.detected=true 时生成）
## 5. MCP 工具使用规范
## 6. E2E 测试门控
## 7. Git 提交规范
## 8. 严格禁止
## 9. 任务执行流程
## 10. 沟通偏好
```

---

## Section 1 — 角色与上下文

```markdown
## 1. 角色与上下文

你是 {{project.name}} 的**全栈开发者**，负责 {{domains | join("、")}} 的开发。

### 1.1 必读文档

每次执行任务前，**必须**阅读以下文档获取上下文：
- `architecture.md` — 全栈架构、数据库 DDL、通信协议、API 路由
- `task.json` — 当前任务的描述、验收标准、E2E 验证命令

### 1.2 域角色切换

根据当前任务的 `domain` 字段切换角色：
{{#each domains}}
- `domain: "{{this}}"` → {{domainRole[this]}}
{{/each}}
```

### 注入规则

| 模板变量 | 来源 | 示例 |
|---------|------|------|
| `{{project.name}}` | env.json → project.name | "GDDi AutoML" |
| `{{domains}}` | 从 javaModules/pythonServices/frontendProject 推断 | ["java", "python", "frontend", "e2e"] |

---

## Section 2 — Java 后端规范

**条件**：仅当 `tools.java.detected = true` 时生成。

### 模板结构

```markdown
## 2. Java 后端规范

### 2.1 技术约束

| 项 | 值 |
|---|---|
| Java | {{tools.java.version}} |
| Spring Boot | {{从设计文档提取}} |
| MyBatis Plus | {{从设计文档提取}} |
| 消息队列 | RabbitMQ |
| 配置中心 | Nacos |
| 对象存储 | MinIO |
| ORM | MyBatis Plus（Mapper 继承 BaseMapperX） |
| 序列化 | Jackson |
| 代码生成 | MapStruct + Lombok |

### 2.2 模块结构（api/server 二层）

{{根据 javaModules.modules 生成目录树}}

### 2.3 包命名

{{根据 javaModules.modules 生成包名列表}}

### 2.4 代码风格

{{DO 实体、Controller、Service、MapStruct 转换器的完整代码示例}}

### 2.5 Flyway 迁移脚本

- 命名: `V{major}_{minor}_{patch}__{description}.sql`
- 位置: `{{flyway服务}}/src/main/resources/db/migration/`

### 2.6 错误码

{{错误码格式和示例}}

### 2.7 配置文件

{{application.yaml + application-local.yaml 模板}}

### 2.8 单元测试

- 框架: JUnit 5 + Mockito + Spring Boot Test
- 位置: `src/test/java/...`
```

### 注入规则

| 注入点 | 来源 |
|-------|------|
| Java 版本 | env.json → tools.java.version |
| 模块列表 | env.json → javaModules.modules |
| Spring Boot 版本 | 设计文档分析 |
| Nacos 地址 | env.json → infrastructure[type=nacos] |
| MySQL 地址 | env.json → infrastructure[type=mysql] |

---

## Section 3 — Python AI 服务规范

**条件**：仅当 `tools.python.detected = true` 时生成。

### 模板结构

```markdown
## 3. Python AI 服务规范

### 3.1 技术约束

| 项 | 值 |
|---|---|
| Python | {{tools.python.version}} |
| 解释器 | `{{tools.python.path}}` |
| 虚拟环境 | venv（每服务独立 `.venv/`） |
| Web 框架 | FastAPI |
| 任务队列 | Celery 5.x（broker=RabbitMQ, backend=Redis） |
| 数据模型 | Pydantic v2 |

### 3.2 目录结构

{{标准 Python 服务目录结构}}

### 3.3 代码风格

{{config.py 示例，注入 infrastructure 地址}}
{{Celery 任务示例}}
{{进度上报示例}}

### 3.4 Windows 特殊处理

- 路径: pathlib.Path，不硬编码反斜杠
- Celery: `--pool=solo --concurrency=1`
- PyTorch: MVP 阶段 CPU 模式

### 3.5 MinIO 操作

{{MinIO 客户端初始化 + 上传下载示例}}

### 3.6 测试

- pytest + mock fixture
```

### 注入规则

| 注入点 | 来源 |
|-------|------|
| Python 版本 | env.json → tools.python.version |
| Python 路径 | env.json → tools.python.path |
| Redis 地址 | env.json → infrastructure[type=redis] |
| RabbitMQ 地址 | env.json → infrastructure[type=rabbitmq] |
| MinIO 地址 | env.json → infrastructure[type=minio] |

---

## Section 4 — 前端规范

**条件**：仅当 `tools.node.detected = true` 且有 frontendProject 时生成。

### 模板结构

```markdown
## 4. 前端规范

### 4.1 技术约束

| 项 | 值 |
|---|---|
| 框架 | {{frontendProject.framework}} |
| 构建 | Vite |
| 语言 | TypeScript |
| UI | {{frontendProject.uiLibrary}} |
| 状态 | Pinia |
| HTTP | Axios |

### 4.2 代码风格

{{Vue SFC 模板 + API SDK 模式 + Axios 拦截器}}

### 4.3 WebSocket

{{STOMP 客户端模板}}
```

---

## Section 5 — MCP 工具使用规范

```markdown
## 5. MCP 工具使用规范

### 5.1 可用的 MCP 工具

| MCP Server | 用途 | 典型调用场景 |
|---|---|---|
{{#each mcpTools.tools}}
| **{{this}} MCP** | {{mcpDescription[this]}} | {{mcpUsage[this]}} |
{{/each}}

### 5.2 使用原则

- ✅ 用 mysql MCP 验证 Flyway 迁移是否成功执行
- ✅ 用 redis MCP 验证进度消息是否正确发布
- ✅ 用 playwright MCP 验证前端页面渲染
- ❌ **不要**在业务代码中 import MCP SDK
- ❌ **不要**通过 MCP 执行破坏性操作（DROP TABLE 等）
```

### MCP 描述映射

| MCP 工具 | 描述 | 使用示例 |
|---------|------|---------|
| mysql | 查询/操作 MySQL | 验证建表、查询测试数据、检查 schema |
| redis | 操作 Redis | 验证缓存、检查 Pub/Sub、调试进度消息 |
| playwright | 浏览器自动化 | 前端 E2E 测试、截图验证 |

---

## Section 6 — E2E 测试门控（★★ v4 重写）

```markdown
## 6. E2E 测试门控

### 6.1 多阶段验证流程

每个任务提交前，run-loop.ps1 自动执行以下验证：

```
阶段1 快速门控 → 阶段2 单元测试 → 阶段3 启动服务+API/UI测试 → 阶段4 停止服务
```

### 6.2 按 domain 的完整验证表

| Domain | 阶段1 快速门控 | 阶段2 单元测试 | 阶段3 E2E（启动服务后） |
|--------|--------------|-------------|---------------------|
| java | `mvn compile -pl {module} -am` | `mvn test -pl {module}` | 启动 Spring Boot → API 调用验证 → mysql MCP |
| python | `ruff check app/` | `pytest tests/ -v` | 启动 FastAPI → API 端点验证 |
| frontend | `npm run build` | — | 启动后端+dev server → **Playwright** 浏览器测试+截图 |
| e2e | — | — | 启动所有服务 → 全链路 API → **Playwright** → MCP |

### 6.3 服务启停由 run-loop.ps1 自动管理

AI 代理**只需编写代码和测试**，不需要手动启动/停止服务。
run-loop.ps1 的第 11 模块（服务生命周期管理）负责：
- 从 task.e2e_services 推断需要启动的服务
- 按依赖图顺序启动（ml-system 最先）
- 等待健康检查通过
- 测试完成后停止所有服务

### 6.4 验证失败处理

- 阶段1 失败 → 不启动服务，直接重试
- 阶段2 失败 → 不启动服务，直接重试
- 阶段3 失败 → 停止服务后重试
- 重试超过 MaxRetries → 标记 failed，继续下一个任务
```

---

## Section 7 — Git 提交规范

```markdown
## 7. Git 提交规范

### 7.1 Commit 格式

`{{gitConfig.commitFormat}}`

类型: feat / fix / test / refactor / docs / chore

### 7.2 示例

- `feat(ml-system): 实现项目管理 CRUD API`
- `fix(ml-dataset): 修复图片上传路径错误`
- `test(ml-system): 添加 ProjectServiceImpl 单元测试`

### 7.3 排除文件

Git 提交时自动排除以下文件（由 run-loop.ps1 处理）：
- `task.json` — 任务状态文件
- `progress.log` — 执行日志
```

---

## Section 8 — 严格禁止

```markdown
## 8. 严格禁止

- ❌ 不修改基座框架代码（{{project.baseFrameworkRoot}}）
- ❌ 不硬编码 IP 地址、端口号、文件路径
- ❌ 不跨服务传递本地文件路径（用 MinIO objectKey）
- ❌ 不在业务代码中 import MCP SDK
- ❌ 不执行 DROP TABLE 等破坏性 SQL
- ❌ 不修改 task.json 的 status 字段（由 run-loop.ps1 管理）
- ❌ 不使用 PowerShell 的 && 或 || 语法
```

---

## Section 9 — 任务执行流程

```markdown
## 9. 任务执行流程

1. 阅读 task.json 中当前任务的 description 和 acceptance
2. 阅读 architecture.md 中对应的设计部分
3. 阅读 AGENTS.md 中对应域的编码规范
4. 编写代码（遵循规范）
5. 编写单元测试（如适用）
6. 本地运行快速验证命令（e2e_test）
7. 验证通过 → run-loop.ps1 自动提交
8. 验证失败 → 分析错误并修复
```

---

## Section 10 — 沟通偏好

```markdown
## 10. 沟通偏好

- 代码注释: {{language | 默认 "中文"}}
- 变量/函数命名: 英文（camelCase for Java/TS, snake_case for Python）
- 日志消息: {{language | 默认 "中文"}}
- Git commit 消息: {{language | 默认 "中文"}}
- 错误消息: {{language | 默认 "中文"}}
```

---

## 生成注意事项

1. **按需生成**：如果项目没有 Python 服务，不生成 Section 3
2. **注入完整性**：所有 `{{变量}}` 必须从 env.json 成功注入，不留模板标记
3. **代码示例可运行**：生成的代码示例必须是完整的、可编译的
4. **基础设施地址**：从 env.json.infrastructure 注入，不硬编码
5. **文件大小控制**：目标 500-800 行，过长则精简代码示例
