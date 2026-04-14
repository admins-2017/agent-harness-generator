#!/usr/bin/env python3
"""validate-task-json.py — DAG 校验 + e2e_services 字段校验

用法:
    python validate-task-json.py task.json [env.json]

校验规则:
    1. DAG 无环（拓扑排序检测）
    2. 依赖存在（所有 dependencies 引用的 id 都存在）
    3. id 唯一（无重复）
    4. e2e_services 有效（所有引用的服务名都在 env.json.serviceRegistry 中）
    5. 端口不冲突（同时启动的服务端口不重复）
    6. 状态有效（status 只能是 5 种枚举值之一）
    7. 必填字段（所有必填字段不为空）
"""

import json
import sys
from collections import defaultdict
from typing import Any


VALID_STATUSES = {"pending", "in_progress", "completed", "failed", "skipped"}
VALID_DOMAINS = {"java", "python", "frontend", "e2e"}
REQUIRED_FIELDS = ["id", "phase", "domain", "title", "description", "dependencies",
                   "service", "acceptance", "e2e_test", "status"]


def load_json(path: str) -> dict[str, Any]:
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)


def validate_unique_ids(tasks: list[dict]) -> list[str]:
    errors = []
    seen: dict[str, int] = {}
    for i, t in enumerate(tasks):
        tid = t.get("id", f"<missing-id-at-index-{i}>")
        if tid in seen:
            errors.append(f"重复 id: '{tid}' 出现在索引 {seen[tid]} 和 {i}")
        seen[tid] = i
    return errors


def validate_required_fields(tasks: list[dict]) -> list[str]:
    errors = []
    for t in tasks:
        tid = t.get("id", "<unknown>")
        for field in REQUIRED_FIELDS:
            if field not in t or t[field] is None:
                errors.append(f"[{tid}] 缺少必填字段: {field}")
            elif isinstance(t[field], str) and t[field].strip() == "":
                errors.append(f"[{tid}] 字段为空: {field}")
    return errors


def validate_status(tasks: list[dict]) -> list[str]:
    errors = []
    for t in tasks:
        tid = t.get("id", "<unknown>")
        status = t.get("status", "")
        if status not in VALID_STATUSES:
            errors.append(f"[{tid}] 无效 status: '{status}'，有效值: {VALID_STATUSES}")
    return errors


def validate_domain(tasks: list[dict]) -> list[str]:
    errors = []
    for t in tasks:
        tid = t.get("id", "<unknown>")
        domain = t.get("domain", "")
        if domain not in VALID_DOMAINS:
            errors.append(f"[{tid}] 无效 domain: '{domain}'，有效值: {VALID_DOMAINS}")
    return errors


def validate_dependencies_exist(tasks: list[dict]) -> list[str]:
    errors = []
    all_ids = {t.get("id") for t in tasks}
    for t in tasks:
        tid = t.get("id", "<unknown>")
        deps = t.get("dependencies", [])
        for dep in deps:
            if dep not in all_ids:
                errors.append(f"[{tid}] 依赖不存在: '{dep}'")
    return errors


def validate_dag_no_cycle(tasks: list[dict]) -> list[str]:
    """使用 Kahn 算法检测环"""
    errors = []
    all_ids = {t.get("id") for t in tasks}
    graph: dict[str, list[str]] = defaultdict(list)
    in_degree: dict[str, int] = {tid: 0 for tid in all_ids}

    for t in tasks:
        tid = t.get("id")
        deps = t.get("dependencies", [])
        for dep in deps:
            if dep in all_ids:
                graph[dep].append(tid)
                in_degree[tid] = in_degree.get(tid, 0) + 1

    queue = [tid for tid, deg in in_degree.items() if deg == 0]
    visited = 0

    while queue:
        node = queue.pop(0)
        visited += 1
        for neighbor in graph[node]:
            in_degree[neighbor] -= 1
            if in_degree[neighbor] == 0:
                queue.append(neighbor)

    if visited != len(all_ids):
        cycle_nodes = [tid for tid, deg in in_degree.items() if deg > 0]
        errors.append(f"DAG 存在环！涉及节点: {cycle_nodes}")

    return errors


def validate_e2e_services(tasks: list[dict], env_data: dict | None) -> list[str]:
    errors = []

    if not env_data:
        return errors

    # 收集所有已注册的服务名
    registered_services: set[str] = set()
    registry = env_data.get("serviceRegistry", {})
    for domain_key in ["java", "python", "frontend"]:
        for svc in registry.get(domain_key, []):
            registered_services.add(svc.get("name", ""))

    for t in tasks:
        tid = t.get("id", "<unknown>")
        e2e_services = t.get("e2e_services", [])
        if not e2e_services:
            continue
        for svc_name in e2e_services:
            if svc_name not in registered_services:
                errors.append(
                    f"[{tid}] e2e_services 引用未注册的服务: '{svc_name}'，"
                    f"已注册: {sorted(registered_services)}"
                )

    return errors


def validate_port_conflicts(env_data: dict | None) -> list[str]:
    errors = []
    if not env_data:
        return errors

    registry = env_data.get("serviceRegistry", {})
    port_map: dict[int, str] = {}

    for domain_key in ["java", "python", "frontend"]:
        for svc in registry.get(domain_key, []):
            name = svc.get("name", "")
            port = svc.get("port", 0)
            if port in port_map:
                errors.append(
                    f"端口冲突: {name} 和 {port_map[port]} 都使用端口 {port}"
                )
            port_map[port] = name

    return errors


def main() -> int:
    if len(sys.argv) < 2:
        print("用法: python validate-task-json.py task.json [env.json]")
        return 1

    task_path = sys.argv[1]
    env_path = sys.argv[2] if len(sys.argv) > 2 else None

    print(f"加载 task.json: {task_path}")
    task_data = load_json(task_path)
    tasks = task_data.get("tasks", [])
    print(f"共 {len(tasks)} 个任务")

    env_data = None
    if env_path:
        print(f"加载 env.json: {env_path}")
        env_data = load_json(env_path)

    all_errors: list[str] = []

    # 1. 唯一 ID
    print("\n[1/7] 检查 ID 唯一性...")
    errs = validate_unique_ids(tasks)
    all_errors.extend(errs)
    print(f"  {'PASS' if not errs else f'FAIL ({len(errs)} errors)'}")

    # 2. 必填字段
    print("[2/7] 检查必填字段...")
    errs = validate_required_fields(tasks)
    all_errors.extend(errs)
    print(f"  {'PASS' if not errs else f'FAIL ({len(errs)} errors)'}")

    # 3. 状态有效
    print("[3/7] 检查 status 枚举...")
    errs = validate_status(tasks)
    all_errors.extend(errs)
    print(f"  {'PASS' if not errs else f'FAIL ({len(errs)} errors)'}")

    # 4. domain 有效
    print("[4/7] 检查 domain 枚举...")
    errs = validate_domain(tasks)
    all_errors.extend(errs)
    print(f"  {'PASS' if not errs else f'FAIL ({len(errs)} errors)'}")

    # 5. 依赖存在
    print("[5/7] 检查依赖引用...")
    errs = validate_dependencies_exist(tasks)
    all_errors.extend(errs)
    print(f"  {'PASS' if not errs else f'FAIL ({len(errs)} errors)'}")

    # 6. DAG 无环
    print("[6/7] 检查 DAG 无环...")
    errs = validate_dag_no_cycle(tasks)
    all_errors.extend(errs)
    print(f"  {'PASS' if not errs else f'FAIL ({len(errs)} errors)'}")

    # 7. e2e_services + 端口
    if env_data:
        print("[7/7] 检查 e2e_services 引用 + 端口冲突...")
        errs = validate_e2e_services(tasks, env_data)
        errs.extend(validate_port_conflicts(env_data))
        all_errors.extend(errs)
        print(f"  {'PASS' if not errs else f'FAIL ({len(errs)} errors)'}")
    else:
        print("[7/7] 跳过（未提供 env.json）")

    # 汇总
    print(f"\n{'='*50}")
    if all_errors:
        print(f"校验失败: {len(all_errors)} 个错误")
        for e in all_errors:
            print(f"  ✗ {e}")
        return 1
    else:
        print("校验通过 ✓")
        return 0


if __name__ == "__main__":
    sys.exit(main())
