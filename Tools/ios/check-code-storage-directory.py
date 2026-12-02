#!/usr/bin/env python3
# -*- coding: utf-8 -*-
#
#  check-code-storage-directory.py
#  ZhiYu
#
#  系统层级：[Tools/ios] 守卫网关
#  核心职责：禁止生产代码绕过 ApplicationStorageLocation 直接解析系统存储目录，
#           防止业务数据再次写入用户可见的 Documents 目录（macOS 非沙盒调试时
#           会直接污染 ~/Documents）。持久数据统一走 Application Support，
#           可重建缓存统一走 Caches，临时产物统一走 Temporary。
#

import os
import re
import sys

# ==============================================================================
# MARK: - 配置区
# ==============================================================================

PROJECT_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))

# 直接解析系统目录的调用（禁止绕过统一存储门面）
SYSTEM_DIRECTORY_PATTERN = re.compile(
    r"urls\(for:\s*\.(documentDirectory|applicationSupportDirectory|cachesDirectory)"
)

# 显式拼装用户可见 Documents 目录（禁止再次引入）
DOCUMENTS_SEGMENT_PATTERN = re.compile(
    r"appendingPathComponent\(\s*\"\.?/?Documents\""
)

SCAN_ROOTS = ["Sources"]
PACKAGES_ROOT = "Packages"
PACKAGE_SOURCE_DIR = "Sources"

SKIP_DIRS = {
    ".git", ".build", "DerivedData", "build", ".VSCodeCounter",
}

# 豁免文件：均为统一存储门面的实现本体或迁移期兼容统计，逐条说明原因
EXEMPT_FILES = {
    "Sources/Core/Base/ApplicationStorageLocation.swift":
        "唯一允许解析 Application Support 根目录的统一存储门面",
    "Sources/Core/Base/ApplicationStorageLocation+Data.swift":
        "唯一允许读取旧版 Documents 的迁移入口",
    "Sources/Infrastructure/Storage/Engine/SQLiteStore.swift":
        "迁移期同时统计旧 Documents 与新 Application Support 的占用",
    "Packages/UFPStorage/Sources/UFPStorage/Utility/StreamingDownloadManager.swift":
        "独立基础包无法依赖 App 层门面，仅使用 Caches 保存断点续传数据",
}


# ==============================================================================
# MARK: - 扫描逻辑
# ==============================================================================

def iter_swift_files_under(source_root: str):
    for root, dirs, files in os.walk(source_root):
        dirs[:] = [d for d in dirs if d not in SKIP_DIRS]
        for name in files:
            if name.endswith(".swift"):
                yield os.path.join(root, name)


def iter_swift_files():
    for root_name in SCAN_ROOTS:
        yield from iter_swift_files_under(os.path.join(PROJECT_DIR, root_name))

    packages_path = os.path.join(PROJECT_DIR, PACKAGES_ROOT)
    if not os.path.isdir(packages_path):
        return
    for package in sorted(os.listdir(packages_path)):
        source_root = os.path.join(packages_path, package, PACKAGE_SOURCE_DIR)
        if os.path.isdir(source_root):
            yield from iter_swift_files_under(source_root)


def is_exempt(rel_path: str) -> bool:
    return rel_path in EXEMPT_FILES


def scan() -> list[dict]:
    violations = []
    for filepath in iter_swift_files():
        rel_path = os.path.relpath(filepath, PROJECT_DIR).replace(os.sep, "/")
        if is_exempt(rel_path):
            continue
        try:
            with open(filepath, encoding="utf-8", errors="ignore") as handle:
                for lineno, line in enumerate(handle, 1):
                    stripped = line.strip()
                    if stripped.startswith("//") or stripped.startswith("///"):
                        continue
                    if "inject_exempt" in line:
                        continue
                    if SYSTEM_DIRECTORY_PATTERN.search(line):
                        violations.append({
                            "file": rel_path,
                            "line": lineno,
                            "rule": "禁止绕过 ApplicationStorageLocation 直接解析系统存储目录",
                            "content": stripped,
                        })
                    elif DOCUMENTS_SEGMENT_PATTERN.search(line):
                        violations.append({
                            "file": rel_path,
                            "line": lineno,
                            "rule": "禁止把业务数据写入用户可见 Documents 目录",
                            "content": stripped,
                        })
        except (PermissionError, IsADirectoryError):
            continue
    return violations


def main() -> int:
    """扫描绕过统一存储门面的系统目录直写并返回门禁退出码。"""
    if "--list-exemptions" in sys.argv:
        print("存储路径豁免清单：")
        for path, reason in sorted(EXEMPT_FILES.items()):
            print(f"  - {path}: {reason}")
        return 0

    print("🔍 [Storage Directory Audit] 扫描系统存储目录直写...")
    violations = scan()
    if not violations:
        print("✅ [Storage Directory Audit] 未发现绕过统一存储门面的路径，审计通过。")
        return 0

    for item in violations:
        print(
            f"{item['file']}:{item['line']}: error: [Storage Directory Violation] "
            f"{item['rule']} | {item['content']}"
        )
    print("")
    print(f"❌ 共发现 {len(violations)} 处违规。")
    print("   修复指引：持久数据使用 ApplicationStorageLocation.dataDirectory/dataFile，")
    print("             可重建缓存使用 cacheDirectory，临时产物使用 temporaryDirectory；")
    print("             确属统一存储门面实现的文件，请在 EXEMPT_FILES 中登记并说明原因。")
    return 1


if __name__ == "__main__":
    sys.exit(main())
