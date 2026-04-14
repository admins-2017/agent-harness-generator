# 环境补充提问清单（env-questions.md）

当自动探测和文档分析无法获取完整信息时，按以下顺序向用户交互提问。

---

## 必问项（Phase 0d 合并时检查）

### Q1. 项目根目录
```
请确认项目根目录的绝对路径：
检测到当前目录: {{auto_detected_cwd}}
[回车确认 / 输入新路径]
```

### Q2. 基座框架路径（仅 Java 项目）
```
你的项目是否依赖外部基座框架（如 ruoyi、yudao 等）？
如果是，请提供基座框架的根目录路径：
[输入路径 / 回车跳过（无基座框架）]
```

### Q3. AI 引擎选择
```
你希望使用哪个 AI 引擎来执行编码任务？
1) Codex CLI（OpenAI，推荐大规模自动化）
2) Claude Code（Anthropic，推荐交互式开发）
[输入 1 或 2]
```

### Q4. AI 模型版本（根据 Q3 的选择）
```
# 如果选择 Codex:
请确认 Codex 模型版本 [默认: gpt-5.4]:

# 如果选择 Claude:
请确认 Claude 模型版本 [默认: claude-sonnet-4-20250514]:
```

---

## 条件提问（仅在自动探测结果缺失时）

### Q5. Python 解释器路径（tools.python.detected = false 时）
```
未检测到 Python。你的项目是否需要 Python 服务？
如果是，请提供 Python 解释器的完整路径：
示例: D:\Python312\python.exe
[输入路径 / 回车跳过（无 Python 服务）]
```

### Q6. Java Home（tools.java.detected = false 时）
```
未检测到 Java。请确认 JAVA_HOME 路径：
示例: C:\Program Files\Java\jdk-17
[输入路径]
```

### Q7. Node.js（tools.node.detected = false 且有前端项目时）
```
未检测到 Node.js，但设计文档中有前端项目。
请安装 Node.js 18+ 后重新运行，或提供 node.exe 路径：
[输入路径 / 回车跳过]
```

### Q8. 基础设施地址确认（infrastructure[].reachable = false 时）
```
以下基础设施连接失败：
{{failed_infra_list}}

可能原因：
- 地址/端口不正确
- 服务未启动
- 网络不通（VPN/防火墙）

请确认是否需要修正地址？
[输入新地址 / 回车保留当前配置继续]
```

---

## 服务注册表确认（v4 新增）

### Q9. 服务端口确认
```
从设计文档中检测到以下服务端口分配：

Java 服务:
{{java_services_table}}

Python 服务:
{{python_services_table}}

Frontend:
{{frontend_services_table}}

端口分配是否正确？
[回车确认 / 输入需要修改的服务名和端口，格式: ml-system=48080]
```

### Q10. 服务依赖确认
```
推断的服务依赖关系：
{{dependency_graph}}

例如：测试 ml-task 时会同时启动 ml-system（因为 ml-task 依赖 ml-system）

依赖关系是否正确？
[回车确认 / 输入需要修改的依赖]
```

---

## 可选提问（用于优化生成质量）

### Q11. 编码语言偏好
```
你希望生成的 harness 文件使用什么语言？
1) 中文注释 + 中文日志（推荐中文团队）
2) 英文注释 + 英文日志
3) 中文注释 + 英文日志
[输入 1/2/3，默认 1]
```

### Q12. 任务并行度
```
run-loop.ps1 的任务执行策略：
1) 串行执行（安全，推荐）
2) 可并行同域无依赖任务（需小心资源冲突）
[输入 1 或 2，默认 1]
```

### Q13. Git 远程仓库
```
是否需要在 init.ps1 中配置 Git 远程仓库？
[输入远程仓库 URL / 回车跳过]
```
