# 智宇 (KM) 详细测试用例库

本文档列出了系统的关键测试用例，涵盖单元测试 (Unit) 和集成测试 (Integration)，用于保证系统的核心功能稳定性。

---

## 0. SPM 本地 Package 单元测试矩阵 (Package Test Matrix)

| 包/模块 (SPM Package) | 测试套件 (Test Suite) | 测试场景 | 命令行执行命令 | 优先级 |
| :--- | :--- | :--- | :--- | :--- |
| **UFPCore** | `UFPCoreTests` | `ServiceContainer` 并发线程安全、未注册断言、`Logger` 格式、`NetworkConstants` RFC 常量回归、`SSRFGuard` IPv6 环回检测 | `swift test --package-path Packages/UFPCore` | P0 |
| **UFPStorage** | `UFPStorageTests` | `SQLiteStore` GRDB 封装逻辑与 `StorageConstants` 完整性 | `swift test --package-path Packages/UFPStorage` | P0 |
| **UFPDesignSystem** | `UFPDesignSystemTests` | `Spacing` Token 矩阵与 `Bundle.module` 资源包装载 | `swift test --package-path Packages/UFPDesignSystem` | P1 |
| **ZhiYuDomain** | `ZhiYuDomainTests` | `PromptConstants` 限额约束与 `MemoryEngineProtocol` 契约存根 | `swift test --package-path Packages/ZhiYuDomain` | P0 |
| **ZhiYuAICore** | `ZhiYuAICoreTests` | XML 沙箱转义、越狱拦截、`ContextReranker` 降噪重排与热切换 | `swift test --package-path Packages/ZhiYuAICore` | P0 |
| **ZhiYuFeatures** | `ZhiYuFeaturesTests` | AI / Knowledge / Insight 垂直业务模块入口与状态装载 | `swift test --package-path Packages/ZhiYuFeatures` | P1 |

### 测试结构度量指标（CI 门禁）

`Tools/CI/audit-test-structure.py` 在 `make audit` 中强制校验 6 项指标。

> **基线对比**：2026-09-07 重构前基线见 `test-structure-baseline.md`（4 项未达标）。
> 下表为重构后目标值，运行 `make audit` 获取最新实际度量值。

| 指标 | 重构后目标值 | 阈值 | 说明 |
| :--- | :--- | :--- | :--- |
| `directory_alignment_rate` | 1.0 | ≥ 0.95 | `Tests/Unit/` 子目录与架构层级/功能域对齐率 |
| `spm_test_coverage_ratio` | 0.80 | ≥ 0.80 | SPM 包测试用例占 SPM 相关测试总用例比例 |
| `test_source_file_ratio` | 0.90 | 0.5–1.5 | 测试文件与源文件比例 |
| `median_cases_per_file` | 7 | 5–20 | 每文件用例数中位数 |
| `oversized_file_ratio` | 0.003 | < 0.05 | 用例数 > 50 的文件比例 |
| `empty_file_ratio` | 0.0 | = 0.0 | 空测试文件比例（Mock/Helper 文件豁免） |

---

## 1. 核心存储与检索 (AppStore & Logic)

| 用例 ID | 模块 | 测试场景 | 预期结果 | 优先级 |
| :--- | :--- | :--- | :--- | :--- |
| TC-STR-01 | AppStore | 页面创建与持久化 | 创建页面后，重启 App 或清空内存，页面数据应能从 SQLite 正确恢复。 | P0 |
| TC-STR-02 | AppStore | 数据完整性校验 | 修改数据库文件（模拟篡改），App 启动时应识别并提示错误。 | P1 |
| TC-SRC-01 | Search | 短词硬匹配 (如 "3D") | 搜索 4 字符以下短词时，标题包含该词的页面应排在最前，过滤无关语义结果。 | P0 |
| TC-SRC-02 | Search | 语义混合搜索 | 输入复杂句子，语义相似度 > 0.88 的相关页面应正确召回。 | P1 |

---

## 2. AI 助手与处理流 (AI & Ingest)

| 用例 ID | 模块 | 测试场景 | 预期结果 | 优先级 |
| :--- | :--- | :--- | :--- | :--- |
| TC-AI-01 | LLMService | 语义摘要生成 | 提供 500 字以上文本，AI 应在 10s 内返回结构化的 Markdown 摘要。 | P0 |
| TC-AI-02 | LLMService | 发送风险与并发 | 高频点击多个 AI 功能，系统应能正确排队或取消旧任务，不崩溃且 UI 不卡顿。 | P0 |
| TC-SYN-01 | Synthesis | JSON 语法缺失自愈解码 | LLM 返回缺失尾部括号或包含多余逗号的 JSON 时，`JSONRepairProcessor` 应能 100% 自动修正并生成可交互试题。 | P0 |
| TC-SYN-02 | Synthesis | `[[页面标题]]` 防转义与双向跳转 | 合成文本中的双括号不被转义为 `\[\[`，且点击 `[[页面标题]]` 能够正确触发 `Router` 导航跳转。 | P0 |
| TC-SYN-03 | Synthesis | Prompt 调控指令多语言净化 | 包含 `【篇幅要求】` 等调控参数输入时，输出的标题与正文中严禁泄露调试前缀字串。 | P0 |
| TC-ING-01 | IngestSvc | 网页抓取与 Markdown | 输入标准 URL，系统应能提取正文并转换为干净的 Markdown 格式。 | P1 |
| TC-ING-02 | IngestSvc | 多格式兼容性 | 导入包含代码块和表格的文档，渲染器应能保持结构完整。 | P1 |
| TC-ING-03 | IngestSvc | 级联式多源抓取及付费墙绕过 | 抓取具备防爬限制或付费墙的科学与新闻网页，自动通过 6 级回退策略抓取到干净正文，耗时 < 5.0s。 | P1 |

---

## 3. 导航与交互 (UI & UX)

| 用例 ID | 模块 | 测试场景 | 预期结果 | 优先级 |
| :--- | :--- | :--- | :--- | :--- |
| TC-NAV-01 | Navigation | [[WikiLink]] 跳转 | 在正文点击维基链接，应准确跳转到对应详情页并进入导航栈。 | P0 |
| TC-NAV-02 | Navigation | 深度链接捕获 | 通过 `wikilink://` 协议打开 App，应自动跳转至指定页面。 | P1 |
| TC-UI-01 | Dashboard | 每日闪念更新 | 知识库内容更新后，点击刷新，Daily Recap 应基于最新内容重新生成。 | P2 |
| TC-DEE-06 | Navigation | 外置 CLI 触发与 Intent 调度 | 外部 AI 代理通过 Shortcuts/App Intent 发送写入指令时，系统能自动限流（10Hz 阈值内），并静默在后台完成向量化及数据持久化，保持主应用正常响应。 | P1 |

---

## 4. 安全与同步 (Security & Sync)

| 用例 ID | 模块 | 测试场景 | 预期结果 | 优先级 |
| :--- | :--- | :--- | :--- | :--- |
| TC-SEC-01 | Privacy | 生物识别解锁 | 开启隐私模式，进入受保护页面必须通过 FaceID/TouchID 或密码。 | P0 |
| TC-SEC-02 | Crypto | 敏感数据加密 | 存储在磁盘上的”私密”页面内容不应以明文形式出现在 SQLite 文件中。 | P1 |

---

## 5. 3D 图谱引擎 (Graph Engine)

| 用例 ID | 模块 | 测试场景 | 预期结果 | 优先级 |
| :--- | :--- | :--- | :--- | :--- |
| TC-GRF-01 | GraphLayout | 力导向布局计算 | 输入 100+ 节点与边，布局应在 200ms 内收敛，节点不重叠。 | P0 |
| TC-GRF-02 | GraphView | 2D/3D 模式切换 | 切换模式时无崩溃，视图平滑过渡，节点数据保持。 | P0 |
| TC-GRF-03 | GraphCanvas | 缩放与拖拽 | 双指缩放范围 0.5x-4.0x，拖拽不超出边界，手势流畅。 | P1 |
| TC-GRF-04 | GraphClustering | 语义聚类 | 相关页面自动聚合为簇，簇标签准确反映主题。 | P1 |
| TC-GRF-05 | GraphNode | 节点选中与高亮 | 点击节点后显示详情卡片，入/出边高亮，再次点击取消选中。 | P1 |
| TC-GRF-06 | GraphLayout | 孤立节点检测 | 无连接节点的页面应在图谱中显示为孤立点并被洞察系统识别。 | P2 |

方案 A 的回归用例按职责归属组织。

| 用例 | 测试入口 | 验证内容 |
|---|---|---|
| TC-GRF3D-01～05 | `Graph3DDeepTests` 对应编号方法 | 空集、去重、自环、悬空引用、标题编码及筛选后的选中态 |
| TC-GRF3D-06～08 | `Graph3DRendererTests` 对应编号方法 | 非法消息、就绪前缓存、生命周期和进程恢复 |
| TC-GRF3D-09～11 | `Graph3DDeepTests` 对应编号方法 | 大图构建、控件与检查卡渲染、多语言文案 |
| TC-GRF3D-12 | `GraphTests.testGraph3DControlsCanBeRestoredAndDismissed` 已编写；双端视觉验收待执行 | 紧凑和宽屏下筛选、选中、相机复位、全屏退出与遮挡检查 |
| TC-GRF3D-13 | `Graph3DRendererTests.testTC_GRF3D_13_FirstFrameRenderedEventContract` | 宿主页 `rendered` 事件与桥接常量一致，事件可解析并触发首帧回调（加载占位收起） |
| TC-GRF3D-14 | `Graph3DRendererTests.testTC_GRF3D_14_FirstFrameBudgetGuards` | 首帧预算与视觉常量约束：球体首帧低分段、首帧后升级高分段防棱角且不被筛选降级、缩短 warmup、粒子延后启用、材质分帧、辉光层已移除与曲率连线 |

---

## 6. 插件沙箱 (Plugin Sandbox)

| 用例 ID | 模块 | 测试场景 | 预期结果 | 优先级 |
| :--- | :--- | :--- | :--- | :--- |
| TC-PLG-01 | PluginRegistry | 插件加载与卸载 | `onLoad` 和 `onUnload` 生命周期完整执行，资源正确释放。 | P0 |
| TC-PLG-02 | Interception | preProcess 拦截 | 插件修改内容后，入库数据为处理后版本，原始内容不被覆盖。 | P0 |
| TC-PLG-03 | Sandbox | 插件崩溃隔离 | 单个插件 `preProcess` 抛出异常时，主程序不崩溃，插件被自动熔断。 | P0 |
| TC-PLG-04 | Permissions | 权限白名单 | 插件尝试执行未声明权限的操作时被拦截，记录操作日志。 | P1 |
| TC-PLG-05 | Interception | postProcess 渲染 | 插件在渲染前修改内容后，UI 显示处理后的 Markdown。 | P1 |
| TC-PLG-06 | Market | 插件安装与更新 | 从市场安装插件后自动激活，版本更新后 `onLoad` 重新触发。 | P2 |

---

## 7. 安全金库 (Security Vault)

| 用例 ID | 模块 | 测试场景 | 预期结果 | 优先级 |
| :--- | :--- | :--- | :--- | :--- |
| TC-VLT-01 | VaultService | 金库锁定/解锁 | 锁定后 SQLite 连接关闭，内存缓存清空；FaceID 解锁后恢复访问。 | P0 |
| TC-VLT-02 | Privacy | #private 内容模糊 | 隐私模式下标记 `#private` 的页面在列表中显示高斯模糊，不显示摘要。 | P0 |
| TC-VLT-03 | VaultService | 后台自动锁定 | App 切换至后台后，金库在设定时间内自动锁定。 | P1 |
| TC-VLT-04 | SecurityMgr | 文件完整性校验 | 外部篡改数据库文件后，HMAC-SHA256 校验失败并提示用户。 | P1 |
| TC-VLT-05 | Audit | 敏感操作审计 | 删除金库、修改安全设置等操作被完整记录，日志不可被插件篡改。 | P2 |
| TC-VLT-06 | SecurityMgr | 物理多Vault并发热切换 | 验证在多线程高并发读写WAL事务以及桌面小组件/后台同步竞争下，金库物理热插拔切换不会发生死锁与读写冲突。 | P1 |

---

## 8. macOS 专项测试用例

| 用例 ID | 模块 | 测试场景 | 预期结果 | 优先级 |
| :--- | :--- | :--- | :--- | :--- |
| TC-MAC-01 | MenuBar | 顶栏菜单交互 | 验证在 macOS 下顶栏“文件”、“编辑”、“AI 实验室”等系统原生菜单存在且可被键盘快捷键呼出。 | P1 |
| TC-MAC-02 | Keyboard | 全局快捷键响应 | 验证使用 `Cmd + N` 快速新建卡片，`Cmd + F` 触发全局混合检索，功能完全对齐。 | P1 |

---

## 9. watchOS 平台专项测试用例

| 用例 ID | 模块 | 测试场景 | 预期结果 | 优先级 |
| :--- | :--- | :--- | :--- | :--- |
| TC-WAT-01 | Recorder | watchOS 语音笔记录入 | 验证手表端离线录制音频后，系统能生成本地缓存，并在 WCSession 重新连线时自动离线传输。 | P1 |
| TC-WAT-02 | Sync | 笔记卡片微缩缓存同步 | 验证手表端离线阅读列表从 iPhone 缓存拉取，支持 50+ 最热卡片热离线极速阅读。 | P1 |
| TC-WAT-03 | Capability | watchOS 能力降级校验 | 验证运行时模型编译、安全存储、生物识别鉴权等 Stub 返回符合预期的降级安全值或抛出指定异常。 | P1 |

---

## 9.5 iOS 静态小组件与 Deep Link 专项测试用例

| 用例 ID | 模块 | 测试场景 | 预期结果 | 优先级 |
| :--- | :--- | :--- | :--- | :--- |
| TC-WID-01 | Widget | 桌面小组件卡片刷新 | 验证 `KnowledgeStatsWidget` 的 Small, Medium, Large 卡片计算策略生成正常，对未来指定刷新节点精确断言。 | P0 |
| TC-WID-02 | Widget | 小组件 Timeline 数据源检索 | 验证 Widget 刷新时能够正常拉起数据并生成 `WidgetEntry`，且时间轴策略返回 `.atEnd`。 | P0 |
| TC-DEE-05 | Navigation | 小组件 Deep Link 容灾解析 | 验证主应用对于 `zhiyu://create` 快捷创建 and `zhiyu://search` 空白搜索参数的 Deep Link 具备高宽限安全解析与 Tab 降级。 | P0 |

---

## 10. TC → XCTest 映射表

| 文档用例 ID | XCTest 类 | XCTest 方法 |
| :--- | :--- | :--- |
| TC-STR-01 | `AppStoreStorageTests` (Tests/Unit/App/AppStoreStorageTests.swift) | `testAddPage`, `testUpdatePage`, `testDeletePage` |
| TC-STR-02 | `DatabaseNotificationNameTests` (Tests/Unit/Infrastructure/StorageAndNetworkDeepTests.swift) | `testDatabaseIntegrityCheckFailedNotificationName`, `testPostDatabaseIntegrityCheckFailedNotification` |
| TC-SRC-01 | `SearchPerformanceTests` (Tests/Performance/SearchPerformanceTests.swift) | `testFTS5SearchPerformance` |
| TC-SRC-02 | `SearchPerformanceTests` (Tests/Performance/SearchPerformanceTests.swift) | `testVectorRetrievalPerformance` |
| TC-AI-01 | `AISynthesisServiceDeepTests` (Tests/Unit/Features/AISynthesisServiceDeepTests.swift) | `testSummarizeNormalTextReturnsCleanedMarkdown`, `testSummarizeOverlongContentTruncatedTo8000Chars` |
| TC-AI-02 | `ChatStoreStreamErrorTests` (Tests/Unit/Features/AI/ChatStoreStreamErrorTests.swift) | `testCancelCurrentRequestCleansState` |
| TC-ING-01 | `WebScraperProcessorChainTests` (Tests/Unit/Infrastructure/WebScraperProcessorChainTests.swift) | `testJinaHandlerReturnsMarkdownOnSuccess`, `testGooglebotHandlerReturnsMarkdownOnSuccess` |
| TC-ING-02 | `KnowledgeIngestPipelineTests` / `MarkdownProcessorTests` (Tests/Unit/Domain/、Tests/Unit/Infrastructure/) | `testProcess_withTableMarkdown_keepsTableContent`, `testParse_codeBlock`, `testParse_codeBlock_noLanguage` |
| TC-ING-03 | `WebScraperProcessorTests` (Tests/Unit/Infrastructure/WebScraperProcessorTests.swift) | `testPaywallDirectBypass`, `testCascadeGrabDisasterRecovery` |
| TC-NAV-01 | `ZhiYuUITests` (Tests/UI/ZhiYuUITests.swift) | `testPageLinkNavigation` |
| TC-NAV-02 | `DeepLinkTests` (Tests/Unit/Core/DeepLinkTests.swift) | `testHandleURL_ValidSchemes` |
| TC-UI-01 | `AIInsightStoreTests` (Tests/Unit/Features/AI/AIInsightStoreTests.swift) | `testGenerateDailyRecapForceRefresh`, `testGenerateDailyRecapNoCrash` |
| TC-SEC-01 | `VaultSecurityTests` (Tests/Unit/Core/VaultSecurityTests.swift) | `testAuthenticateWithBiometricsSuccess`, `testAuthenticateWithBiometricsFailure` |
| TC-SEC-02 | `KnowledgeRepositoryTests` (Tests/Unit/Infrastructure/KnowledgeRepositoryTests.swift) | `testPrivatePageContentIsEncryptedInDB` |
| TC-GRF-01 | `GraphLayoutEngineTests` (Tests/Unit/Infrastructure/GraphLayoutEngineTests.swift) | `testLayoutMultiplePagesCreatesNodesForAll`, `testLayoutNodePositionsAreDistinct` |
| TC-GRF-02 | `GraphViewAnd3DRenderingTests` (Tests/Unit/Features/Knowledge/GraphViewAnd3DRenderingTests.swift) | `testGraphViewModel_ModeToggles` |
| TC-GRF-03 | `GraphUITests` (Tests/UI/GraphUITests.swift) | `testGraphZoomControls` |
| TC-GRF-04 | `GraphClusteringServiceTests` (Tests/Unit/Features/Knowledge/GraphClusteringServiceTests.swift) | `testCluster_sufficientEmbeddings_producesClusters`, `testCluster_inconsistentDimensions_handlesGracefully` |
| TC-GRF-05 | `GraphViewModelTests` (Tests/Unit/Features/Knowledge/GraphViewModelTests.swift) | `testSetSelectedNodeID` |
| TC-GRF-06 | `GraphLayoutEngineTests` (Tests/Unit/Infrastructure/GraphLayoutEngineTests.swift) | `testLayoutIsolatedNodeHasNoEdges` |
| TC-PLG-01 | `PluginSandboxTests` (Tests/Unit/Infrastructure/PluginSandboxTests.swift) | `testLoadPluginRegistersAndCallsOnLoad`, `testUnloadPluginRemovesAndCallsOnUnload` |
| TC-PLG-02 | `PluginSandboxTests` (Tests/Unit/Infrastructure/PluginSandboxTests.swift) | `testInterceptionPluginIsRegisteredAsInterceptor` |
| TC-PLG-03 | `PluginSandboxTests` (Tests/Unit/Infrastructure/PluginSandboxTests.swift) | `testPluginExceptionDoesNotCrashRegistry` |
| TC-PLG-04 | `PluginFetchPermissionTests` (Tests/Unit/Infrastructure/PluginFetchPermissionTests.swift) | `testAuditFetch_withoutNetworkPermissionThrowsPermissionDenied`, `testAuditFetch_permissionCheckPrecedesDomainCheck` |
| TC-PLG-05 | `PluginLoadUnloadTests` (Tests/Unit/Infrastructure/PluginLoadUnloadTests.swift) | `testWordCounterPostProcess`, `testLinkPreviewPostProcess` |
| TC-PLG-06 | `PluginMarketServiceTests` (Tests/Unit/Infrastructure/PluginMarketServiceTests.swift) | `testDownloadPluginSuccess`, `testDownloadPluginWithIDMismatchSuccess` |
| TC-VLT-01 | `VaultSecurityTests` (Tests/Unit/Core/VaultSecurityTests.swift) | `testLockSetsIsLockedToTrue`, `testLockUnlockCycle` |
| TC-VLT-02 | 无对应自动化测试（需求场景：`#private` 页面内容高斯模糊展示） | — |
| TC-VLT-03 | `VaultSecurityTests` (Tests/Unit/Core/VaultSecurityTests.swift) | `testMultipleLockCallsStayLocked` |
| TC-VLT-04 | `SecurityIntegrityTests` (Tests/Unit/Core/SecurityIntegrityTests.swift) | `testHMACCalculationAndVerification`, `testIntegrityFailureOnTamper` |
| TC-VLT-05 | `StorageRecordsTests` (Tests/Unit/Infrastructure/StorageRecordsTests.swift) | `testAuditLogRecord_databaseTableName_isAuditLogs`, `testAuditLogRecord_initWithCustomValues_storesProperties` |
| TC-VLT-06 | `MultiVaultSwitchTests` (Tests/Integration/MultiVaultSwitchTests.swift) | `testConcurrencyVaultSwitchingStability`, `testVaultSwitchingNotificationBroadcasting` |
| TC-MAC-01 | 无对应自动化测试（需求场景：macOS 顶栏系统原生菜单） | — |
| TC-MAC-02 | 无对应自动化测试（需求场景：macOS 全局键盘快捷键） | — |
| TC-WAT-01 | `WatchSyncTests` (Tests/Platforms/WatchSyncTests.swift) | `testWatchVoiceRecorderSync` |
| TC-WAT-02 | `WatchSyncTests` (Tests/Platforms/WatchSyncTests.swift) | `testWatchMicroRecapCacheSync` |
| TC-WAT-03 | `WatchPlatformTests` (Tests/Platforms/WatchPlatformTests.swift) | `testWatchModelCompilerThrows`, `testWatchSecurityScopedStorageStub`, `testWatchBiometricAuthProviderInterface` |
| TC-WID-01 | `KnowledgeStatsWidgetTests` (Tests/Unit/Platforms/KnowledgeStatsWidgetTests.swift) | `testKnowledgeStatsEntryWithWidgetModels`, `testKnowledgeStatsEntryConfiguration` |
| TC-WID-02 | `KnowledgeStatsWidgetTests` (Tests/Unit/Platforms/KnowledgeStatsWidgetTests.swift) | `testWidgetRefreshIntervalDefinition` |
| TC-DEE-05 | `DeepLinkTests` (Tests/Unit/Core/DeepLinkTests.swift) | `testHandleURL_WidgetSpecificDeepLinks` |
| TC-DEE-06 | `DeepLinkTests` (Tests/Unit/Core/DeepLinkTests.swift) | `testHandleURL_RateLimiterBypassAndBlock` |
| TC-CONCURRENCY-01 | `AppConfigTests` (Tests/Unit/Core/AppConfigTests.swift) | `testAppConfigConcurrentReadSafety` |
| TC-CONCURRENCY-02 | `ByteFormatterFormattingTests` (Packages/UFPCore/Tests/UFPCoreTests/ByteFormatterFormattingTests.swift) | `testConcurrentFormatSafety` |
| TC-CONCURRENCY-03 | `LocalizedTests` (Tests/Unit/Core/LocalizedTests.swift) | `testConcurrentLanguageReadingAndCacheReset` |
| TC-LEGACY-01 | `ShareSheetPresenterTests` (Tests/Unit/Platforms/ShareSheetPresenterTests.swift) | `testShareSheetProtocol_InvocationWithItems_Succeeds`, `testShareSheetProtocol_InvocationWithEmptyItems_DoesNotFail` |
| TC-LEGACY-02 | `MermaidCrossPlatformRenderingTests` (Tests/Unit/Shared/UIComponents/MermaidCrossPlatformRenderingTests.swift) | `testGenerateMermaidHTML_ForIOS_IncludesViewportAndNeutralTheme`, `testGenerateMermaidHTML_ForMacOS_IncludesDarkThemeAndExtraStyle`, `testGenerateMermaidHTML_EscapesSpecialCharactersSafely` |

> 提示：本映射表覆盖的用例已与系统 XCTest 自动化测试防线（Tests/）对齐；标注"无对应自动化测试"的用例为纯需求/UI 场景，尚未建立对应 XCTest。

## 宽屏工作台 V2（macOS / iPadOS / iOS）测试用例矩阵

- **单元测试**（[WorkspaceV2LayoutTests.swift](file:///Users/constantine/Documents/work/code/projects/ZhiYu/Tests/Unit/Platforms/WorkspaceV2LayoutTests.swift)）：
  - `UT-MAC-01` / `UT-MAC-02`：知识库三栏默认选中、切选、删除当前页自动回退与空库安全处理。
  - `UT-MAC-03`：左侧栏快捷访问（置顶上限截断、最近访问去重倒序、高频标签频次排序）。
  - `UT-MAC-04` / `UT-MAC-05`：搜索双栏键盘游标边界钳制与空结果安全处理。
  - `UT-MAC-06`：任务中心 4-KPI 状态计数与筛选后选中回退。
  - `UT-MAC-08`：`SplitPaneWidthStore` 过窄/过宽极值持久化钳制与缺失 Key 默认值。
  - `UT-MAC-09`：`MermaidSegmentParser` 多块提取与未闭合围栏优雅降级。
  - `UT-MAC-10`：`isWideCanvasLayout` 在 macOS / iPadOS（Regular vs Compact）/ iPhone / watchOS 下的全形态分发断言。
- **macOS UI 自动化测试**（[MacNativeUITests.swift](file:///Users/constantine/Documents/work/code/projects/ZhiYu/Tests/UI_Mac/MacNativeUITests.swift)）：
  - `UI-MAC-01` ~ `UI-MAC-06`：全局底部状态栏可见性、`⌘1`~`⌘6` / `⌘⇧F` / `⌥⌘I` 快捷导航与宽画布三栏/双栏无弹窗切换验收。
  - `UT-MAC-11` ~ `UT-MAC-15`：V3 新增双栏持久化 Key 唯一性校验（`lint` / `tagCloud` / `pluginCenter` 等 8 个工作台分栏无冲突）。
  - `UT-MAC-16`：`IngestGridColumnResolver` 三端响应断点（宽画布 6 列 / Regular 竖屏 5 列 / iPhone Compact 3 列）。
  - `UT-MAC-17`：`SpacingTokenHierarchyTests` 校验桌面端工作台页边距 Token（`homePaddingDesktop = 32`）大于移动端（`homePadding = 16`），防止 Hero 与卡片贴边。

## 折叠屏 / iPhone Duo 适配测试用例矩阵

- **单元测试**（[PlatformTraitsTests.swift](file:///Users/constantine/Documents/work/code/projects/ZhiYu/Tests/Unit/Platforms/PlatformTraitsTests.swift) / [WorkspaceV2LayoutTests.swift](file:///Users/constantine/Documents/work/code/projects/ZhiYu/Tests/Unit/Platforms/WorkspaceV2LayoutTests.swift)）：
  - `UT-DUO-01`：`isWideCanvasLayout(idiom: .iPhone, isCompactWidth: false)` 返回 `true`（展开态启用宽画布），`isCompactWidth: true` 返回 `false`（折叠态保持单栏）。
  - `UT-DUO-02`：`PrefersTabNavigationKey.read(from:)` 在 `userInterfaceIdiom == .phone` 且 `horizontalSizeClass == .regular` 时返回 `true`，在 `.compact` 时返回 `false`。
  - `UT-DUO-03`：动态布局策略（`ContentView` 侧边栏/分栏切换逻辑）在 `.compact` 与 `.regular` 间切换时不丢失 `Router` 当前路由与选定知识库。
  - `UT-DUO-04`：`AdaptiveSplitPane` 在 iPhone 展开态（`.regular`）下使用触控友好固定比例分栏，不渲染 macOS 桌面拖拽热区。
  - `UT-DUO-05`：`SplitPaneWidthStore.resolvedLeadingWidth` 在窄容器（如 `520pt` 三栏并存）下按 `0.44` 上限收敛左栏，防止右栏卡片挤压重叠。
  - `UT-DUO-06`：`Tools/Tests/test_foldable_layout.py` 覆盖 `audit-foldable-layout.py` 全部 7 条 CI 门禁规则（安全区背景、子页导航底色、`.drawingGroup()` 禁用、`TextEditor` 透明底、嵌入式详情页防双层背景、Trait 解耦与分栏比例）。
- **iOS / iPhone Duo 模拟器验收测试**：
  - `UI-DUO-01`：`iPhone Duo` 模拟器折叠态（`.compact`）下呈现单栏导航与抽屉侧边栏，无内容截断。
  - `UI-DUO-02`：展开/旋转至 `.regular` 宽屏态后自动切换 `AdaptiveSplitPane` 双栏工作台（笔记列表+预览 / AI 对话+引用 / 图谱+详情），且当前打开页面保持连续不重置。
  - `UI-DUO-03`：展开态下弹窗（Sheet / Popover）与悬浮胶囊避开屏幕中线折痕区，关键按钮可正常点击。
