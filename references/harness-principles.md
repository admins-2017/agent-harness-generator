# Harness 设计原则（harness-principles.md）

从 Anthropic "Building effective agents" 文章和实际项目经验中提炼的核心原则。

---

## 1. 任务原子性

**每个任务必须是一次 AI 编码会话可独立完成的原子单元。**

- 一个任务 = 一组紧密关联的文件变更
- 任务描述精确到类名、方法名、字段名、API 路径
- 不要将多个不相关的功能打包到一个任务中
- 不要将一个功能拆得太细导致上下文丢失

### 粒度判断标准

| 太粗 | 合适 | 太细 |
|------|------|------|
| "实现用户管理模块" | "实现 UserController CRUD: POST/GET/PUT/DELETE 四个端点" | "创建 UserController.java 文件" |
| "完成前端页面" | "实现项目列表页: 表格+搜索+新建弹窗+调用 projectApi" | "添加 el-table 组件" |

---

## 2. 依赖显式化

**任务间的依赖必须在 task.json 中显式声明，不依赖隐式顺序。**

- 使用 DAG（有向无环图）管理任务依赖
- 每个任务的 `dependencies` 字段列出所有前置任务 ID
- run-loop.ps1 的 `Get-NextTask` 函数检查所有依赖是否 `completed`
- 禁止循环依赖

### 依赖类型

| 类型 | 示例 |
|------|------|
| **编译依赖** | CRUD 任务依赖公共模块（CommonResult, BaseDO 等） |
| **数据依赖** | 业务逻辑依赖 DDL 迁移（表必须存在） |
| **API 依赖** | 前端页面依赖后端 API 实现 |
| **测试依赖** | 单元测试依赖被测代码实现 |

---

## 3. 验证驱动

**每个任务必须有可自动执行的验证命令，且验证必须真正测试功能。**

### v4 多阶段验证

```
阶段1: 快速门控（编译/构建/lint）— 秒级反馈
阶段2: 单元测试（Mock 测试）— 分钟级反馈
阶段3: 端到端测试（启动服务 + API/UI 测试）— 分钟级反馈
阶段4: 清理（停止所有服务）
```

### 验证失败处理

1. 不提交代码
2. 收集错误信息（最后 2000 字符）
3. 构建重试 prompt（含错误信息 + 原始任务）
4. 重试（最多 MaxRetries 次）
5. 仍失败 → 标记 `failed`，继续下一个任务

---

## 4. 环境自适应

**Harness 不硬编码任何环境信息，一切从 env.json 动态注入。**

- 工具路径：`{{tools.python.path}}`
- 基础设施地址：`{{infrastructure[name=MySQL].host}}`
- 服务端口：`{{serviceRegistry.java[name=ml-system].port}}`
- 编码设置：`{{encoding.needsUtf8Fix}}`

### 三层探测

1. **自动探测**：脚本检测工具路径、版本、连通性
2. **文档分析**：AI 从设计文档提取技术栈、服务列表、基础设施
3. **用户交互**：对缺失信息交互式提问

---

## 5. 幂等性

**init.ps1 必须可重复执行，不产生副作用。**

- 已存在的 venv 不重建
- 已安装的 node_modules 不重装
- 已初始化的 Git 仓库不重新 init
- 已配置的 Git 设置不覆盖

```powershell
# 幂等检查模式
if (-not (Test-Path "$svcDir\.venv")) {
    # 创建 venv
}
if (-not (Test-Path "$frontendDir\node_modules")) {
    # npm install
}
```

---

## 6. 可恢复性

**run-loop.ps1 必须支持从任意断点恢复。**

- `task.json` 实时更新状态（pending → in_progress → completed/failed）
- `-StartFrom` 参数支持从指定任务恢复
- 启动时自动检测并恢复 `in_progress` 的僵尸任务
- `progress.log` 记录完整执行历史

---

## 7. 可观测性

**执行过程必须有清晰的日志和状态输出。**

- 彩色控制台输出（OK=绿色, FAIL=红色, WARN=黄色, INFO=青色）
- `progress.log` 记录每个任务的开始/结束/结果
- AI 调用日志保存到 `logs/{engine}-{taskId}-attempt{n}.log`
- 服务启动日志保存到 `logs/{serviceName}.log`
- 最终统计：completed/failed/pending/skipped 计数

---

## 8. 安全边界

**生成的代码不应执行破坏性操作。**

- init.ps1 不删除已有文件
- run-loop.ps1 不修改基座框架代码
- Git 操作排除 task.json 和 progress.log（避免冲突）
- 服务停止使用 `taskkill /T /F`（杀进程树），不用 `Stop-Computer` 等系统级命令
- 数据库验证只读取，不执行 DROP/DELETE 等破坏性 SQL

---

## 9. 编码一致性

**所有生成的文件必须使用一致的编码和行尾。**

| 文件类型 | 编码 | 行尾 | BOM |
|---------|------|------|-----|
| .ps1 | UTF-8 | CRLF | 可选 |
| .json | UTF-8 | LF | 无 BOM |
| .md | UTF-8 | LF | 可选 |
| .py | UTF-8 | LF | 无 BOM |
| .java | UTF-8 | LF | 无 BOM |
| .vue/.ts | UTF-8 | LF | 无 BOM |

---

## 10. 渐进式复杂度

**任务排列从简单到复杂，确保 AI 代理能逐步建立上下文。**

```
Week 1-3: 骨架 → 公共模块 → 框架集成 → DDL
Week 4-6: CRUD API → 业务逻辑 → 单元测试 → 页面
Week 7+:  复杂业务 → 跨服务集成 → E2E 测试
```

早期任务的验证以编译/单元测试为主，后期任务逐步引入服务启动和全链路测试。
