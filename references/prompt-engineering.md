# Prompt 工程模板（prompt-engineering.md）

run-loop.ps1 中 AI 代理的首次执行 prompt 和重试 prompt 模板。

---

## 1. 首次执行 Prompt 模板

对标 GDDi AutoML 项目 `run-loop.ps1` 的 `Build-CodexPrompt` 函数（第 112-162 行）。

```
你是 {{project.name}} 的全栈开发者。

{{域特定上下文指令}}

## 当前任务
- **任务 ID**: {{task.id}}
- **域**: {{task.domain}}
- **标题**: {{task.title}}
- **服务**: {{task.service}}
- **阶段**: {{task.phase}}

## 任务描述
{{task.description}}

## 验收标准
{{task.acceptance | 逐条列出，每条前加 "- "}}

## E2E 验证命令
任务完成后，run-loop.ps1 将自动执行以下验证：
- 快速门控: {{task.e2e_test}}
- 需启动的服务: {{task.e2e_services | join(", ")}}
- API 测试: {{task.e2e_api_test | 或 "无"}}
- Playwright: {{task.e2e_playwright | 或 "无"}}

## 要求
1. 严格遵循 AGENTS.md 中对应域的代码规范
2. 参考 architecture.md 中的数据库 DDL 和 API 路由设计
3. 完成后运行验证命令确认通过
4. 你有以下 MCP 工具可用于验证: {{mcpTools.tools | join(", ")}}
5. Windows 路径用正斜杠 / 或 Path 对象，不硬编码反斜杠

## ★ Windows PowerShell 5.1 关键限制（必须遵守）
- 不要使用 && 或 ||（PS 5.1 语法错误），用 ; 或 if($?) 代替
- stderr 输出可能导致终止性错误，外部命令调用前设 $ErrorActionPreference = "Continue"
- 文件写入使用 BOM-free UTF-8: [System.IO.File]::WriteAllText($path, $content, (New-Object System.Text.UTF8Encoding($false)))
- 路径使用 Join-Path 或 [System.IO.Path]::Combine()，不硬编码分隔符
```

### 域特定上下文指令

根据 `task.domain` 注入不同的上下文：

**Java**:
```
阅读 architecture.md 的 Java 服务设计部分和 AGENTS.md 的 Java 后端规范（Section 2）。
遵循 MyBatis Plus + MapStruct + Spring Boot 3.x 的编码风格。
Controller 返回 CommonResult<T>，Service 接口与实现分离。
```

**Python**:
```
阅读 architecture.md 的 Python 服务设计部分和 AGENTS.md 的 Python AI 服务规范（Section 3）。
遵循 FastAPI + Celery + Pydantic v2 的编码风格。
所有函数必须有类型注解，配置从环境变量加载（pydantic-settings）。
Windows 路径使用 pathlib.Path，不硬编码反斜杠。
```

**Frontend**:
```
阅读 architecture.md 的前端设计部分和 AGENTS.md 的前端规范（Section 4）。
遵循 Vue 3 Composition API + <script setup> + TypeScript + Element Plus 的编码风格。
API 调用通过 src/api/*.ts 封装，使用 Axios 拦截器。
```

**E2E**:
```
阅读 architecture.md 的通信协议部分和 AGENTS.md 的 E2E 测试门控规范（Section 6）。
此任务涉及多个服务的跨域集成，需要验证完整数据流。
可使用 mysql MCP 验证数据库状态，redis MCP 验证缓存，playwright MCP 验证前端。
```

---

## 2. 重试 Prompt 模板

对标 `run-loop.ps1` 第 439-458 行的重试逻辑。

```
上次执行任务 {{task.id}} 后验证失败。请修复以下错误:

## 错误信息（最后 2000 字符）
{{errorSnippet}}

## 原始任务
**{{task.title}}**: {{task.description}}

## 验收标准
{{task.acceptance | 逐条列出}}

## 修复要求
1. 分析错误原因，定位到具体文件和行号
2. 修复代码，确保验证命令通过: {{task.e2e_test}}
3. 不要引入新的问题
4. 如果是编译错误，检查 import 是否正确
5. 如果是测试失败，检查 Mock 是否覆盖所有依赖

## ★ Windows PowerShell 5.1 关键限制（必须遵守）
- 不要使用 && 或 ||
- stderr 不等于错误
- 文件写入用 BOM-free UTF-8
```

---

## 3. Prompt 生成规则

### 3.1 变量注入

| 模板变量 | 来源 |
|---------|------|
| `{{project.name}}` | env.json → project.name |
| `{{task.*}}` | task.json → 当前任务对象 |
| `{{mcpTools.tools}}` | env.json → mcpTools.tools |
| `{{errorSnippet}}` | 上次验证的 stderr/stdout 最后 2000 字符 |

### 3.2 Prompt 文件处理

```powershell
# 生成 prompt 临时文件（BOM-free UTF-8）
$promptContent = Build-Prompt $task
$promptFile = Join-Path $ProjectRoot ".tmp-prompt.md"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($promptFile, $promptContent, $utf8NoBom)
```

### 3.3 错误截取

```powershell
# 截取最后 2000 字符
$maxChars = 2000
$errorSnippet = $errorOutput
if ($errorOutput.Length -gt $maxChars) {
    $errorSnippet = "...(截断)..." + $errorOutput.Substring($errorOutput.Length - $maxChars)
}
```

### 3.4 Prompt 大小限制

- 首次 prompt: 建议不超过 4000 tokens（约 3000 中文字符）
- 重试 prompt: 包含错误信息，建议不超过 6000 tokens
- 超长 description 可截断，但保留 API 路径和类名
