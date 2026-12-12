#!/bin/bash
#
# run-prebuild-audits.sh — Xcode 预构建门禁统一入口（环境自引导）
#
# 职责:
#   作为 project.yml 预构建脚本（preBuildScripts）的唯一入口，调度
#   Tools/scripts/run-quality-all-audits.py 执行全量 Gatekeeper 静态审计。
#
# 背景（审计 P0-2 修复）:
#   预构建脚本原先直接调用系统 python3，而部分审计脚本依赖 PyYAML；
#   在缺少 PyYAML 的环境中 xcodebuild 必然失败，且错误信息被误导为
#   "本地化 / 架构审计失败"，开发者难以定位真实原因。
#
# 策略:
#   1. 优先复用/引导项目自带 env/venv（python-venv-bootstrap.sh 幂等，含 PyYAML）；
#   2. venv 引导失败（如 CI 无网且无预装 venv）时回退系统 python3，
#      保持既有行为，不因环境引导失败而阻断构建；
#   3. 工作目录固定为仓库根，保证脚本内相对路径稳定。
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$PROJECT_ROOT" || exit 1

VENV_PY="$(bash Tools/scripts/python-venv-bootstrap.sh 2>/dev/null)"

# venv 引导成功且解释器可用 → 用 venv python（含 PyYAML）；否则回退系统 python3
if [ -n "$VENV_PY" ] && [ -x "$VENV_PY" ]; then
    PYTHON_BIN="$VENV_PY"
else
    PYTHON_BIN="python3"
fi

exec "$PYTHON_BIN" Tools/scripts/run-quality-all-audits.py