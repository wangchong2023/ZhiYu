# AGENTS.md

本文件为 Codex (Codex.ai/code) 在此仓库中工作时提供指导，回复问题和任务规划采用简体中文。

## 参考指南

| 指南 | 内容 |
|------|------|
| [swift-coding-style.md](Docs/Guides/swift-coding-style.md) | 命名、Protocol、Localization key、CodingKeys、Boolean 前缀等 Swift 编码约定 |
| [config-conventions.md](Docs/Guides/config-conventions.md) | project.yml、AppConfig.json、Asset Catalog、.xcstrings、文档目录规范 |
| [implementation-patterns.md](Docs/Guides/implementation-patterns.md) | Swift 6 变通方案、图谱模式、合成文档、缓存策略、Mermaid、UI 框架等 |
| [file-header-template.md](Docs/Guides/file-header-template.md) | 文件头注释模板：`系统层级` + `核心职责` 标注规范 |

## 文档索引

| 文档 | 内容 |
|------|------|
| `Docs/Architecture/HIGH_LEVEL_DESIGN.md` | L0-L3 分层、模块依赖、数据流 |
| `Docs/Architecture/LAYERING_L0_L3.md` | 严格分层架构定义与依赖规则（含 8 条红线 + 12 项 CI 门禁） |
| `Docs/Architecture/ARCHITECTURE_4PLUS1.md` | 4+1 视图架构（逻辑/进程/开发/物理 + 场景） |
| `Docs/Architecture/PLATFORM_PROTOCOL_ARCHITECTURE.md` | 🆕 跨平台协议分层设计、#if os() 宏协议化、PlatformRegistrar 模式 |
| `Docs/Architecture/CROSS_PLATFORM_EXPANSION.md` | 跨平台扩展设计（macOS原生/Windows/Android/鸿蒙） |
| `Docs/Architecture/INFRASTRUCTURE.md` | 🆕 基础设施层总览（存储/向量/AI/安全/同步/备份/网络/插件） |
| `Docs/Architecture/OPS.md` | 🆕 运维可观测性（日志/性能/健康检查/事件总线/分析/触觉/维护/诊断） |
| `Docs/Architecture/ADR.md` | 架构决策记录（ADR-001~012） |
| `Docs/Architecture/AUTH_ARCHITECTURE.md` | 认证架构与多平台登录流程 |
| `Docs/Architecture/CI_CD_WORKFLOW.md` | CI/CD 流水线与构建部署、Git 分支管理与 MR 卡控规范（对齐 ZhiYu-Backend） |
| `Docs/Architecture/RELEASE_GOVERNANCE.md` | 🆕 发布治理规范（发布门禁矩阵 12 项、发布分支治理、热修复治理、发布后审计、Agent 发布行为约束） |
| `Docs/Guides/srp-file-organization.md` | 🆕 SRP 文件拆分原则、重构方法论、View/Service 拆分模式 |
| `Docs/Design/DATABASE_SCHEMA.md` | 完整 DDL、ER 关系、索引设计 |
| `Docs/Design/DETAILED_DESIGN.md` | 详细设计（模块级接口与数据流） |
| `Docs/Design/EXTERNAL_API_SPECIFICATION.md` | 🆕 对外 RESTful API 接口规范（认证、订阅、反馈、RAG评估、本地LLM、插件市场等） |
| `Docs/Design/SECURITY_DESIGN.md` | 安全设计、OWASP、个人信息保护 |
| `Docs/Design/SECURITY_THREAT_MODEL.md` | 安全威胁模型 |
| `Docs/Design/RAG_GOVERNANCE.md` | RAG 治理（分块策略、召回率、评估闭环） |
| `Docs/Design/UI_COMPONENTS.md` | 通用 UI 组件库规范 |
| `Docs/Design/NAVIGATION_DEPTH_AUDIT.md` | 🆕 导航层级与模态嵌套审计（含 macCatalyst 死代码清理清单与分平台问题台账） |
| `Docs/Design/PLUGIN_SDK.md` | 插件 SDK 接口与沙箱规范 |
| `Docs/Design/PLUGIN_MARKET_HLD.md` | 插件市场高层设计（变现、StoreKit、沙箱网关） |
| `Docs/Design/VERSION_MANAGEMENT.md` | 版本管理规范 |
| `Docs/Requirements/PRODUCT_REQUIREMENTS.md` | 产品需求与功能范围 |
| `Docs/Requirements/FEATURE_LIST.md` | 功能清单（含实现状态与代码路径） |
| `Docs/Requirements/SOFTWARE_REQUIREMENTS_SPECIFICATION.md` | 软件需求规格说明 |
| `Docs/Requirements/ROADMAP.md` | 版本路线图 |
| `Docs/Testing/TEST_CASES.md` | 各模块测试用例 |
| `Docs/Testing/TEST_CASE_STANDARDS.md` | 🆕 测试用例编写规范（FIRST/AAA/ISTQB设计技术/测试替身/腐化预防/评审清单） |
| `Docs/Testing/UNIT_TEST_GUIDE.md` | 单元测试编写指南 |
| `Docs/Testing/TEST_DRIVEN_FINDINGS.md` | 🆕 测试驱动发现问题台账（含序号、问题描述、严重程度、修改方案、是否解决） |
| `Docs/Testing/COVERAGE_REPORT.md` | 🆕 代码覆盖率与测试质量报告（SonarQube 标准） |
| `Docs/Testing/PERFORMANCE_BENCHMARK.md` | 性能基准测试 |
| `Docs/Testing/INTEGRATION_TEST_STRATEGY.md` | 集成测试策略 |
| `Docs/Testing/SYSTEM_TEST_PLAN.md` | 系统测试计划 |
| `Docs/Guides/CONTRIBUTING.md` | 贡献指南 |
| `Docs/Guides/USER_GUIDE.md` | 用户使用手册 |
| `Docs/Guides/development-standards.md` | 🆕 开发标准速查表（DI/L10n/去魔鬼化/DesignSystem Token） |
## 任务清单与实施计划更新规范 (Task & Plan Protection Policy)

> **实施计划 (`implementation_plan.md`) 和任务清单 (`task.md`) 中如果存在未完成的事项，严禁未经 USER 确认直接覆写、删除或重置！修改或替换未完成事项前必须明确向 USER 汇报并获得确认。**

## 开源选型优先原则 (Open-Source First Policy)

> **如果实现 1 个功能在业界存在开源成熟、稳定的开源库，必须优先通知 USER 进行技术选型与决策，严禁直接造轮子自研写代码！**

1. **先评估后选型**：在规划任何复杂功能（如算法、解析器、加解密、文本清洗、语义分词等）时，必须先盘点业界主流开源方案（如 GitHub 高 Star SPM / CocoaPods / CMake 库）。
2. **主动通知决策**：列出开源库与自研方案在包体积、性能、维护成本、安全许可（License）上的对比，提交给 USER 进行选型确认后方可落地。

## 四大强制质量红线 (4 Non-Negotiable Quality Redlines)

> **所有 Agent 在此仓库编写、修补或重构 Swift 代码及自动化脚本时，必须严格遵守以下 4 条绝对红线，严禁任何违规！**

1. **🛡️ SonarQube 全语言 Quality Gate 硬阻断**：
   - 支持扫描全语言资产：`Swift (iOS/macOS)`、`Python`、`Shell (.sh/.bash)`、`YAML (.yaml/.yml)`。
   - 语句/行覆盖率 (Line / Instruction Coverage) 必须达标 **≥ 95.0%**。
   - 分支覆盖率 (Branch Coverage) 必须达标 **≥ 90.0%**。
   - 代码重复率 (Duplicated Lines %) 必须严格控制在 **< 3.0%**（全语言 CPD 引擎卡控）。
   - 触发方式：由 CI/CD 流水线中的 `sonar-scanner -Dsonar.qualitygate.wait=true` 执行卡控与阻断。
   - **⚠️ 现状与阶段目标（审计 P2-14 澄清）**：上述 95%/90% 为 SonarQube Quality Gate 的**终态红线**；
     当前实测基线为主 App 63.8%/61.5%、SPM 6 包加权 93.37%（见 `Docs/Testing/COVERAGE_REPORT.md`），
     GitLab CI 因 XCTest instrumentation 假死问题暂时关闭覆盖率采集（`.gitlab-ci.yml` test-and-coverage 注释）。
     因此 Swift 覆盖率门禁当前以 `Tools/CI/check_xccov_coverage.py` **本地报告模式**运行（不具备 xccov 产物时跳过），
     不阻断合并；Python/Shell/YAML 资产的 SonarQube Quality Gate 仍为硬阻断。
     覆盖率提升为持续治理项，阶段目标见 `Docs/Testing/COVERAGE_REPORT.md` 第 5.5 节基线。


1. **🌐 多国语言 (L10n) 强约束**：
   - 严禁在视图层、服务层或处理器中出现硬编码中文/ASCII 文本字符串或裸露过滤关键词（如 `"篇幅要求"`, `"目标受众"`）。
   - 禁止直接调用 `.tr()`；必须通过 `L10n.模块.属性` 强类型访问。
   - 所有展示与过滤文本必须在 `Sources/Localization/Extensions/L10n+XXX.swift` 注册，并在 `.xcstrings` Catalog 配置。

2. **🎨 设计系统 Token 强约束 (Design System Tokens)**：
   - 严禁在 SwiftUI 视图中使用硬编码字号、边距、圆角或透明度（如 `.padding(12)`, `.font(.system(size: 16))`）。
   - 视图样式与间距必须统一引用 `DesignSystem` 令牌（如 `DesignSystem.standardPadding`, `DesignSystem.medium`, `DesignSystem.titleFontSize`）。

3. **🏗️ 架构分层 (L0-L3 + SPM) 单向依赖**：
   - 依赖关系严格遵循 DIP 与物理包拓扑：L3 应用层 (`ZhiYu App`) → L2 业务功能切片包 (`ZhiYuFeatures`) → AI 中台适配包 (`ZhiYuAICore`) → L1.5 领域大脑包 (`ZhiYuDomain`) / 通用存储引擎 (`UFPStorage`) → L0 底座包 (`UFPCore`)；UI 共享层 `UFPDesignSystem` → `UFPCore`（`ZhiYuDomain` 保持纯领域契约，不反向依赖具体 AI/存储适配器）。
   - 严禁反向跨层依赖或在领域层导入 UI 框架（`UIKit`/`AppKit`/`SwiftUI`）。

4. **🔢 彻底去魔鬼化数字 / 字符 / 字符串 (No Magic Numbers/Strings)**：
   - 业务逻辑、限制阈值、校验常量、Prompt 关键词组必须抽取为强类型常量枚举或 `L10n` 扩展。
   - 严禁在代码中出现内联魔鬼数字（如 `3`, `5`, `15`）或硬编码正则特征字面量。
   - **三层守门全覆盖**（CI 静态分析 + pre-push 钩子，均阻断）：
     - `audit-design-magic-numbers.py` — UI 设计令牌层（padding/frame/color）
     - `audit-code-magic-strings.py` — Features/Platforms 字符串层（UserDefaults key/URL）
      - `audit-code-business-magic-numbers.py` — **Domain/Infrastructure/Core/Features 业务逻辑层**（业务阈值数字/硬编码 Prompt/硬编码正则；Features 层 magic_number 全量检测，magic_string 通过 `--magic-string-scope` 逐步启用）
   - **协议常量也必须抽取**：HTTP 状态码（`200`→`HTTPStatusCode.ok`）、字节换算（`1024`→`BytesPerKB`）、位运算移位（`<< 24`→`BitShift.octet1`）、IP 段（`192.168`→`PrivateIPRange.classC`）等不通过文件白名单豁免。
   - **复合表达式中的换算常量必须抽取**：`5 * 1024 * 1024` 应改为 `5 * BytesPerKB * BytesPerKB`，`1024` 不被「常量定义行」规则吞掉。
   - **豁免统一走 ExemptionRegistry**：在 `Config/exemptions/manual_whitelist.yml` 的 `business_magic_exempt` 分类下登记，含 file/line/reason/expiry_check，不支持行注释豁免。

## 分支同步与冲突预防规范 (Branch Sync & Conflict Prevention Policy)

> **所有 Agent 与开发者在此仓库发起功能分支 / MR 时，必须遵守以下约束，防止跨分支并行演进导致大规模 merge 冲突。**

1. **功能分支周期同步 main（强制）**：功能分支每经历一次 main 有新提交（其他 MR 合入），必须尽快执行 `git fetch origin main && git merge origin/main`（或 `git rebase origin/main`）同步基线，严禁在长期滞后的祖先上演进、积累大量分叉。
2. **新功能单一来源**：同一功能只允许在一个负责人分支上开发，通过 MR 合入 main。严禁在 main 直接开发，也严禁另起分支对同一功能重复实现（否则两边对同一批文件异源同改，放大冲突）。
3. **提前合并后的跟进**：若 main 提前合并了功能分支的部分内容，功能分支必须立即 merge/rebase main 保持基线一致，避免两分支从不同祖先继续演进同一功能线。
4. **MR 小步快跑**：每个 MR 聚焦单一主题、控制提交规模（建议 ≤ 10 个提交），避免一次合并跨多个领域。
5. **合并前冲突预演**：发起 MR 前先在本地 `git merge origin/main` 预演，提前消化冲突，禁止把冲突一次性积压到 MR 合并阶段。

## 项目概览

智宇 (ZhiYu) — 面向 iOS/macOS/watchOS 的 AI 原生知识管理应用，基于 Karpathy 的 LLM Wiki 方法论构建。不仅是一个 Markdown 编辑器，更是一个 RAG 闭环系统：语义分块 → 混合 FTS5+向量存储 → AI 合成实验室（含深度引用）。660 个 Swift 文件，~90K 行代码。

## 构建与开发 (Makefile SSOT)

建议优先使用根目录 `Makefile` 快捷入口（自动强载 `Config/.env.local` 环境变量并触发 `scripts-run-dev-bootstrap.sh` 校验）：

```bash
# 自动强载环境变量 → 自动 xcodegen → 一键构建对应 Targets
make ios                  # 构建 iOS App (ZhiYu scheme)
make mac                  # 构建 macOS 原生 App (ZhiYuMac scheme)
make watch                # 构建 watchOS App (ZhiYuWatch scheme)
make test                 # 运行主 App 全量测试（单元 + UI，实时进度监控 + 超时保护）
make test-unit            # 仅运行单元测试（排除 UI 测试，约 3 分钟）
make test-ui              # 仅运行 UI 测试（实时进度监控 + 超时保护）
make test-spm PKG=包名     # 运行指定 SPM 本地包极速单测 (例: make test-spm PKG=UFPStorage)
make test-spm-all         # 运行全量 6 大 SPM 本地包极速单测 (UFPCore/Storage/DesignSystem/Domain/AICore/Features)
make test-all             # 运行全量 SPM 单测 + 主 App 单元测试
make audit                # 运行 CI 架构与依赖审计门禁（含测试结构 6 项度量指标）
make gen                  # 仅运行 bootstrap 加载环境并重生成 ZhiYu.xcodeproj
make lint                 # 运行 SwiftLint 严格检查

# 排障场景可直接使用 xcodebuild（需手动先 source Config/.env.local；正常流程必须用 make 命令）
xcodebuild build -project ZhiYu.xcodeproj -scheme ZhiYu -destination 'generic/platform=iOS'
xcodebuild build -project ZhiYu.xcodeproj -scheme ZhiYuMac -destination 'platform=macOS'
xcodebuild build -project ZhiYu.xcodeproj -scheme ZhiYuWatch -destination 'generic/platform=watchOS'
```

## 架构：L0–L3 严格分层

依赖规则：**上层依赖下层，绝不可反向。** 跨层访问必须通过协议。

### 本地化 (L10n) 强约束规范

1. **禁止硬编码**：UI 层严禁出现硬编码字符串（包括 ASCII 文本，如 "Settings"）。
2. **禁止直接调用 tr()**：视图层（View）及业务逻辑层严禁直接调用 `.tr("key")` 或 `.trf("key", ...)`。必须通过 `L10n.模块.属性` 访问。
3. **扩展定义**：所有本地化词条必须在 `Sources/Localization/Extensions/L10n+XXX.swift` 中定义为强类型属性。
4. **禁止假国际化**：在 `L10n+XXX.swift` 扩展文件中，严禁直接给属性赋值硬编码的中文（如 `var ok: String { "确定" }`），必须调用底层 `tr()` 方法映射至 `.xcstrings`。
5. **强制网关**：`Tools/ios/check-code-localization.py` 已集成至编译流程。违反上述规则（如硬编码中文或直接调用 tr）将**直接导致编译失败**。

| 层级 | 名称 | 内容 |
|-------|------|-----------------|
| **L3** | 表现层 | SwiftUI Views、`@Observable` ViewModels、导航（Router、ViewFactory） |
| **L2** | 功能层 | 业务逻辑服务 — 按功能域组织（AI / Knowledge / Insight / System） |
| **L1.5** | 领域层 | 业务规则、RAG 编排、跨模块契约（Domain Models、Protocols、KnowledgePageManager、KnowledgeIngestPipeline） |
| **L1** | 服务层 | 数据仓储（Repository）、AI 适配器（LLM、Embedding）、存储引擎、插件系统 |
| **L0** | 基础设施层 | SQLite (GRDB)、网络、Keychain、Logger、平台适配、DI 容器、基础协议 |

### 测试专用代码剥离出生产 target

> **测试专用代码（测试探测工具、测试 Mock / Responder 等）严禁放入生产 target（`Sources/`），必须归入测试 target（`Tests/Shared/Mocks/`）。生产代码不得依赖测试基础设施。**

- 典型反例：`TestModeDetector`（测试模式探测）、`LLMMockResponder`（mock 响应器）曾在 `Sources/` 被 18+ 个生产文件依赖（生产代码内嵌测试模式 mock 分支）。此类测试耦合应从生产代码剥离。
- 生产代码需要测试替身时，通过协议/依赖注入（如 `GoogleAuthStrategy` 注入 `signInProvider`、`clientIDResolver`），而非在生产代码里依赖测试专用类型。

## 项目结构（关键路径）

```
Packages/                        # 本地 SPM 多 Package 物理隔离目录
├── UFPCore/                     # [UFP] 通用底座 & DI 容器
├── UFPStorage/                  # [UFP] 通用存储引擎 (SQLite/GRDB 物理 DB)
├── UFPDesignSystem/             # [UFP] 通用 UI Token 与 Bundle.module 资源
├── ZhiYuDomain/                 # [ZhiYu] 业务领域大脑 & 契约 Protocols
├── ZhiYuAICore/                 # [ZhiYu] AI 中台适配器 (Prompt 沙箱/Reranker/MemoryAdapters)
└── ZhiYuFeatures/               # [ZhiYu] 垂直业务功能切片 (AI/Knowledge/Insight)

Sources/
├── App/                         # [L3] @main 入口、环境初始化、路由、AppStore、主题
│   ├── ZhiYuApp.swift           # 入口点，场景定义，全局环境注入
│   ├── AppEnvironment.swift     # L0-L2 初始化顺序编排，所有 Store 单例持有者
│   ├── ModuleRegistrar.swift    # 模块化 DI 注册（Core/Storage/Domain/App 四模块）
│   ├── Navigation/              # 全局导航状态管理（NavigationPath + AppRoute 枚举）
│   │   ├── Router.swift         # 全局导航状态管理（@Observable 单例，NavigationPath + AppRoute）
│   │   └── ViewFactory.swift    # 按功能域注册 ViewProvider，解耦视图创建
│   ├── Scenes/                  # 场景根分发与公共注入（AppSceneBuilder / SceneEnvironmentInjection / ContentView）
│   ├── Store/AppStore.swift     # 全局状态树
│   └── Environment/             # 平台 AppEnvironmentProtocol 实现
├── Core/                        # [L0] ServiceContainer (DI)、协议、工具类、系统能力
│   ├── Base/                    # ServiceContainer、@Inject、协议定义、扩展、DTOs
│   └── System/                  # Logger、Analytics、Haptic、Security、Routing 等
├── Infrastructure/              # [L0–L1] 存储引擎、AI 客户端、向量索引、处理器
│   ├── LLM/                     # LLMService、LLMClient、PromptService、适配器
│   ├── Plugins/                 # PluginRegistry、PluginProtocols
│   ├── VectorDB/                # EmbeddingManager、VectorIndexer
│   ├── Storage/                 # SQLiteStore（GRDB）、Repository 实现、同步引擎、备份
│   ├── Processors/              # 文档处理器（TextChunker、Markdown、OCR）、图谱布局
│   └── Performance/             # PerformanceBenchmarker
├── Domain/                      # [L2] 模型定义、领域协议、RAG 管道抽象
│   ├── Models/                  # KnowledgePage、PageLink、PageSchema 等核心模型
│   ├── Protocols/               # KnowledgeRepository、VectorRepository 等仓储协议
│   └── RAG/                     # KnowledgeIngestPipeline、PromptRegistry、RAGEvaluation
├── Features/                    # [L2–L3] 按功能域组织的业务逻辑与视图
│   ├── AI/                      # Chat、Synthesis、Quiz、VoiceNote、TaskCenter
│   ├── Knowledge/               # Ingest、Graph、Search、Vault、NotebookHub
│   ├── Insight/                 # Dashboard、Lint、Log、MedalWall
│   └── System/                  # Settings、Auth、Collaboration
├── Shared/                      # [L3] 跨平台共享
│   ├── DesignSystem/            # 设计令牌（Colors、Typography、Spacing）、主题管理
│   ├── UIComponents/            # 通用 UI 组件库（Buttons、Cards、Editors、Overlays 等）
│   └── Platforms/Adaptor/       # 跨平台适配
├── Platforms/                   # 平台特定实现 (iOS / macOS / watchOS)
│   └── macOS/
│       └── Scenes/              # macOS 原生场景（MacMainWindow / MacSceneBuilder / MacMenuCommands / MacSettingsView）
└── Localization/                # 多语言 .xcstrings（含分表，通过 update_localization.py 合并）
Tests/
├── Unit/                        # 单元测试（按架构层级 + 功能域组织）
│   ├── App/                     # App 层测试（AppStore、Router 等）
│   ├── Core/                    # L0 基础设施层测试（ServiceContainer、Logger 等）
│   ├── Domain/                  # L1.5 领域层测试（RAG、KnowledgePageManager 等）
│   ├── Features/                # L2-L3 功能层测试（按功能域组织）
│   │   ├── AI/                  # AI 功能域（Chat、Synthesis、Quiz 等）
│   │   ├── Insight/             # Insight 功能域（Dashboard、Lint 等）
│   │   ├── Knowledge/           # Knowledge 功能域（Ingest、Graph、Search 等）
│   │   └── System/              # System 功能域（Settings、Auth 等）
│   ├── Infrastructure/          # L1 服务层测试（SQLite、LLM 适配、向量引擎等）
│   ├── Localization/            # 本地化测试（L10n 强类型访问验证）
│   └── Platforms/               # 平台特定测试（Widget、watchOS 等）
├── Integration/                 # 集成测试（如 RAGPipelineTests）
├── UI/                          # iOS UI 测试
├── UI_Mac/                      # macOS UI 测试（MacBaseUITestCase + MacNativeUITests）
├── SnapshotTests/               # 快照测试（使用 pointfreeco/swift-snapshot-testing）
├── Boundary/                    # 边界测试
├── Performance/                 # 性能测试
└── Shared/                      # 共享测试资源（AppStoreTests、TestMocks）
```

## 关键模式

### 启动顺序与依赖注入

服务注册遵循严格的初始化链条（见 `AppEnvironment.init()`）：

1. **数据库** → `DatabaseManager.shared.setup(at:)` 确保护航数据库就绪
2. **L0 注册** → `CoreModuleRegistrar`：Logger、平台适配器、系统服务
3. **L1 注册** → `StorageModuleRegistrar`：SQLiteStore、Repository 实现、EmbeddingManager
4. **L2 注册** → 功能域注册器（`KnowledgeModuleRegistrar` / `AIModuleRegistrar` / `AuthModuleRegistrar`）：LLMService、AISynthesisService、IngestService 等
5. **L3 注册** → `AppModuleRegistrar`：Router、ViewFactory 注册各功能域 ViewProvider
6. **Store 初始化** → `IngestStore()`、`SynthesisStore()`、`AppStore()` （在 DI 完成后实例化）

### `@Inject` 属性包装器（遗留）

```swift
@Inject var store: AppStore
```

从 `ServiceContainer.shared` 解析服务。服务必须在使用前注册——未注册会触发 `fatalError`。
对于 `@Observable` 类型，一般由 `AppEnvironment` 直接持有并通过 SwiftUI `.environment()` 注入，而非通过 `@Inject` 解析。

> **⚠️ 遗留状态**: `@Inject` 已被 `@Dependency`（swift-dependencies）取代。CI-4 门禁（`audit-inject-deprecated.py`）禁止 `Sources/` 中新增 `@Inject`，仅白名单（60 项）保留存量。新代码必须使用 `@Dependency`。

### `@Dependency` 属性包装器（推荐）

```swift
@Dependency(\.llmService) var llmService: LLMServiceProtocol
```

基于 [swift-dependencies](https://github.com/pointfreeco/swift-dependencies)，通过 `DependencyKey` 注册服务：
- **`liveValue`**: 生产环境实现（注册在 `ModuleRegistrar` 中）
- **`testValue`**: 测试环境实现（优先从 `ServiceContainer.shared.resolveOptional` 解析，fallback 到 NoOp）
- **`previewValue`**: SwiftUI Preview 实现

**关键规则**:
- `@Observable` 类中 `@Dependency` 属性必须加 `@ObservationIgnored`
- `@Dependency` 属性如需在 extension 中访问，不能标记 `private`
- `@Observable` 类不能用 `@Dependency` 属性在 init 中赋值（computed property），需改为存储属性
- `@Dependency` 不支持 `$` 投影，`@Observable` 绑定需用 `@Bindable var` 包装
- `@Dependency` 在 `init` 时解析一次并缓存 — 测试中重新注册 `ServiceContainer` 不会更新已缓存值
- `ObservableObject` 协议类型不适合 `@Dependency` — 保留 `@Inject` + `inject_exempt` 白名单

### 模块化注册 — ModuleRegistrar 注册器模式

所有服务注册通过 `ModuleRegistrar` 注册器模式实现。核心注册器按序执行，功能域注册器按需注册，解耦 ZhiYuApp 的初始化：
- `CoreModuleRegistrar` — 日志、平台适配、系统级服务
- `StorageModuleRegistrar` — 数据库、仓储、向量索引（`guard` 确保数据库就绪）
- `KnowledgeModuleRegistrar` / `AIModuleRegistrar` / `AuthModuleRegistrar` — 业务逻辑、AI 能力、插件系统
- `AppModuleRegistrar` — Router、ViewFactory

### 路由系统

`Router` 是全局导航状态管理者（`@Observable`，`@MainActor`，单例）：
- `AppRoute` 枚举定义所有路由目标（含 `.sidebarSelection`、`.domain` 映射）
- `NavigationPath` 管理推栈导航；顶层切换时自动清空路径
- 详情页（`.pageDetail`、`.settings` 等）推入路径，顶层工具切换替换 `sidebarSelection`

### 视图工厂 — ViewFactory

功能域视图通过 `ViewFactory` + `ViewProvider` 协议注册，按 `FeatureDomain`（knowledge/ai/insight/system）分派视图创建，解耦全局路由与具体视图实现。

### 并发

- 严格并发检查**已启用**（`SWIFT_STRICT_CONCURRENCY: complete` — Swift 6 模式）
- 优先使用 `async/await` 和 `actor`；绝不使用锁或信号量
- UI 绑定代码必须标注 `@MainActor`
- 非 `Sendable` 单例类，将 `static let shared` 标记为 `nonisolated(unsafe)`。

### 跨层协议定义位置

| 上层 → 下层调用 | 下层 → 上层调用 |
|----------------|----------------|
| 协议定义在 **L1.5 `Domain/Protocols/`** | 协议定义在 **L0 `Core/Base/Protocols/`** |
| 例：`TagStoreProtocol`、`IngestServiceProtocol`、`KnowledgeStoreProtocol` | 例：`SyncStateProvider`、`TextChunker` |

**DI 双注册规则**：必须同时注册协议类型和具体类型：
```swift
container.register(tagStore as any TagStoreProtocol, for: (any TagStoreProtocol).self)
container.register(tagStore, for: TagStore.self)
```

## Targets

- **ZhiYu** — iOS 应用（iPhone/iPad），主 target
- **ZhiYuMac** — 原生 macOS 应用
- **ZhiYuWatch** — 独立 watchOS 应用
- **ZhiYuWidgets** — iOS Widget 扩展（Live Activities）
- **ZhiYuTests** — 单元测试 bundle
- **ZhiYuMacUITests** — macOS UI 测试 bundle（`Tests/UI_Mac/`，MacBaseUITestCase + MacNativeUITests）

## 外部依赖

- [GRDB](https://github.com/groue/GRDB.swift.git) (~> 6.29) — SQLite + FTS5 数据库
- [swift-snapshot-testing](https://github.com/pointfreeco/swift-snapshot-testing) (~> 1.17) — 快照测试
- [AppAuth-iOS](https://github.com/openid/AppAuth-iOS.git) (v3.0.0, Apache-2.0) — Google OIDC 认证 SDK（iOS/macOS 统一，OIDAuthorizationService + PKCE 产出 idToken）。本地克隆于 `${OPENSRC_ROOT}/AppAuth-iOS`，经 `Config/opensource_dependencies.yml` 登记、`Config/project.yml.template` 以 path 依赖引入（非远程 GitHub URL）；`Info.plist` 标准键 `GIDClientID` + 反向 URL scheme（ADR-014 已由 GoogleSignIn 迁移至 AppAuth）

## 提交规范

- `feat:` — 新功能
- `fix:` — 缺陷修复
- `docs:` — 文档更新
- `refactor:` — 代码重构
- `perf:` — 性能优化

## 注释规范

统一使用**简体中文**书写所有注释：
- **文档注释（`///`）**：解释"为什么"，用于公开 API。
- **实现注释（`//`）**：解释"怎么做"，用于内部逻辑。
- **MARK 标签**：使用 `// MARK: - 中文标题` 格式。

## Health Stack

本项目为 Swift/iOS 多目标（iOS/macOS/watchOS），代码质量健康检查工具栈：

- typecheck: make ios（Swift 6 严格并发编译 + Gatekeeper 22 项）
- lint: make lint（swiftlint --strict）
- test: make test-spm-all（UFPCore/UFPStorage/UFPDesignSystem/ZhiYuDomain/ZhiYuAICore/ZhiYuFeatures 6 包）+ App 层单元测试
- arch: make audit（8 项架构/开源依赖审计，自动经 env/venv 引导 ≥3.10 Python，规避系统默认 python3=3.9 的 `dict | None` 运行时失败）
- teststruct: bash Tools/scripts/python-venv-bootstrap.sh 后运行 Tools/CI/audit-test-structure.py --verbose（6 项测试结构度量）
- snapshot: make ios 后 SnapshotTests（存在既有基线漂移，台账记录）
