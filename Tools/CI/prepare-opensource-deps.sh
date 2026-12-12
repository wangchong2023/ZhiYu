#!/bin/bash
# ==============================================================================
# 项目名称: ZhiYu (智宇 iOS 客户端)
# 脚本名称: Tools/CI/prepare-opensource-deps.sh
# 脚本功能: CI 环境开源依赖准备 — 从 Config/opensource_dependencies.yml 注册表
#           读取 integration=project_yml_path 的库，按锁定版本浅克隆到
#           $OPENSRC_ROOT（缺省 ~/opensrc），供 xcodegen 生成 project.yml。
#
# 背景（审计 P0-3 修复）:
#   project.yml 中开源库使用 ${OPENSRC_ROOT} 本机绝对路径，GitHub Actions
#   干净 Runner 上仅 checkout + xcodegen 必然失败。本脚本在 CI 构建前
#   按注册表恢复全部本地依赖，使流水线可复现。
#
# 用法:
#   bash Tools/CI/prepare-opensource-deps.sh
# 环境变量:
#   OPENSRC_ROOT  开源库克隆根目录（缺省 $HOME/opensrc）
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$PROJECT_ROOT"

DEPS_FILE="Config/opensource_dependencies.yml"
OPENSRC_ROOT="${OPENSRC_ROOT:-$HOME/opensrc}"

if [ ! -f "$DEPS_FILE" ]; then
    echo "❌ 未找到依赖注册表: $DEPS_FILE"
    exit 1
fi

mkdir -p "$OPENSRC_ROOT"
echo "📦 开源依赖准备 | OPENSRC_ROOT=$OPENSRC_ROOT"

# 解析 YAML：提取 integration=project_yml_path 的库名 + upstream + version
CLONED=0
SKIPPED=0
FAILED=0
current_name=""
current_upstream=""
current_version=""
current_integration=""

flush_entry() {
    [ -z "$current_name" ] && return
    if [ "$current_integration" != "project_yml_path" ]; then
        current_name=""; current_upstream=""; current_version=""; current_integration=""
        return
    fi
    local target="$OPENSRC_ROOT/$current_name"
    if [ -d "$target/.git" ]; then
        echo "  ✅ $current_name 已存在，跳过"
        SKIPPED=$((SKIPPED + 1))
    elif [ -z "$current_upstream" ]; then
        echo "  ❌ $current_name 缺少 upstream URL，无法克隆"
        FAILED=$((FAILED + 1))
    else
        echo "  ⬇️  克隆 $current_name @ ${current_version:-default}"
        # version 可能是 tag/branch（浅克隆即可）或 commit SHA（需完整历史后 checkout）
        local ok=false
        if [ -n "$current_version" ]; then
            if git clone --branch "$current_version" --depth 1 "$current_upstream" "$target" >/dev/null 2>&1; then
                ok=true
            fi
        fi
        if ! $ok; then
            if git clone "$current_upstream" "$target" >/dev/null 2>&1; then
                if [ -n "$current_version" ]; then
                    git -C "$target" checkout --quiet "$current_version" 2>/dev/null || ok=false
                fi
                ok=true
            fi
        fi
        if $ok; then
            CLONED=$((CLONED + 1))
        else
            echo "  ❌ $current_name 克隆失败"
            rm -rf "$target"
            FAILED=$((FAILED + 1))
        fi
    fi
    current_name=""; current_upstream=""; current_version=""; current_integration=""
}

while IFS= read -r line; do
    if [[ "$line" =~ ^[[:space:]]*-[[:space:]]name:[[:space:]]*(.+) ]]; then
        flush_entry
        current_name="${BASH_REMATCH[1]}"
    elif [[ "$line" =~ ^[[:space:]]*upstream:[[:space:]]*\"?([^\"[:space:]]+) ]]; then
        current_upstream="${BASH_REMATCH[1]}"
    elif [[ "$line" =~ ^[[:space:]]*version:[[:space:]]*\"?([^\"[:space:]]+) ]]; then
        current_version="${BASH_REMATCH[1]}"
    elif [[ "$line" =~ ^[[:space:]]*integration:[[:space:]]*(.+) ]]; then
        current_integration="${BASH_REMATCH[1]}"
    fi
done < "$DEPS_FILE"
flush_entry

echo "────────────────────────────────────────"
echo "📦 依赖准备完成：克隆 $CLONED | 跳过 $SKIPPED | 失败 $FAILED"

if [ "$FAILED" -gt 0 ]; then
    echo "❌ 存在克隆失败的依赖，CI 构建不可复现"
    exit 1
fi