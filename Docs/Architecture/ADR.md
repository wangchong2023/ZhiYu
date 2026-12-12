# 架构决策记录 (ADR)

> 状态: 活跃 — 持续记录重大架构决策

## ADR 列表

| # | 日期 | 决策 | 状态 |
|---|------|------|------|
| ADR-001 | 2026-01 | 采用 SwiftUI + @Observable 而非 MVVM | 已实施 |
| ADR-002 | 2026-01 | GRDB (SQLite+FTS5) 而非 Core Data | 已实施 |
| ADR-003 | 2026-02 | L0-L3 严格分层架构（含 L1.5 领域层） | 已实施 |
| ADR-004 | 2026-03 | 协议导向的跨层依赖注入（@Inject → @Dependency 演进） | 已实施 |
| ADR-005 | 2026-07 | 平台适配采用 PlatformRegistrar 协议而非 #if os 宏扩散 | 已实施 |
| ADR-006 | 2026-07 | Base64 编码错误消息改为明文（安全审计发现冗余混淆） | 已实施 |
| ADR-007 | 2026-08-04 | NSLock 全局迁移至 OSAllocatedUnfairLock（Swift 6 异步安全） | 已实施 |
| ADR-008 | 2026-08-04 | 启动顺序重构：DI-first + Store 延迟实例化 + 14 服务启动断言 | 已实施 |
| ADR-009 | 2026-08-04 | @Inject 非可选注入为主流模式（对齐 Resolver/Swinject/Koin/Spring） | 已实施 |
| ADR-010 | 2026-08-04 | Domain 层禁止 #if os()，平台条件编译下沉至 Platforms/ | 已实施 |
| ADR-011 | 2026-08-04 | inject_exempt/arch_exempt 豁免机制规范化 | 已实施 |
| ADR-012 | 2026-08-04 | SecurityManager 密钥存储失败改 assertionFailure + 临时密钥降级 | 已实施 |
| ADR-013 | 2026-10-11 | UFPStorage 下沉采用引擎层 + 业务装配层拆分 + DatabaseManager 二次拆分，业务协议不物理下沉 | 设计中 |
| ADR-014 | 2026-11-18 | Google 认证统一采用全平台 AppAuth（替代 GIDSignIn，解除原生 macOS 阻塞项） | 已实施 |
| ADR-015 | 2026-11-18 | Phase 0 IDL 契约层收缩交付 + Skip 转译不采用（Phase 2 改 KMP/手写重写） | 已实施 |
| ADR-016 | 2026-11-19 | Mac Catalyst 升级为原生 macOS target（Phase 1，解除 UIKit/Catalyst 依赖） | 已实施 |

---

## ADR-001: SwiftUI + @Observable 而非 MVVM

**日期**: 2026-01
**状态**: 已实施
**背景**: 项目启动时需选择 UI 架构模式。传统 MVVM 基于 `ObservableObject` + `@Published`，存在全量刷新、属性包装器嵌套复杂等问题。Swift 5.9 引入 Observation 框架（`@Observable` 宏），提供细粒度属性级观察。
**决策**: 采用 SwiftUI + `@Observable` 宏作为 ViewModels 的默认模式，而非传统 MVVM + `ObservableObject`。
**影响**: 全项目 ViewModels 统一使用 `@Observable` 类；`@State` / `@Binding` / `@Environment` 直接引用 `@Observable` 对象。
**后果**: 仅被读取的属性不触发视图刷新，性能更优；语法更简洁（无需 `@Published`）；但 `@Observable` 类不能用 `@Dependency` 属性在 init 中赋值，需改为存储属性。

## ADR-002: GRDB (SQLite+FTS5) 而非 Core Data

**日期**: 2026-01
**状态**: 已实施
**背景**: 知识管理应用需要高效的全文检索和跨平台持久化。Core Data 是 Apple 原生 ORM，但缺乏原生全文检索支持，且抽象层较重。SQLite + FTS5 提供成熟的全文检索能力，GRDB.swift 提供类型安全的 Swift 封装。
**决策**: 采用 GRDB.swift (~> 6.29) 作为 SQLite + FTS5 的 Swift 封装层，而非 Core Data。
**影响**: `UFPStorage` SPM 包物理收敛 GRDB 依赖，通过 `GRDBReexport` 唯一导出；`Sources/` 层使用 `import UFPStorage` 而非 `import GRDB`。
**后果**: 获得 FTS5 原生全文检索 + 向量混合搜索能力；SQL 级别控制性能优化（`PRAGMA mmap_size`、WAL 模式）；但需手动管理 Schema 迁移（`DatabaseSchemaMigrator`）。

## ADR-003: L0-L3 严格分层架构（含 L1.5 领域层）

**日期**: 2026-02
**状态**: 已实施
**背景**: 项目代码量增长至 ~90K 行，需防止跨层依赖导致的"大泥球"架构。传统三层架构（MVC/MVVM）缺乏编译期隔离。
**决策**: 采用 L0-L3 严格分层 + L1.5 领域层，通过本地 SPM 多 Package 实现编译期硬隔离：
- L0 底座包（`UFPCore`）— DI 容器、协议、工具类
- L1 基础设施包（`UFPStorage` / `ZhiYuAICore`）— 存储引擎、AI 适配器
- L1.5 领域包（`ZhiYuDomain`）— 业务规则、RAG 编排、跨模块契约
- L2 功能包（`ZhiYuFeatures`）— 垂直业务功能切片
- L3 应用层（`ZhiYu App`）— SwiftUI Views、ViewModels、路由
**影响**: 依赖关系严格自顶向下，严禁反向；跨层访问通过协议（定义在 L1.5 `Domain/Protocols/` 或 L0 `Core/Base/Protocols/`）。
**后果**: 编译期硬隔离，毫秒级独立单元测试（`make test-spm`）；但新增功能需跨多个 Package 协作，初始开发成本略高。

## ADR-004: 协议导向的跨层依赖注入（@Inject → @Dependency 演进）

**日期**: 2026-03
**状态**: 已实施（已演进）
**背景**: 跨层调用需解耦，不能直接依赖具体类。需选择 DI 机制。
**决策**: 采用协议导向的 DI 模式。初期自研 `ServiceContainer` + `@Inject` 属性包装器（从 `ServiceContainer.shared` 解析服务）。
**演进**: 2026-08 起，`@Inject` 被 [swift-dependencies](https://github.com/pointfreeco/swift-dependencies) 的 `@Dependency` 取代。`@Dependency` 通过 `DependencyKey` 注册服务，支持 `liveValue` / `testValue` / `previewValue` 三环境。CI-4 门禁禁止 `Sources/` 中新增 `@Inject`，仅白名单保留存量。
**影响**: 服务注册通过模块注册器模式实现（`CoreModuleRegistrar` / `StorageModuleRegistrar` / `AppModuleRegistrar`），按序执行。功能域注册器（`KnowledgeModuleRegistrar` / `AIModuleRegistrar` / `AuthModuleRegistrar`）按需注册业务服务。
**后果**: 解耦跨层依赖；测试环境可注入 Mock；但 `@Dependency` 在 `@Observable` 类中需加 `@ObservationIgnored`，且 init 时解析一次并缓存。

---

## ADR-007: NSLock → OSAllocatedUnfairLock

**日期**: 2026-08-04
**状态**: 已实施
**背景**: Swift 6 严格并发模式（SWIFT_STRICT_CONCURRENCY: complete）下，NSLock 的 lock()/unlock() 在 async 上下文中不安全，会产生编译警告并最终成为错误。
**决策**: 全局将 NSLock/NSRecursiveLock 迁移至 OSAllocatedUnfairLock（os 模块，Swift 5.9+），使用 withLock 闭包模式。
**影响**: 7 个文件迁移（SecurityManager/IntentRateLimiter/DynamicComplianceManager/CoreMLModerationClassifier/Localized/SwarmMemoryAdapter/NativeMemoryEngine）。
**后果**: 消除全部 Swift 6 异步锁警告；withLock 闭包需显式返回值类型标注。

## ADR-008: 启动顺序重构（DI-first）

**日期**: 2026-08-04
**状态**: 已实施
**背景**: 原 AppEnvironment 中 Store 实例化在 DI 注册之前，导致 Store 的 @Inject 属性首次业务访问时 DI 未就绪。
**决策**: 方案 C+E：Store 实例化移到 registerDIModules() 之后（方案 C）+ 启动期断言 14 个关键服务已注册（方案 E）。Store 属性 let → private(set) var（延迟赋值）。
**影响**: AppEnvironment.swift + ServiceContainer.swift（新增 assertRegistered 方法）。
**后果**: 启动顺序确定性保证；DI 未就绪时启动期断言而非运行时崩溃。

## ADR-009: @Inject 非可选注入为主流模式

**日期**: 2026-08-04
**状态**: 已实施
**背景**: 审计发现 125 处非可选 @Inject 注入，质疑是否应改为可选注入（方案 A）。
**决策**: 保留非可选注入为主流模式，对齐业界 DI 框架（Resolver/Swinject/Koin/Spring）。仅真正可选依赖用 @Inject var x: T?。125 处非可选注入符合主流模式，0 处 HIGH 风险。
**影响**: 无代码变更，确认现状合理。
**后果**: inject_exempt 豁免机制用于真正需要跳过检查的场景。

## ADR-010: Domain 层禁止 #if os()

**日期**: 2026-08-04
**状态**: 已实施
**背景**: Domain 层（L1.5）应保持平台无关，但 AppStoreProtocol 和 OnDeviceLLMServiceProtocol 含 #if !os(watchOS) 条件编译。
**决策**: 删除 Domain 层所有 #if os() 宏；watchOS target 从 project.yml.template 移除这两个协议引用（而非在协议内用条件编译）。
**影响**: AppStoreProtocol.swift + OnDeviceLLMServiceProtocol.swift + project.yml.template。
**后果**: Domain 层 100% 平台纯净；平台差异下沉至 Platforms/ 层。

## ADR-011: 豁免机制规范化

**日期**: 2026-08-04
**状态**: 已实施
**背景**: 部分代码需合理跳过审计检查（如测试代码、平台兼容预留）。
**决策**: 统一 inject_exempt / arch_exempt 行注释豁免机制，与 l10n 白名单互补。
**影响**: 审计脚本支持行注释豁免。
**后果**: 审计误报可控，豁免有据可查。

## ADR-012: SecurityManager 密钥存储失败降级

**日期**: 2026-08-04
**状态**: 已废弃
**背景**: 生产环境下 Keychain 存储失败原 fatalError 导致白屏崩溃。
**决策**: 改为 assertionFailure（DEBUG 崩溃、Release 记录）+ 返回内存中的临时密钥（重启后丢失，但不崩溃）。
**影响**: 原 `SecurityManager.swift:90` 已随 Security 模块重构移除，降级逻辑演进为 `SecureEnclaveCryptoService`（物理降级到 AES-GCM 软件方案）。
**后果**: 生产环境不再因 Keychain 故障白屏；临时密钥不持久化，重启后重新生成。

## ADR-013: UFPStorage 下沉采用引擎层 + 业务装配层拆分

**日期**: 2026-10-11
**状态**: 设计中
**背景**: A2.1 计划把 GRDB 存储引擎（DatabaseManager + Migrator + SQLiteStore）整体下沉 UFPStorage。探查发现 SQLiteStore（actor）深度依赖 Domain/App 层：`AnyPageStoreCapabilities`/`KnowledgeRepository`/`VectorRepository`/`RAGGovernanceRepository`（Domain L1.5 协议）与 `KnowledgePageRepository`/`VectorDataRepository`/`RAGGovernanceSQLiteStore`（App Repository）。若整体下沉会形成 UFPStorage(L1) → Domain(L1.5)/App 的反向依赖，违反分层红线；而 Domain 协议引用业务模型（KnowledgePage/PageChunk 等），协议物理下沉会污染 UFPStorage。**二次探查发现 DatabaseManager 亦非纯物理引擎**，深度耦合 SecurityManager（完整性校验）/VaultDatabaseSwitcher（Domain 协议）/KnowledgePage.fetchCount/L10n/AppConstants/App 版 StorageConstants。
**决策**: 采用**引擎层 + 业务装配层拆分 + DatabaseManager 二次拆分**——UFPStorage 下沉 `GenericDatabaseManager`（纯物理引擎：建库/连接/WAL/降级骨架，完整性校验闭包注入、文件名注入，零业务符号）+ `GenericSchemaMigrator`（GRDB `DatabaseMigrator` 机制，无业务 schema）+ `GenericSQLiteEngine`（泛型 CRUD/事务骨架，无业务依赖）；SQLiteStore 拆为「UFPStorage 通用 GRDB 引擎骨架 + App 层薄装配」（后者继续 conform Domain 协议）。Migrator 业务 schema（v1-v13+全局）、DatabaseManager 业务扩展（SecurityManager 适配/VaultDatabaseSwitcher conform/countPages/L10n/AppConstants）留 App 层，setup 时注入。`AnyPageStoreCapabilities` 等业务协议**不物理下沉**，留在 Domain 层。
**影响**: `Packages/UFPStorage/Sources/UFPStorage/Engine/` 新增 GenericDatabaseManager/GenericSchemaMigrator/GenericSQLiteEngine；App 层 DatabaseManager 保留业务扩展、Migrator 保留业务 schema、SQLiteStore 改为基于通用引擎的薄装配层。
**后果**: UFPStorage 保持「与业务完全无关」的通用底座定位；分层方向正确；SQLiteStore/DatabaseManager 依赖从直接 GRDB 收敛为依赖 UFPStorage 通用引擎。详见 `Docs/Architecture/2026-10-11-ufpstorage-downstream-design.md`。

## ADR-014: Google 认证统一采用全平台 AppAuth

**日期**: 2026-11-18
**状态**: 已实施
**背景**: 跨平台扩展 Phase 1（Catalyst→原生 macOS）发现阻塞项——GoogleSignIn-iOS xcframework 仅支持 iOS/macCatalyst/tvOS，**不支持原生 macOS（AppKit）**；且 `GoogleAuthStrategy.signIn(presenting: UIViewController)` 依赖 UIKit（原生 macOS 无 `UIViewController`）。而 CROSS_PLATFORM_EXPANSION.md 要求认证方案先行落地。
**决策**: 采用**「统一 A：全平台 AppAuth」**——iOS 与 macOS 统一改用 **AppAuth-iOS** v3.0.0（`OIDAuthorizationService` + PKCE）实现 Google OIDC 登录，替代 `GIDSignInProvider`。本地 opensrc 已克隆 AppAuth-iOS（`platforms` 含 `.macOS(.v12)`，原生支持 AppKit）。`GoogleSignInProviding` 协议签名改为跨平台锚点 `ASPresentationAnchor`（iOS=UIWindow / macOS=NSWindow）；新增 `AppAuthGoogleProvider`，iOS 取 `UIWindow.rootViewController`、macOS 传 `NSWindow` 呈现，自动生成 state/nonce/PKCE(S256)，产出与 GIDSignIn 一致的 `idToken`（后端多 audience 验签契约不变）。
**影响**: `Config/project.yml.template` 的 `GoogleSignIn` 改为 `AppAuth`；`Config/opensource_dependencies.yml` 移除 GoogleSignIn 及其 8 个传递依赖（app-check/GoogleUtilities/gtm-session-fetcher/GTMAppAuth/interop/ocmock/promises），AppAuth-iOS 升级为直接依赖；移除 AppWindowSceneDelegate 中的 GIDSignIn 回调转发（该文件已于 Phase 1 任务 2 整文件删除；AppAuth 经 ASWebAuthenticationSession 自动处理回跳）；新增 `AppAuthGoogleProvider.swift`、扩展 `FeatureConstants.GoogleConfig`（OIDC 端点/scope 常量）、`CrossPlatform.swift` 增加 macOS 锚点分支。
**后果**: iOS/macOS/watchOS 三平台编译通过，GoogleAuthStrategyTests 全绿；解除原生 macOS 升级的认证阻塞项；安全审计白名单新增 `accounts.google.com`/`oauth2.googleapis.com` 公开 OIDC 端点。详见 `Docs/Architecture/CROSS_PLATFORM_EXPANSION.md` §6.3 任务 0。

## ADR-015: Phase 0 IDL 契约层收缩交付 + Skip 转译不采用

**日期**: 2026-11-18
**状态**: 已实施
**背景**: 跨平台扩展 Phase 0（IDL 契约层 + Skip POC）原计划"提取 40+ Swift 协议为 Protobuf IDL、iOS 协议对齐为 `*Contract`、`toProto()` 接线 SwiftProtobuf runtime、Skip POC 实转译"（4-6 周）。审查发现两处高成本/高风险点：① 协议对齐与 `toProto()` 依赖 SwiftProtobuf runtime，需克隆 swift-protobuf 到 opensrc + 接入 project.yml + 生成代码入 target，且生成代码依赖 `@MainActor AuthStrategy` 改造，成本与离线治理负担大；② Skip.tools 全面转译需 Android SDK（当前机缺失 adb/JAVA_HOME 失效），且 Skip 对 GRDB（SQLite C 桥接）与 AppAuth（Objective-C/AppKit）**不可转译**，须 Android 侧替换，抵消"一份代码转多平台"收益。
**决策**: **收缩 Phase 0 交付范围**——IDL 契约层止于 **proto 契约文件 + gen.sh 生成脚本**（生成代码 gitignore 不入库、不接线 runtime、不协议对齐）；**Skip.tools 不全面采用**，Phase 2（Android）改用 **KMP/手写重写 + IDL 契约复用**。
**影响**: 新增 `Docs/Contracts/zhiyu/domain/{common,auth,knowledge}.proto`、`Docs/Contracts/README.md`、`Docs/Contracts/skip-poc-report.md`、`Tools/contracts/gen.sh`；`Config/opensource_dependencies.yml` 登记 swift-protobuf（integration: brew，protoc 生成插件）；`.gitignore` 忽略 `Sources/Domain/Contracts/Generated/`；从 git 移除任务 1 初版提交的 3 个 `.pb.swift`（未接线、不可编译的死文件）。
**后果**: Phase 0 交付物为语言无关的 proto 契约 + 生成脚本（按需 `bash Tools/contracts/gen.sh` 再生 `.pb.swift`）；Skip 评估结论记录于 skip-poc-report.md；Phase 1（macOS 原生升级）前置条件中"Phase 0 完成"以收缩版为准（契约层就位，不阻塞 macOS 升级）。swift-protobuf 与 Skip 选型经 USER 确认。

## ADR-016: Mac Catalyst 升级为原生 macOS target

**日期**: 2026-11-19
**状态**: 已实施
**背景**: ZhiYuMac 此前基于 **Mac Catalyst**（`platform: iOS` + `SUPPORTS_MACCATALYST`），以 UIKit 子集运行于 macOS。Catalyst 存在窗口/菜单/拖放/键盘等桌面体验与沙箱能力受限，且随 iOS SDK 演进维护成本上升。跨平台扩展 Phase 1（见 CROSS_PLATFORM_EXPANSION.md §6.3）决定升级为原生 macOS target（`platform: macOS`，deploymentTarget 27.0），获得原生 AppKit 体验。前置：Phase 0 契约层就位、ADR-014 全平台 AppAuth 迁移解除认证阻塞项。
**决策**: **ZhiYuMac 从 Mac Catalyst 升级为原生 macOS target**——`project.yml` 的 `ZhiYuMac` 改 `platform: macOS`，删除 `SUPPORTS_MACCATALYST`/`SDKROOT: iphoneos`/`TARGETED_DEVICE_FAMILY: 2`；整文件删除未接入死代码 `AppWindowSceneDelegate.swift`（Catalyst 手动建窗逻辑，原生 macOS 不编译）；清理 20 处 `#if targetEnvironment(macCatalyst)` 分支（原生 macOS 下 `os(iOS)` 为假自动排除，直接删除）；Shared/Features 层 UIKit 改用跨平台抽象或 AppKit（`UIPasteboard`→`PasteboardProtocol`、`UIApplication` scene 查询→`connectedScenes` 抽象等）；`MacInfo.plist` 删除 UIKit 专属键（`UIApplicationSceneManifest`/`UILaunchScreen`/`UIUserInterfaceStyle`/`NSSupportsLiveActivities`）；保留 `LSApplicationCategoryType`。
**影响**: `ZhiYuMac` 变更为原生 macOS target；删除 AppWindowSceneDelegate（-102 行）；清理 Catalyst 分支（-224 行），残留 10 处全在 `Platforms/iOS`（合法保留）；Bridging Header 的 `#if !TARGET_OS_MACCATALYST` 改 `#if TARGET_OS_IOS`（避免原生 macOS 误编 iOS 专属头）；新增跨平台 Pasteboard 抽象（`CrossPlatform.swift` 的 `AppPasteboard`）。
**后果**: iOS/macOS/watchOS **三平台编译通过**（`make ios && make mac && make watch`）；完整静态分析全绿（22 项门禁 + 编译告警清零）；SPM 全包单测通过；App 单元测试 2601 用例非快照全过（快照失败为既有基线漂移，台账记录）；原生 macOS 获得原生窗口/菜单/拖放体验。详见 `Docs/Architecture/CROSS_PLATFORM_EXPANSION.md` §6.3。

## ADR-017 离线 3D 图谱渲染由 UFPDesignSystem 封装

2026-12-10。iOS 与 macOS 共用 `3d-force-graph` v1.80.3，通过 `Bundle.module` 加载图谱资源。SwiftUI 业务只接触 Swift 节点、边、交互状态与回调。包内维护 WebKit 生命周期和相机同步，智宇侧负责页面关联、筛选与详情导航。适配包已通过单测，双端 App 视觉验收待完成。

## ADR-018: ZhiYuFeatures 物理包定位为迁移期占位（P1-11 文档对齐）

**日期**: 2026-12-11
**状态**: 已实施（文档对齐）
**背景**: 2026-12-11 设计与代码审计 P1-11 发现：`Packages/ZhiYuFeatures/` 物理包仅 76 行空壳（3 个返回 "Ready" 字符串的模块入口类），全仓 0 处 import；而规范声称的 L2 业务功能层实际由主 target 内 `Sources/Features/`（约 300 文件 / 5.9 万行）承载。`Docs/Architecture/LAYERING_L0_L3.md` 与 `HIGH_LEVEL_DESIGN.md` 将 `Packages/ZhiYuFeatures/` 描述为 L2 物理路径，名实不符，误导后续开发按包路径定位业务代码。
**决策**: **确认 `Packages/ZhiYuFeatures/` 为渐进式迁移占位包，不做立即迁移**。理由：① `Sources/Features/` 内业务代码与主 target 强耦合（@Dependency 键、ViewFactory 注册、Bridging Header），一次性物理迁移属大规模重构，风险/收益不匹配当前阶段；② 分层红线（单向依赖、L10n、Token、去魔鬼化）当前由 `Sources/Features/` 目录内门禁保障（audit-arch-dependency 按物理目录分层），占位包不破坏红线；③ 迁移决策留待跨平台扩展（KMP/原生 macOS 分型）真正需要包级隔离时再执行。
**影响**: `Docs/Architecture/LAYERING_L0_L3.md` 与 `HIGH_LEVEL_DESIGN.md` 的 L2 行增加"迁移期占位"标注，指明当前 L2 业务代码物理位于 `Sources/Features/`；占位包 3 个模块入口保留作为迁移锚点。
**后果**: 文档与物理现实对齐；审计 P1-11 由"未解决"转为"已解决（文档对齐）"；后续若启动 L2 物理迁移，以本 ADR 为基线另立迁移 ADR。
