# 智宇 (ZhiYu) 持续集成与交付 (CI/CD) 规范

> 最后更新: 2026-08-02 (v6.0 — GitLab CE v18.1.0 架构重构 + .gitlab-ci.yml 规范)

---

## 1. CI 架构概览

智宇客户端与 `ZhiYu-Backend` 统一采用 **GitLab CE v18.1.0 + GitLab Runner** 持续集成架构：

```mermaid
flowchart LR
    A[GitLab CE :8480] -->|push / MR| B[GitLab CI/CD Engine]
    B -->|Job Queue| C[macOS Shell Runner]
    C --> D[XcodeGen + Gatekeeper]
    D --> E[prepare 阶段]
    D --> F[analyze 阶段]
    F --> G[static-analysis<br/>20项审计]
    E --> I[build-ios]
    E --> J[build-macos]
    E --> K[build-watchos]
    I --> L[test-and-coverage<br/>语句≥95% 分支≥90%]
    J --> L
    K --> L
    L --> P[perf-baseline<br/>性能回归基线]
    P --> M{Quality Gate}
    M -->|通过| N[MR 可合并]
    M -->|阻断| O[MR 被拒绝]
```

```
┌──────────────┐    push / MR     ┌──────────────────────┐    Job Queue   ┌──────────────────────────┐
│  GitLab CE   │ ───────────────→ │ GitLab CI/CD Engine  │ ─────────────→ │ macOS Xcode Runner       │
│  :8480 (Web) │                  │ (.gitlab-ci.yml)     │                │ tags: zhiyu-ios          │
└──────────────┘                  └──────────────────────┘                └────────────┬─────────────┘
                                                                                       │
                                                                                       ▼
                                                                          ┌──────────────────────────┐
                                                                          │ XcodeGen + Gatekeeper    │
                                                                          │ xcodebuild + xcrun       │
                                                                          └──────────────────────────┘
```

## 1.1 SPM 极速单测矩阵与本地包验证 (Fast Package Matrix)

在 Xcode 全量编译前，CI 流水线首先并行触发各 SPM 本地包的毫秒级纯 Swift 单测：

```bash
# 1. 验证通用底座与存储包
swift test --package-path Packages/UFPCore
swift test --package-path Packages/UFPStorage
swift test --package-path Packages/UFPDesignSystem

# 2. 验证智宇业务大脑与 AI 中台包
swift test --package-path Packages/ZhiYuDomain
swift test --package-path Packages/ZhiYuAICore
swift test --package-path Packages/ZhiYuFeatures
```

| 组件 | 运行环境 | 访问/标识 | 职责 |
|------|------|------|------|
| **GitLab CE** | Docker Compose | `http://127.0.0.1:8480` | 代码托管、MR 管理、CI 控制台 |
| **GitLab Runner** | macOS launchd 原生服务 | `macos-xcode-runner`（tags: `zhiyu-ios`） | 执行 iOS/macOS/watchOS 构建与测试 |

---

## 2. 主 CI 流水线 (`.gitlab-ci.yml`)

流水线包含 5 个核心阶段 (Stages)：`prepare` → `analyze` → `build` → `test` → `perf`

| 阶段 (Stage) | 任务 (Job) | 触发条件 | 执行内容 |
|---|---|---|---|
| **prepare** | `build-prepare` | `main` / `develop` / `release/*` push | `xcodegen generate` + 解析 SPM 依赖 + 注入版本号 |
| **analyze** | `static-analysis` | 所有 push / MR | 运行 20 项 Gatekeeper 静态合规审计 |
| **build** | `build-ios` | `main` / `develop` / `release/*` push | 构建 iOS 模拟器目标 (`ZhiYu`) |
| | `build-macos` | `main` / `develop` / `release/*` push | 构建原生 macOS 目标 (`ZhiYuMac`) |
| | `build-watchos` | `main` / `develop` / `release/*` push | 构建 watchOS 模拟器目标 (`ZhiYuWatch`) |
| **test** | `test-and-coverage` | `main` / `develop` / `release/*` push | 运行全量单元测试与覆盖率熔断门禁（语句 ≥ 95%，分支 ≥ 90%；门禁由 xccov 本地脚本 `check_xccov_coverage.py` 执行） |
| **perf** | `perf-baseline` | 每周夜间 + 手动触发 | 运行性能测试与回归基线 |

> **说明**：SonarQube Community Edition 不支持 Swift 语言分析，代码质量与覆盖率门禁统一由 `static-analysis` 与 `test-and-coverage` 阶段执行，不再配置独立的 `sonarqube-analysis` job。



---

## 3. 分支策略与 MR 合流强卡控 (Git Branching & Branch Protection Rules)

智宇客户端与 `ZhiYu-Backend` 全面统一 Git 分支生命周期与 MR 合入规则。

### 3.1 分支命名与生命周期规范

| 分支类型 | 前缀格式 | 适用场景 | 对应 Git 提交前缀 | CI 触发策略 |
|:---|:---|:---|:---|:---|
| **主分支** | `main` | 绝对稳定且随时可编译发布的生产基线 | - | 触发全平台 build + test + artifact |
| **特性分支** | `feature/<name>` | 新功能组件开发 (例: `feature/voice-note`) | `feat:` | 触发静态扫描 + 极速 SPM 单测 |
| **修复分支** | `fix/<issue-id>` | 缺陷及 Crash 修复 (例: `fix/concurrency-warning`) | `fix:` | 触发静态扫描 + 极速 SPM 单测 |
| **重构分支** | `refactor/<name>` | 架构/模板重构 (例: `refactor/project-template`) | `refactor:` | 触发静态扫描 + 极速 SPM 单测 |
| **文档分支** | `docs/<name>` | 纯文档及注释更新 (例: `docs/l10n-guide`) | `docs:` | 触发文档关联审计 |
| **测试分支** | `test/<name>` | 测试用例或 CI 门禁调试 (例: `test/gatekeeper`) | `test:` | 触发静态扫描 |
| **紧急修复** | `hotfix/<issue-id>` | 生产紧急 Hotfix | `fix:` / `hotfix:` | 触发全量测试 |
| **发布分支** | `release/v<ver>` | 版本发布筹备 (例: `release/v2.3.0`) | `chore:` | 触发全平台发布 |

### 3.2 MR 合流标准与四重硬卡控

```
┌───────────────────────┐         git push          ┌───────────────────────┐
│ 开发者在特性分支开发  │ ───────────────────────→  │ 发起 Merge Request    │
│ feature/voice-note    │                           │ (MR → main)           │
└───────────────────────┘                           └───────────┬───────────┘
                                                                │
                                                                ▼
                                                    ┌───────────────────────┐
                                                    │ GitLab CI 流水线校验  │
                                                    │ - Gatekeeper 21 项    │
                                                    │ - 单元测试全绿        │
                                                    │ - 覆盖率 > 85%        │
                                                    └───────────┬───────────┘
                                                                │ (流水线全绿)
                                                                ▼
                                                    ┌───────────────────────┐
                                                    │ Maintainer 审查与批准│
                                                    └───────────┬───────────┘
                                                                │ (Approve)
                                                                ▼
                                                    ┌───────────────────────┐
                                                    │ 合入 main 主分支      │
                                                    └───────────────────────┘
```

1. **🚫 禁止直接 Push `main` (`push_access_level: 0 / No one`)**：主分支禁用 `git push main`，任何修改必须通过 MR 流程。
2. **🚦 流水线全绿方可合并 (`only_allow_merge_if_pipeline_succeeds: true`)**：未通过静态检查或单元测试，Merge 按钮置灰封锁。
3. **👥 Maintainer 审核制 (`merge_access_level: 40 / Maintainers`)**：仅 Maintainer 角色允许点击 Merge 按钮。
4. **🔒 禁用 Force Push (`allow_force_push: false`)**：分支历史禁止强覆盖。

### 3.3 分支保护自动化部署 (API 指引)

```bash
# 1. 配置 MR 流水线强卡控 (GitLab CE)
curl -X PUT "http://127.0.0.1:8480/api/v4/projects/constantine%2FZhiYu" \
  -H "PRIVATE-TOKEN: $GITLAB_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"only_allow_merge_if_pipeline_succeeds": true}'

# 2. 配置 main 主分支保护
curl -X POST "http://127.0.0.1:8480/api/v4/projects/constantine%2FZhiYu/protected_branches" \
  -H "PRIVATE-TOKEN: $GITLAB_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "name": "main",
    "push_access_level": 0,
    "merge_access_level": 40,
    "allow_force_push": false
  }'
```

### 3.4 分支同步与冲突预防 (Branch Sync & Conflict Prevention)

> 功能分支与 main 并行演进时，若两边对同一批文件异源同改，MR 合并会产生大规模冲突（如 2026-10 源分支与 main 各自独立集成 Google Sign-In 导致 7 文件冲突）。为避免此类情况：

1. **功能分支周期同步 main（强制）**：功能分支每经历一次 main 有新提交（其他 MR 合入），必须尽快 `git fetch origin main && git merge origin/main`（或 `git rebase origin/main`）同步基线，严禁在长期滞后的祖先上积累大量分叉。
2. **新功能单一来源**：同一功能只允许在一个负责人分支开发，经 MR 合入 main。严禁在 main 直接开发或另起分支重复实现同一功能，避免两分支对同一批文件异源同改。
3. **提前合并后的跟进**：main 提前合并功能分支部分内容后，功能分支必须立即 merge/rebase main 保持基线一致，避免两分支从不同祖先继续演进同一功能线。
4. **MR 小步快跑**：每个 MR 聚焦单一主题、控制提交规模（建议 ≤ 10 个提交），避免一次合并跨多个领域。
5. **合并前冲突预演**：发起 MR 前先在本地 `git merge origin/main` 预演，提前消化冲突，禁止把冲突一次性积压到 MR 合并阶段。

---

## 4. 四层纵深防御矩阵 (Defense-in-Depth)

| 检查项 | 脚本/工具 | Layer 1: Pre-commit | Layer 2: Build Phase | Layer 3: GitLab CI | Layer 4: GitHub Actions |
|--------|-----------|:---:|:---:|:---:|:---:|
| 硬编码密钥扫描 | `assert-release-hardcoded-secrets.py` | ✅ | ✅ | ✅ | ✅ |
| 本地化合规 | `check-code-localization.py` | ✅(仅报告) | ✅ | ❌ | ✅ |
| SwiftLint 严格模式 | `swiftlint lint --strict` | ❌ | ✅ | ✅ | ✅ |
| 架构依赖 (L0-L3 分层) | `audit-arch-dependency.py` | ❌ | ✅ | ✅ | ✅ |
| 领域纯净度 | `audit-arch-domain-purity.py` | ❌ | ✅ | ✅ | ❌ |
| 魔鬼数字/字符串 | `check_magic_numbers_v2.py` | ❌ | ✅ | ✅ | ✅ |
| 根目录卫生 (临时文件+结构) | `scripts-check-dev-root-hygiene.py` | ❌ | ❌ | ✅ | ✅ |
| Storage 常量 | `check-code-storage-constants.py` | ❌ | ✅ | ❌ | ❌ |
| HIG 合规 | `check-design-hig.py` | ❌ | ✅ | ❌ | ❌ |
| App Store 就绪 | `ios-check-release-appstore.py` | ❌ | ✅ | ❌ | ❌ |
| DI 测试设置审计 | `check-arch-test-di-setup.py` | ❌ | ❌ | ✅ | ✅ |
| 文档与配置完整性 | `docs-check-config-docs.py` | ❌ | ❌ | ✅ | ❌ |
| Swift 注释与函数长度 | `audit-code-swift-quality.py` | ❌ | ❌ | ✅ | ❌ |
| Tools 脚本质量 (Python/Shell) | `scripts-audit-quality-scripts.py` | ❌ | ✅ | ✅ | ❌ |
| ShellCheck (条件性¹) | 内嵌于 `scripts-audit-quality-scripts.py` | ❌ | ❌ | ✅ | ❌ |
| 分层标记审计 | `lint_layer_markers.sh` | ❌ | ❌ | ✅ | ❌ |
| Unsafe String.Index 扫描 | `scan_unsafe_string_index.py` | ❌ | ❌ | ✅ | ❌ |
| SPM 完整性 | `check-arch-spm-integrity.sh` | ❌ | ❌ | ✅ | ✅ |
| SPM 依赖漏洞审计 | `audit-arch-spm-deps.py` | ❌ | ❌ | ❌ | ✅ |
| SBOM 生成 (SPDX+CycloneDX) | `generate-arch-sbom-single.py` / `generate-arch-sbom-merged.py` | ❌ | ❌ | ✅ | ✅ |
| 代码覆盖率红线 (95% 行 / 90% 分支) | `assert-test-coverage.py` | ❌ | ❌ | ✅ | ✅ |

> **¹ ShellCheck 条件性**：`scripts-audit-quality-scripts.py` 在运行时 `shutil.which("shellcheck")` 动态探测，仅当 Agent/runner 已安装 shellcheck 才合流校验，否则静默跳过。GitHub-hosted macos-15 runner 预装 shellcheck；自托管 GitLab iOS Agent 需自行 `brew install shellcheck`。

**分层原则：**
- **Layer 1 (Pre-commit)**: 最快，只阻断密钥泄露，其余仅报告
- **Layer 2 (Build Phase)**: 每次本地构建运行，覆盖代码质量 + 魔鬼数字 + 架构分层 + SwiftLint `--strict`（与 CI 同口径，杜绝本地绕过）
- **Layer 3 (GitLab CI)**: 自托管 CI，`run-code-static-analysis.sh` 并发 19 项 + 三平台编译 + 测试覆盖率
- **Layer 4 (GitHub Actions)**: 独立验证 + 产物上传 + 多平台矩阵 + SPM 漏洞审计

---

## 3. Build Phase 编译门禁 (Gatekeeper)

Xcode Build Phases 中为每个 target 配置的 `preBuildScripts`（定义于 `project.yml`）。所有脚本均设 `basedOnDependencyAnalysis: false`，即每次构建必跑。任一脚本非零退出即阻断编译。

### 各 target 门禁配置

| Gatekeeper 脚本 | ZhiYu (iOS) | ZhiYuMac | ZhiYuWatch | ZhiYuWidgets | ZhiYuTests |
|------|:---:|:---:|:---:|:---:|:---:|
| `swiftlint lint --strict` | ✅ | ✅ | ❌ | ❌ | ❌ |
| `audit-arch-domain-purity.py` | ✅ | ✅ | ✅ | ❌ | ❌ |
| `check-code-localization.py` | ✅ | ✅ | ✅ | ❌ | ❌ |
| `check-code-storage-constants.py` | ✅ | ✅ | ✅ | ❌ | ❌ |
| `check_magic_numbers_v2.py` | ✅ | ❌ | ❌ | ❌ | ❌ |
| `assert-release-hardcoded-secrets.py` | ✅ | ❌ | ❌ | ❌ | ❌ |
| `check-design-hig.py` | ✅ | ✅ | ✅ | ❌ | ❌ |
| `ios-check-release-appstore.py` | ✅ | ✅ | ❌ | ❌ | ❌ |
| `audit-arch-dependency.py` | ✅ | ✅ | ✅ | ❌ | ❌ |
| `scripts-audit-quality-scripts.py` | ✅ | ✅ | ✅ | ❌ | ❌ |
| **合计** | **10** | **8** | **6** | **0** | **0** |

### 各脚本职责

| 脚本 | 功能 | 阻断级别 |
|------|------|---------|
| `swiftlint lint --strict` | 圈复杂度 (<10) / 函数长度 (NBNC<50) / 编码规范硬熔断 | ERROR |
| `audit-arch-domain-purity.py` | 领域层纯净度（禁止跨域直接依赖） | ERROR |
| `check-code-localization.py` | 硬编码中文 + 违规 `.tr()` 调用 + 翻译占位符 | ERROR |
| `check-code-storage-constants.py` | 数据库物理表名/字段名硬编码 | ERROR |
| `check_magic_numbers_v2.py` | UI 与业务逻辑魔鬼数字检测 | ERROR |
| `assert-release-hardcoded-secrets.py` | 密钥/Token/内网 IP 扫描 | ERROR |
| `check-design-hig.py` | Apple HIG 合规性（含禁裸 `Form`、沉浸式导航栏、禁裸 `.cancellationAction` 与 `.sheet { NavigationStack }`） | ERROR |
| `ios-check-release-appstore.py` | App Store 提审前上架就绪度 | ERROR |
| `audit-arch-dependency.py` | L0–L3 分层依赖方向审计 | ERROR |
| `scripts-audit-quality-scripts.py` | Tools 目录 Python/Shell 脚本质量（含 ShellCheck） | ERROR |

> **设计说明**：`ZhiYuWidgets` 与 `ZhiYuTests` 不配 Gatekeeper，因为 Widget 扩展只依赖设计令牌与少量模型、测试 target 不发布。SwiftLint 未在 `ZhiYuWatch` 的 Build Phase 单独配置，watchOS 代码规范由主 target 的 lint 覆盖（`Sources/` 全局扫描）。

---

## 4. 提交前本地审计 (Pre-commit Hook)

`.git/hooks/pre-commit` 在 `git commit` 时自动执行：

| 检查项 | 工具 | 阻断条件 |
|--------|------|---------|
| 硬编码密钥扫描 | `Tools/ios/assert-release-hardcoded-secrets.py` | 命中即阻断 |
| 本地化合规 | `Tools/ios/check-code-localization.py` | 仅报告，不阻断（编译时强制） |

---

## 5. 本地化强制网关

编译时通过 Build Phase 脚本执行：

| 检查项 | 级别 |
|--------|------|
| 硬编码中文字符串 | ERROR — 阻断编译 |
| 直接调用 `.tr("key")` 而非 `L10n.模块.属性` | ERROR |
| 翻译值等于 key（未翻译占位符） | ERROR |
| 跨文件 key 值不一致 | ERROR |

---

## 6. 代码覆盖率熔断

| 指标 | 阈值 |
|------|------|
| 覆盖率统计 | `xcrun xccov view --report` 解析 .xcresult |
| CI 检查 | `Tools/ci/assert-test-coverage.py` |

---

## 7. 工具目录结构

```
Tools/
├── Gatekeeper/                          # 编译门禁 (project.yml preBuildScripts)
│   ├── audit-arch-domain-purity.py           # 领域层纯净度
│   ├── check-code-localization.py            # 硬编码中文 + 违规 tr() 调用
│   ├── check-code-storage-constants.py       # 数据库物理字段硬编码
│   ├── check_magic_numbers_v2.py        # 魔鬼数字检测
│   ├── assert-release-hardcoded-secrets.py       # 密钥/Token/IP 扫描
│   ├── check-design-hig.py          # Apple HIG 合规性
│   ├── ios-check-release-appstore.py      # App Store 上架就绪度
│   ├── audit-arch-dependency.py # L0-L3 分层依赖审计
│   ├── scripts-check-dev-root-hygiene.py            # 根目录卫生 (临时文件+结构)
│   ├── scripts-audit-quality-scripts.py         # Tools 脚本质量 (Python/Shell + ShellCheck)
│   ├── audit-code-swift-quality.py           # Swift 函数长度与注释完备性
│   ├── check-arch-test-di-setup.py           # 测试环境 DI 完整性
│   ├── docs-check-config-docs.py        # 文档完整性 + 死链 + 配置一致性
│   └── assert-test-coverage.py                # 覆盖率红线 (Domain 层, 95% 行 / 90% 分支)
├── CI/                                  # CI 流水线脚本
│   ├── run-code-static-analysis.sh           # 并发调度 19 项静态分析
│   ├── build-pipeline-env-prepare.sh     # xcodegen generate 等构建前准备
│   ├── build-pipeline-version-inject.sh                # 版本号注入（git tag → Info.plist）
│   ├── build-pipeline-platform.sh                # 单平台 xcodebuild 构建封装
│   ├── build-pipeline-multi-platform.sh          # 多平台矩阵构建封装
│   ├── run-test-with-coverage.sh        # xcodebuild test + 覆盖率红线
│   ├── run-test-unit.sh                # 单元测试 (CI 侧)
│   ├── run-test-ui.sh                  # UI 测试 (跳过 Monkey)
│   ├── assert-test-coverage.py                # 覆盖率红线 (与 Gatekeeper 版不同, 见 §8)
│   ├── check-pipeline-perf-regression.py         # 性能回归分析
│   ├── generate-pipeline-perf-baseline.sh          # 性能基线更新
│   ├── run-test-flaky-report.sh           # Flaky 测试收集
│   ├── run-test-progress.sh              # 管道式实时测试进度监控（百分比+失败提示+Top5最慢+汇总）
│   ├── audit-arch-spm-deps.py        # SPM 依赖漏洞审计
│   ├── check-arch-spm-integrity.sh          # SPM 包完整性校验
│   ├── check-release-commit-signature.sh       # GPG 提交签名校验
│   ├── check-pipeline-reproducible.sh     # 确定性构建验证
│   ├── generate-arch-sbom-single.py                 # SPDX 2.3 SBOM 生成
│   ├── generate-arch-sbom-merged.py                    # SPDX + CycloneDX SBOM 合并
│   └── run-pipeline-feishu.sh                 # 飞鱼 CI 通知
├── Lint/                                # 手动代码质量检查
│   ├── audit_l10n.py                    # 本地化深度审计
│   ├── lint_layer_markers.sh            # 分层标记审计
│   └── scan_unsafe_string_index.py      # Unsafe String.Index 越界扫描
├── Mock/                                # Mock 服务器 + E2E 测试
│   ├── mock_plugin_market.py
│   ├── test_plugin_e2e.py
│   └── MockServer/
├── Plugins/                             # 插件 SDK + 源文件 + 测试
│   ├── ios-run-plugin-copy-to-sim.sh
│   ├── ios-check-plugin-validate.py
│   ├── ios-run-plugin-feature-tests.sh
│   └── Local/ Remote/ community/ smart-cleaner/
├── Utils/                               # 辅助脚本
│   ├── scripts-run-dev-tests.sh
│   ├── scripts-run-dev-sql-sync.py
│   └── ios-generate-test-snapshots.sh
└── README.md
```

> **注意**：`Tools/ci/assert-test-coverage.py` 与 `Tools/ci/assert-test-coverage.py` 同名但实现不同（CI 版用于 Woodpecker/GitHub 流水线，Gatekeeper 版预留 Build Phase 调用）。修改时注意区分，建议未来重命名消除歧义。

---

## 8. GitHub Actions（辅助 CI）

`.github/workflows/ci.yml` 和 `security-scan.yml` 作为 GitHub 侧的辅助流水线。

### ci.yml (v3.0 — 2026-06-14)

| 阶段 | Job | 运行器 | 内容 |
|------|-----|--------|------|
| Stage 1 | `lint-and-audit` | `macos-15` | SPM 审计 → SwiftLint → 密钥扫描 → L10n 检查 |
| Stage 2 | `test` | `macos-15` | 构建 → 单元测试 → 覆盖率红线 → 失败时上传 .xcresult |
| Stage 3 | `ui-test` | `macos-15` | UI 测试（跳过 Monkey）→ 失败时上传日志 |
| Stage 4 | `multi-platform` | `macos-15` + 矩阵 | iOS / macOS / watchOS 三平台并行编译 |

**v3.0 增强项：**
- Xcode `15.4` → `latest-stable`，macOS runner `macos-14` → `macos-15`
- 多平台构建改为 `strategy.matrix` 并行，缩短约 40% 耗时
- 测试失败时自动上传 `.xcresult` + 原始日志（`actions/upload-artifact@v4`）
- Monkey 测试（`testWildMonkeyClickTraversal`）在 CI 中显式跳过

### security-scan.yml (v3.0)

- `macos-latest` → `macos-15`
- 每周一凌晨 2:00 定时运行 + push/PR 触发

---

## 9. 流水线故障排查

| 症状 | 可能原因 | 检查方式 |
|------|----------|---------|
| 推送未触发流水线 | GitLab Webhook / CI 触发失效 | `curl http://127.0.0.1:8480/api/v4/projects/constantine%2FZhiYu`（验证 GitLab 可达） |
| Agent 未接管任务 | 标签不匹配 | 确认 Runner `tags: zhiyu-ios` 与 `.gitlab-ci.yml` job `tags` 一致 |
| 端口冲突 | healthcheck 端口被占 | `lsof -i :3001` / `lsof -i :3002` |
| Woodpecker Server 无响应 | 容器未运行 | `docker ps \| grep woodpecker-server` |
