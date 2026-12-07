#!/bin/bash
#
# 版权所有 (c) 2026 ZhiYu。保留所有权利。
#
# 职责说明:
# 本脚本用于在 CI 流水线构建或本地提交前，集中执行项目中全部静态分析和安全合规检查。
# 采用多进程并发设计以最大化 CPU 利用率，缩短开发者的等待时间，并规范日志存储及 Xcode 格式输出。
# 任何一项检查若失败，脚本将立即以非零状态码退出并熔断后续流程。
#

set -uo pipefail

# 统一使用 env/venv 的 Python（≥3.10，含 radon），规避系统默认 python3(3.9)
# 对 `dict | None` 等 3.10+ 语法的运行时 TypeError。
# 引导脚本幂等：venv 缺失或版本过旧时自动重建并安装 radon。
PYTHON3="$(bash Tools/scripts/python-venv-bootstrap.sh 2>/dev/null)"
[ -x "${PYTHON3:-}" ] || PYTHON3="python3"
export PYTHON3

LOG_DIR="build/static_analysis_logs"
mkdir -p "$LOG_DIR"

echo "====== Static Analysis (Consolidated & Parallel) ======"
echo ""

EXIT_CODE=0

# 并行任务运行及日志重定向包装器
# 第 4 参数（可选）："full" 表示失败时输出完整日志（不截断），适用于 doc drift 等需展示全部结果的检查
run_parallel_task() {
    local name="$1"
    local log_name="$2"
    local cmd="$3"
    local output_mode="${4:-grep}"

    local log_file="$LOG_DIR/${log_name}.log"
    echo "  [START] $name..."
    eval "$cmd" > "$log_file" 2>&1
    local status=$?

    if [ $status -ne 0 ]; then
        echo "  ❌ [FAILED] $name (退出状态码: $status)"
        echo "     👉 错误日志详见: file://$PWD/$log_file"
        echo "--------------------------------------------------"
        if [ "$output_mode" = "full" ]; then
            # 完整输出模式：直接展示全部日志（适用于幽灵引用列表等需完整可见的检查）
            cat "$log_file"
        else
            # 默认模式：提取关键报错行输出，确保 Xcode 可双击跳转定位
            grep -E "error:|warning:|Exception:|PyCompileError:|L[0-9]+:" "$log_file" || tail -n 10 "$log_file"
        fi
        echo "--------------------------------------------------"
        return $status
    else
        echo "  ✅ [PASSED] $name"
        return 0
    fi
}

# 并发执行所有的独立检查
run_parallel_task "Architecture Dependency" "arch_dependency" "$PYTHON3 Tools/ios/audit-arch-dependency.py" & pid1=$!
run_parallel_task "Domain Purity" "domain_purity" "$PYTHON3 Tools/ios/audit-arch-domain-purity.py" & pid2=$!
run_parallel_task "DI Test Setup" "di_test_setup" "$PYTHON3 Tools/ios/check-arch-test-di-setup.py" & pid3=$!
run_parallel_task "Root Hygiene" "root_hygiene" "$PYTHON3 Tools/scripts/check-quality-root-hygiene.py" & pid4=$!
run_parallel_task "Magic Numbers & Strings" "magic_numbers" "$PYTHON3 Tools/ios/audit-design-token-magic-numbers.py" & pid5=$!
run_parallel_task "Layer Markers" "layer_markers" "bash Tools/ios/check-arch-layer-markers.sh" & pid6=$!
run_parallel_task "Unsafe String.Index Scan" "unsafe_string_index" "$PYTHON3 Tools/ios/check-code-unsafe-string-index.py" & pid7=$!
run_parallel_task "Docs & Config Integrity" "docs_and_configs" "$PYTHON3 Tools/docs/check-quality-docs.py" & pid8=$!
run_parallel_task "SPM Dependencies Audit" "spm_audit" "$PYTHON3 Tools/ci/audit-arch-spm-deps.py" & pid9=$!
run_parallel_task "SPM Integrity" "spm_integrity" "bash Tools/ci/check-arch-spm-integrity.sh" & pid10=$!
run_parallel_task "Tools Quality Gatekeeper" "tools_quality" "$PYTHON3 Tools/scripts/audit-quality-scripts.py" & pid11=$!
run_parallel_task "Swift Quality Guard" "swift_quality" "$PYTHON3 Tools/ios/audit-code-swift-quality.py" & pid12=$!
run_parallel_task "Cyclomatic Complexity" "complexity" "$PYTHON3 Tools/ios/check-code-complexity.py" & pid13=$!
run_parallel_task "Localization Compliance" "localization" "$PYTHON3 Tools/ios/check-code-localization.py" & pid14=$!
run_parallel_task "SwiftLint" "swiftlint" "swiftlint --strict --reporter github-actions-logging 2>/dev/null || swiftlint --strict" & pid15=$!
run_parallel_task "Hardcoded Secrets" "hardcoded_secrets" "$PYTHON3 Tools/ios/assert-release-hardcoded-secrets.py" & pid16=$!
run_parallel_task "Commit Signature" "signature" "bash Tools/ci/check-release-commit-signature.sh" & pid18=$!
run_parallel_task "SBOM Generation & Syft Scan" "sbom_generation" "($PYTHON3 Tools/ci/generate-arch-sbom-single.py && (syft . --exclude ./build --exclude ./env -o cyclonedx-json=build/syft.cdx.json 2>/dev/null || echo Syft skipped) && python3 Tools/ci/generate-arch-sbom-merged.py)" & pid19=$!
run_parallel_task "Heuristic View Duplication" "view_duplication" "$PYTHON3 Tools/ios/audit-arch-view-duplication.py" & pid20=$!
run_parallel_task "Design Token Layering" "token_layering" "$PYTHON3 Tools/ios/audit-design-token-layering.py" & pid21=$!
run_parallel_task "Swift Compiler Warnings" "swift_warnings" "bash Tools/CI/check-code-swift-warnings.sh" & pid22=$!
run_parallel_task "Platform Macros Guard" "platform_macros" "$PYTHON3 Tools/ios/check-code-platform-macros.py" & pid23=$!
run_parallel_task "Open-Source Adapters" "opensource_adapters" "$PYTHON3 Tools/ios/check-arch-opensource-adapters.py" & pid24=$!
run_parallel_task "Magic Strings Audit" "magic_strings" "$PYTHON3 Tools/ios/audit-code-magic-strings.py" & pid25=$!
run_parallel_task "File Headers" "file_headers" "$PYTHON3 Tools/ios/check-code-file-headers.py" & pid26=$!
run_parallel_task "DI Registration" "di_registration" "$PYTHON3 Tools/ios/check-arch-di-registration.py" & pid27=$!
run_parallel_task "Inject Safety" "inject_safety" "$PYTHON3 Tools/ios/check-code-inject-safety.py --strict" & pid28=$!
run_parallel_task "Doc Drift" "doc_drift" "$PYTHON3 Tools/CI/check-doc-drift.py --strict" "full" & pid29=$!
run_parallel_task "Exemption Stale" "exemption_stale" "$PYTHON3 Tools/CI/exemption_registry.py check-stale --strict" & pid30=$!
run_parallel_task "Business Magic Numbers" "business_magic" "$PYTHON3 Tools/ios/audit-code-business-magic-numbers.py --strict --magic-string-scope Sources/Infrastructure/LLM --magic-string-scope Sources/Infrastructure/Processors --magic-string-scope Sources/Infrastructure/Storage --magic-string-scope Sources/Infrastructure/Plugins --magic-string-scope Sources/Features --magic-string-scope Packages/UFPCore --magic-string-scope Packages/UFPStorage --magic-string-scope Packages/ZhiYuDomain --magic-string-scope Packages/ZhiYuAICore --magic-string-scope Packages/ZhiYuFeatures" & pid31=$!
run_parallel_task "UFPCore Purity" "ufpcore_purity" "$PYTHON3 Tools/ios/audit-arch-ufpcore-purity.py" & pid32=$!
run_parallel_task "Test Coupling Anti-Pattern" "test_coupling" "$PYTHON3 Tools/ios/check-code-test-coupling.py --strict" & pid33=$!
run_parallel_task "Singleton Frozen" "singleton_frozen" "$PYTHON3 Tools/ios/audit-singleton-frozen.py" & pid34=$!
run_parallel_task "Environment Object Frozen" "env_object_frozen" "$PYTHON3 Tools/ios/audit-environment-object.py" & pid35=$!
run_parallel_task "UserDefaults Standard Frozen" "userdefaults_frozen" "$PYTHON3 Tools/ios/audit-userdefaults-standard.py" & pid36=$!
run_parallel_task "Inject Deprecated" "inject_deprecated" "$PYTHON3 Tools/ios/audit-inject-deprecated.py" & pid37=$!
run_parallel_task "OpenSource Internal Deps" "opensource_internal_deps" "$PYTHON3 Tools/ios/check-arch-opensource-internal-deps.py" & pid38=$!
run_parallel_task "OWASP MASVS Security Scan" "owasp_masvs" "$PYTHON3 Tools/ios/check-security-owasp-masvs.py --strict" & pid39=$!
run_parallel_task "Design Token Naming" "token_naming" "$PYTHON3 Tools/ios/audit-design-token-arithmetic.py" & pid40=$!
run_parallel_task "Design Token Budget" "token_budget" "$PYTHON3 Tools/ios/audit-design-token-budget.py" & pid41=$!
run_parallel_task "Platform Macro Distribution" "platform_macro_dist" "$PYTHON3 Tools/ios/audit-platform-macro-distribution.py" & pid42=$!
run_parallel_task "Absolute Paths Guard" "absolute_paths" "$PYTHON3 Tools/ios/check-code-absolute-paths.py" & pid43=$!
run_parallel_task "Storage Directory Guard" "storage_directory" "$PYTHON3 Tools/ios/check-code-storage-directory.py" & pid44=$!
run_parallel_task "HIG & Form Theme Compliance" "hig_compliance" "$PYTHON3 Tools/ios/check-design-hig.py" & pid45=$!
run_parallel_task "Foldable Layout Audit" "foldable_layout" "$PYTHON3 Tools/ios/audit-foldable-layout.py" & pid46=$!

# 等待所有后台任务，并收拢退出状态
wait $pid1 || EXIT_CODE=1
wait $pid2 || EXIT_CODE=1
wait $pid3 || EXIT_CODE=1
wait $pid4 || EXIT_CODE=1
wait $pid5 || EXIT_CODE=1
wait $pid6 || EXIT_CODE=1
wait $pid7 || EXIT_CODE=1
wait $pid8 || EXIT_CODE=1
wait $pid9 || EXIT_CODE=1
wait $pid10 || EXIT_CODE=1
wait $pid11 || EXIT_CODE=1
wait $pid12 || EXIT_CODE=1
wait $pid13 || EXIT_CODE=1
wait $pid14 || EXIT_CODE=1
wait $pid15 || EXIT_CODE=1
wait $pid16 || EXIT_CODE=1
wait $pid18 || EXIT_CODE=1
wait $pid19 || EXIT_CODE=1
wait $pid20 || EXIT_CODE=1
wait $pid21 || EXIT_CODE=1
wait $pid22 || EXIT_CODE=1
wait $pid23 || EXIT_CODE=1
wait $pid24 || EXIT_CODE=1
wait $pid25 || EXIT_CODE=1
wait $pid26 || EXIT_CODE=1
wait $pid27 || EXIT_CODE=1
wait $pid28 || EXIT_CODE=1
wait $pid29 || EXIT_CODE=1
wait $pid30 || EXIT_CODE=1
wait $pid31 || EXIT_CODE=1
wait $pid32 || EXIT_CODE=1
wait $pid33 || EXIT_CODE=1
wait $pid34 || EXIT_CODE=1
wait $pid35 || EXIT_CODE=1
wait $pid36 || EXIT_CODE=1
wait $pid37 || EXIT_CODE=1
wait $pid38 || EXIT_CODE=1
wait $pid39 || EXIT_CODE=1
wait $pid40 || EXIT_CODE=1
wait $pid41 || EXIT_CODE=1
wait $pid42 || EXIT_CODE=1
wait $pid43 || EXIT_CODE=1
wait $pid44 || EXIT_CODE=1
wait $pid45 || EXIT_CODE=1
wait $pid46 || EXIT_CODE=1


echo ""
if [ $EXIT_CODE -ne 0 ]; then
    echo "❌ [Static Analysis] 静态分析未通过！部分合规检查项存在缺陷，请修复上述报错。"
    exit 1
else
    echo "====== ✓ Static Analysis PASSED ======"
    exit 0
fi
