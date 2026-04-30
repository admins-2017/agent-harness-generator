# task.json 生成规则（task-json-generation-rules.md）

定义 task.json 的完整 Schema、任务拆分方法论、e2e 多阶段验证字段、增量合并规则。

---

## 1. 顶层 JSON 结构

```json
{
  "version": "4.0",
  "project": "{{project.name}}",
  "totalTasks": 109,
  "phases": [
    "week-1-3: 基础框架搭建",
    "week-4-6: 核心 CRUD 与数据管理",
    "week-7-10: 数据集与标注",
    "week-11-13: 训练与推理",
    "week-14-16: 模型管理与部署",
    "week-17-20: 高级功能与 E2E"
  ],
  "tasks": [...]
}
```

---

## 2. 任务字段定义

| 字段 | 类型 | 必填 | 说明 |
|------|------|------|------|
| `id` | string | ✅ | 格式 `W{week}-{D}{seq}`，D=J/P/F/E |
| `phase` | string | ✅ | 对应 phases 中的值 |
| `domain` | enum | ✅ | `java` / `python` / `frontend` / `e2e` |
| `title` | string | ✅ | 简明任务标题 |
| `description` | string | ✅ | 精确到类名/API路径/字段名的详细描述 |
| `dependencies` | string[] | ✅ | 前置任务 ID 列表（可为空数组） |
| `service` | string | ✅ | 所属服务名（root/ml-common/ml-system/...） |
| `acceptance` | string[] | ✅ | 验收标准列表 |
| `e2e_test` | string | ✅ | 快速门控命令（编译/构建/lint） |
| `e2e_services` | string[] | ✅ | ★ v4: 需启动的服务列表 |
| `e2e_api_test` | string\|null | ✅ | ★ v4: API 端到端测试命令 |
| `e2e_playwright` | string\|null | — | ★ v4: Playwright 浏览器测试（仅 frontend/e2e） |
| `e2e_db_verify` | string\|null | — | ★ v4: 数据库验证 SQL |
| `status` | enum | ✅ | `pending`/`in_progress`/`completed`/`failed`/`skipped` |

---

## 3. 任务 ID 命名规则

格式: `W{week}-{domain_letter}{sequence}`

| Domain | 字母 | 示例 |
|--------|------|------|
| java | J | W01-J01, W04-J03 |
| python | P | W11-P01 |
| frontend | F | W04-F01 |
| e2e | E | W17-E01 |

---

## 4. e2e 多阶段验证字段（★★ v4 核心）

### 4.1 字段说明

| 字段 | 作用 | run-loop 处理 |
|------|------|-------------|
| `e2e_test` | 快速门控（编译/构建/lint） | 阶段1：失败则不启动服务 |
| `e2e_services` | 需启动的服务列表 | 阶段2：显式列表为空则不启动；非空列表再按依赖图补全并拓扑排序启动 |
| `e2e_api_test` | API/HTTP 测试命令 | 阶段3a：服务健康后执行 |
| `e2e_playwright` | Playwright 浏览器测试 | 阶段3b：前端 dev server 就绪后执行 |
| `e2e_db_verify` | 数据库验证 SQL | 阶段3c：通过 mysql MCP 执行 |

### 4.2 各 domain 的填充规则

**Java 任务**:
```json
{
  "e2e_test": "mvn compile -pl ml-system/ml-system-server -am && mvn test -pl ml-system/ml-system-server",
  "e2e_services": ["ml-system"],
  "e2e_api_test": "Invoke-RestMethod -Uri 'http://localhost:48080/api/projects' -Method GET",
  "e2e_playwright": null,
  "e2e_db_verify": "SELECT COUNT(*) as cnt FROM ml_project"
}
```

**Python 任务**:
```json
{
  "e2e_test": "cd ml-train && .venv\\Scripts\\python -m pytest tests/ -v --tb=short",
  "e2e_services": ["ml-train"],
  "e2e_api_test": "Invoke-RestMethod -Uri 'http://localhost:8001/health' -Method GET",
  "e2e_playwright": null,
  "e2e_db_verify": null
}
```

**Frontend 任务**:
```json
{
  "e2e_test": "cd ml-admin && npm run build",
  "e2e_services": ["ml-gateway", "ml-system", "ml-admin"],
  "e2e_api_test": null,
  "e2e_playwright": "cd ml-admin && npx playwright test tests/e2e/projects.spec.ts --reporter=list",
  "e2e_db_verify": null
}
```

**E2E 集成任务**:
```json
{
  "e2e_test": "echo E2E integration",
  "e2e_services": ["ml-system", "ml-task", "ml-gateway", "ml-admin"],
  "e2e_api_test": "powershell -File tests/e2e/test_project_workflow.ps1",
  "e2e_playwright": "cd ml-admin && npx playwright test tests/e2e/full.spec.ts",
  "e2e_db_verify": null
}
```

### 4.3 早期任务的 e2e_services

早期骨架/公共模块任务（L1-L4）可能还无法启动服务，`e2e_services` 设为空数组：

```json
{
  "id": "W01-J01",
  "title": "创建 Maven 多模块项目骨架",
  "e2e_test": "mvn compile",
  "e2e_services": [],
  "e2e_api_test": null,
  "e2e_playwright": null
}
```

`e2e_services: []` 是强语义：run-loop 必须只执行 `e2e_test` 快速门控并直接结束验证，不能因为 `service` 字段或 `serviceDependencyGraph` 存在就自动启动后端、前端或其依赖。

从 L5（服务骨架）开始，e2e_services 有值：

```json
{
  "id": "W03-J01",
  "title": "ml-system 服务骨架",
  "e2e_test": "mvn compile -pl ml-system/ml-system-server -am",
  "e2e_services": ["ml-system"],
  "e2e_api_test": "Invoke-RestMethod -Uri 'http://localhost:48080/actuator/health' -Method GET"
}
```

---

## 5. 细粒度任务拆分规则（8 层分解法）

### 原则

每个任务必须是一次 AI 编码会话可完成的**原子单元**，描述中精确到类名、方法名、字段名、API 路径。

### Java 任务 8 层

| 层级 | 任务类型 | 粒度 | 示例 |
|------|---------|------|------|
| L1 | 项目骨架 | 1 任务 = 1 顶层模块初始化 | "创建 Maven 多模块项目骨架" |
| L2 | 公共模块 | 1 任务 = 1 公共组件(5-15类) | "实现 ml-common: CommonResult, ErrorCode, BaseDO..." |
| L3 | 框架集成 | 1 任务 = 1 中间件集成 | "MinioClient Bean + MinioService(6方法)" |
| L4 | DDL 迁移 | 1 任务 = 1 迁移脚本 | "V1_0_0 核心27张表" |
| L5 | 服务骨架 | 1 任务 = 1 服务 api+server 空壳 | "ml-system 骨架: DO/Mapper/Service/Controller 空壳" |
| L6 | CRUD API | 1 任务 = 1 领域对象完整 CRUD(3-6 API) | "项目管理 CRUD: POST+GET+PUT+DELETE" |
| L7 | 业务逻辑 | 1 任务 = 1 业务功能点(1-3 API) | "项目归档/恢复" |
| L8 | 单元测试 | 1 任务 = 1 Service 测试集 | "ProjectServiceImpl 测试" |

### Frontend 任务 4 层

| 层级 | 任务类型 | 粒度 | 示例 |
|------|---------|------|------|
| F1 | 项目初始化 | Vite 脚手架+依赖 | "npm create vite, 安装 element-plus..." |
| F2 | 基础框架 | 路由+状态+请求 | "router, pinia, axios 拦截器, STOMP" |
| F3 | 布局框架 | 布局+导航 | "MainLayout + Sidebar + Topbar" |
| F4 | 页面组件 | 1 页面 = 1 任务 | "项目列表页: 表格+搜索+新建弹窗" |

### Python 任务 3 层

| 层级 | 任务类型 | 粒度 | 示例 |
|------|---------|------|------|
| P1 | 项目骨架 | FastAPI app + config + utils | "ml-train 骨架" |
| P2 | 核心任务 | 1 Celery task 函数 | "训练执行任务: 7阶段流水线" |
| P3 | API 端点 | 1 组 FastAPI 端点 | "健康检查+任务状态+取消" |

### 依赖分析规则

```
L1(骨架) → L2(公共) → L3(框架集成) → L4(DDL) → L5(服务骨架)
                                                       ↓
                    L6(CRUD) → L7(业务逻辑) → L8(单元测试)
                        ↓
F1(前端骨架) → F2(基础框架) → F3(布局) → F4(页面)
                                              ↑
P1(Python骨架) → P2(核心任务) → P3(API)      │
                                              ↓
                              E1(跨域集成测试)
```

---

## 6. description 字段要求

必须包含：
- 具体的**类名**（如 `ProjectController`, `ProjectServiceImpl`）
- 具体的 **API 路径**（如 `POST /api/projects/{pid}/archive`）
- 具体的**字段名**和**校验规则**（如 "校验租户 ml_quota_usage project_count 配额"）
- 具体的**表名**和**关联关系**（如 "查询 ml_project_member 判定角色"）
- 涉及的**中间件操作**（如 "RabbitMQ 发送到 training.submit 队列"）

---

## 7. 环境感知规则

| 条件 | 处理 |
|------|------|
| `tools.cuda.detected=false` | 训练任务描述注明 "CPU 模式" |
| `infrastructure[name=X].phase="phase2"` | 生成占位任务，status=`skipped` |
| `tools.python.detected=false` | 不生成 Python 域任务 |
| `tools.node.detected=false` | 不生成 Frontend 域任务 |

---

## 8. 增量合并规则

当用户已有 task.json 时，执行增量合并而非全量覆盖：

```
新生成的 tasks[] + 旧文件的 tasks[]
→ 对于 id 相同的任务：
  - 旧 status=completed/failed → 保留旧记录不覆盖
  - 旧 status=pending/skipped → 用新描述覆盖
→ 新文件中有但旧文件中没有的 id → 追加为 pending
→ 旧文件中有但新文件中没有的 id → 保留（不删除已完成的任务）
```

---

## 9. 校验规则

生成后 validate-task-json.py 检查：

1. **DAG 无环**：拓扑排序不产生环
2. **依赖存在**：所有 dependencies 引用的 id 都存在
3. **id 唯一**：无重复 id
4. **e2e_services 有效**：所有引用的服务名都在 env.json.serviceRegistry 中
5. **端口不冲突**：同时启动的服务端口不重复
6. **状态有效**：status 只能是 5 种枚举值之一
7. **必填字段**：所有必填字段不为空
