# 智宇 (ZhiYu) 全量特性与技术规格清单

> 本文档从 PRODUCT_REQUIREMENTS.md 中拆分，集中列出所有产品特性与技术规格。
> **状态标注图例**：✅ 已上线 · 🚧 开发中（有代码，待完善/验证）· 📋 规划中（有设计文档，待实现）

---

## 1. 核心 AI 特性 (AI Core)

| 特性 | 状态 | 说明 |
| :--- | :--- | :--- |
| **多模型适配 (Adapter Pattern)** | ✅ 已上线 | 支持 OpenAI, DeepSeek, SiliconFlow 及本地 Ollama，通过 `LLMService` 统一协议适配 |
| **智能编译 (Smart Ingest)** | ✅ 已上线 | 自动提取标签、摘要并重构 Markdown 内容，`IngestService` 完整实现 |
| **混合检索 (Hybrid RAG)** | ✅ 已上线 | FTS5+向量 RRF 融合，`RAGOrchestrator` + `EmbeddingManager` 全链路就绪 |
| **离线处理队列 (Ingest Queue)** | ✅ 已上线 | 后台异步处理大文件导入，`IngestQueue` 实现 |
| **端侧模型推理 (On-Device LLM)** | 🚧 开发中 | `OnDeviceLLMSettingsView` 就绪，端侧推理通道需端到端验证 |

## 2. 知识可视化 (Visualization)

| 特性 | 状态 | 说明 |
| :--- | :--- | :--- |
| **3D 动力学图谱** | 待双端验收 | `Graph3DDataBuilder` 构图，`AppGraph3DView` 提供离线 WebGL 渲染、粒子、标签与相机控制 |
| **LOD 渲染优化** | ✅ 已上线 | 基于缩放级别自动调整节点细节，`GraphView` 内置 LOD 逻辑 |
| **语义聚类视图** | 🚧 开发中 | 基础图谱功能完整，自动"领域星云"聚类算法待 AI 接入完善 |
| **3D 图谱洞察面板** | ✅ 已上线 | `toggle-insights` 按钮与洞察内容面板已实现并通过 UI 测试 |

## 3. 跨端深度集成 (Platform Integration)

| 特性 | 平台 | 状态 | 说明 |
| :--- | :--- | :--- | :--- |
| **实时活动 (Live Activity)** | iOS/iPadOS | 🚧 开发中 | ActivityKit 框架桥接已规划，需深度集成验证 |
| **Apple Pencil 双击切换** | iPadOS | 🚧 开发中 | `PlatformCapabilities` 中有协议定义，实现待验证 |
| **Siri Shortcuts 快速记录** | iOS/iPadOS | ✅ 已上线 | 已接入 `L10n.Shortcuts`，支持 Capture、Search、Stats 意图及后台执行 |
| **Spotlight 全局搜索集成** | macOS | 🚧 开发中 | `Infrastructure/Storage/Search/SpotlightService.swift` 存在，集成完整度待验证 |
| **原生多窗口场景** | macOS | ✅ 已上线 | `AppSceneBuilder` 唯一 `#if os` 场景分发，`MacSceneBuilder` 组合主窗口 + Settings + 辅助窗口（profile/plan/plugins/notebook-hub） |
| **原生菜单栏** | macOS | ✅ 已上线 | `MacMenuCommands`：⌘N 新建页面、⌘P 命令面板（Router 驱动）、⌃⌘S 侧边栏、帮助 |
| **原生登录布局** | macOS | ✅ 已上线 | `AuthView` 依据运行时 `interfaceIdiom == .mac` 分派桌面布局，登录逻辑与区域/翻转状态跨布局单一来源 |
| **watchOS 语音笔记** | watchOS | ✅ 已上线 | 平台降级 Stub 与跨端 WCSession 离线同步队列已单元测试全面覆盖 (TC-WAT-01, TC-WAT-03) |
| **表盘 Complications** | watchOS | ✅ 已上线 | 快捷点击载荷编解码与 50+ 最热卡片微缩缓存同步已单元测试覆盖 (TC-WAT-02) |
| **桌面静态小组件 (Static Widget)** | iOS/iPadOS | ✅ 已上线 | 支持 Small, Medium, Large 尺寸，展示知识总量与新增量，全面打通 `zhiyu://create` 快捷新建与 `zhiyu://search` 容灾 Deep Link (TC-WID-01 ~ TC-WID-03) |

## 4. 安全与隐私 (Security)

| 特性 | 状态 | 说明 |
| :--- | :--- | :--- |
| **生物识别金库 (FaceID/TouchID)** | ✅ 已上线 | `VaultStorageSecurityService` + `KeychainService` 完整实现 |
| **隐私模式（高斯模糊）** | ✅ 已上线 | `#private` 标签触发模糊处理，`SettingsStore.isPrivacyModeEnabled` 实现 |
| **纯本地优先存储** | ✅ 已上线 | SQLite + `SQLiteStore` Actor，无强制云同步 |
| **数据库静态加密** | 📋 规划中 | SQLCipher 方案尚未集成（见安全审计高风险项） |
| **端到端加密 CloudKit 同步** | 📋 规划中 | CKRecord 加密策略文档和实现均缺失 |

## 5. 协作与生产力生态 (Collaboration & Ecosystem)

| 特性 | 状态 | 说明 |
| :--- | :--- | :--- |
| **实时协作 (CollaborationService)** | 🚧 开发中 | `CollaborationService` 存在，UI 仅为示意占位。需落地 MultipeerConnectivity 的 LWW 冲突收敛引擎 |
| **插件市场 (Plugin Market)** | 📋 规划中 | 架构组已输出 `PLUGIN_MARKET_HLD.md`，核心 UI 与 JavaScriptCore 沙盒网关待实现 |
| **命令面板 (Cmd+K)** | ✅ 已上线 | `CommandPaletteView` 全局快捷键已集成，⌘P 已迁移至 Router（`router.showCommandPalette`），macOS 由 `MacMenuCommands` 注册 ⌘P 快捷键 |
| **撤销/重做** | ✅ 已上线 | 系统 `UndoManager` 全库操作历史支持多级回退 |

## 6. 知识维护与质量 (Maintenance & Quality)

| 特性 | 状态 | 说明 |
| :--- | :--- | :--- |
| **健康检查 (Lint)** | ✅ 已上线 | 断链/孤岛/循环引用检测，`LintService` 完整实现 |
| **勋章/游戏化系统** | 🚧 开发中 | `MedalService.swift` 已实现核心逻辑（`Sources/Features/Insight/MedalWall/Service/`），需补充触发逻辑和奖励 UI 面板 |
| **操作日志 (Activity Log)** | ✅ 已上线 | `LogEntry` 记录全类型操作，`LogView` 可视化追溯（`Sources/Features/Insight/Log/View/`） |

## 7. 多模态采集 (Multi-Modal Ingest)

| 特性 | 状态 | 说明 |
| :--- | :--- | :--- |
| **OCR 扫描** | ✅ 已上线 | Vision 框架 OCR，`ingest.ocr` 按钮就绪，通过 UI 测试 |
| **语音笔记** | ✅ 已上线 | 10+ 语言实时转写，`SpeechServiceProtocol` 实现 |
| **PDF 解析** | ✅ 已上线 | 原生 PDF 读取与结构化提取，`PDFReaderView` + `PDFServiceProtocol` 完整实现 |
| **手动录入 (Manual Entry)** | ✅ 已上线 | `ingest.manual` 按钮与表单完整，通过 UI 测试 |
| **高级导出 (PPTX/Word)** | 📋 规划中 | 将基于 Markdown AST 结构化树生成，尚未集成导出库 |

## 8. 空间计算 (Spatial Computing)

| 特性 | 状态 | 说明 |
| :--- | :--- | :--- |
| **Vision Pro 空间视图** | 🚧 开发中 | `VisionProSpatialView.swift` 仅提供降级 2D 占位，需引入 RealityKit 落地 3D 图谱空间交互 |

## 9. 软件规格 (Specifications)

*   **存储引擎**：SQLite 3.35.0+（WAL 模式）。
*   **向量引擎**：基于 Accelerate 框架的余弦相似度计算（`VectorStore`）。
*   **UI 框架**：SwiftUI 100% 原生（iOS 27+ API 优先）。
*   **最低支持**：iOS 27.0+, macOS 27.0+, watchOS 27.0+。
*   **AI 并发模型**：Swift 6.4 严格并发，`@MainActor` + `actor` 全链路。

---
*本文档状态标注基于 2026-09-25 全量代码扫描，随版本迭代持续更新。*

## 宽屏与桌面工作台 V2 特性清单（macOS + iPadOS + iOS）

| 功能项 | 适用端 | 实现状态 | 核心代码路径 |
| :--- | :--- | :---: | :--- |
| `isWideCanvas` 跨端宽画布响应式分发 | macOS / iPadOS / iOS | ✅ 已完成 | `Sources/Shared/Platforms/Adaptor/PlatformTraits.swift` |
| 知识库真三栏 Master-Detail + 聚焦模式 + `↑↓` 导航 | macOS / iPadOS 横屏 | ✅ 已完成 | `Sources/Features/Insight/Dashboard/View/KnowledgePageListView.swift` |
| 左侧栏快捷访问（置顶 / 最近访问 / 高频标签） | macOS / iPadOS | ✅ 已完成 | `Sources/Shared/UIComponents/Navigation/AdaptiveSidebarView.swift` |
| 混合搜索双栏即时预览 + 内联 RAG 召回诊断 | macOS / iPadOS 横屏 | ✅ 已完成 | `Sources/Features/Knowledge/Search/View/SearchView.swift` |
| 任务中心 4-KPI 紧凑条 + 双栏管线时间轴与日志台 | macOS / iPadOS 横屏 | ✅ 已完成 | `Sources/Features/AI/TaskCenter/View/TaskCenterView.swift` |
| 桌面底部 28pt 全局状态栏 | macOS 专属 | ✅ 已完成 | `Sources/Platforms/macOS/Scenes/MacGlobalStatusBar.swift` |
| 全链路 Mermaid 渲染 + 来源编辑实时预览与模板插入 | macOS / iPadOS / iOS | ✅ 已完成 | `Sources/Features/Knowledge/Ingest/View/Components/FormattedMarkdownText.swift`, `Sources/Features/Knowledge/Ingest/View/IngestView.swift` |
| 可拖拽分栏持久化 + Finder/文件拖拽入库 + 快捷键（`⌘1~6`/`⌘⇧F`/`⌥⌘I`） | macOS / iPadOS | ✅ 已完成 | `Sources/Shared/UIComponents/Layout/AdaptiveSplitPane.swift`, `Sources/Platforms/macOS/Scenes/MacMenuCommands.swift` |
| 知识库单侧栏合并（默认折叠二级侧栏释放 220pt 画布） | macOS | ✅ 已完成 | `Sources/App/Scenes/ContentView.swift`, `Sources/Shared/UIComponents/Navigation/AdaptiveSidebarView.swift` |
| 知识仪表盘 Bento 2 列网格 | macOS / iPadOS 横屏 | ✅ 已完成 | `Sources/Features/Insight/Dashboard/View/KnowledgeDashboardView.swift` |
| 健康检查 / 标签管理 / 插件中心双栏工作台 | macOS / iPadOS 横屏 | ✅ 已完成 | `Sources/Features/Insight/Lint/View/LintView.swift`, `Sources/Features/Insight/Dashboard/View/TagCloudView.swift`, `Sources/Features/System/Settings/View/Plugins/PluginCenterView.swift` |
| AI 对话 `isWideCanvas` 检查器 + `⌥⌘I` 联动 | macOS / iPadOS 横屏 | ✅ 已完成 | `Sources/Features/AI/Chat/View/ChatView.swift` |
| 协作共享居中/双栏 + RAG 评估同屏对照 + 日志阅读行宽 | macOS / iPadOS 横屏 | ✅ 已完成 | `Sources/Features/System/Collaboration/View/CollaborationView.swift`, `Sources/Features/System/Settings/View/System/RAGEvaluationView.swift`, `Sources/Features/Insight/Log/View/LogView.swift` |
| macOS 分栏指针反馈与列表悬停高亮 + AI 对话轮次索引抽屉 | macOS / iPadOS | ✅ 已完成 | `Sources/Shared/UIComponents/Lists/PageRowView.swift`, `Sources/Features/AI/Chat/View/ChatView.swift` |
| iPhone 知识库直达胶囊、新建 FAB 与来源 3×2 紧凑入口 | iOS / iPadOS | ✅ 已完成 | `Sources/Features/Insight/Dashboard/View/KnowledgePageListView.swift`, `Sources/Features/Knowledge/Ingest/View/Components/IngestEntryCardsSection.swift` |
| 知识列表右键快捷菜单（置顶 / 复制双链 / 删除） | macOS / iPadOS / iOS | ✅ 已完成 | `Sources/Features/Insight/Dashboard/View/KnowledgePageListView.swift` |
| watchOS 抬腕速记首屏优先级、闪念轮播接入与语音简报 bottomBar | watchOS | ✅ 已完成 | `Sources/Platforms/watchOS/Resources/ZhiYuWatchApp.swift`, `Sources/Platforms/watchOS/Views/WatchDictationView.swift`, `Sources/Platforms/watchOS/Views/WatchBriefingView.swift` |
