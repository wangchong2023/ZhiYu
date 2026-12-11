# UI 组件与架构设计规范

本文档定义了“智宇”系统中 UI 组件的划分策略与布局规范，确保跨平台 (iOS/iPadOS/macOS) 的视觉一致性，并落实全链路溯源与 DFX (Design for X) 标准。

## 1. DesignSystem (设计系统)

核心设计资产（Token）和基础视觉定义，位于 `Sources/Shared/DesignSystem/`。最终 DesignSystem 存放公共统一标准。

- `Tokens/Colors.swift`: 全局语义化色彩定义，必须 support Dark/Light Mode 切换。
- `Tokens/Spacing.swift`: 间距与圆角常量定义。严禁在视图中使用散落的硬编码数字（魔鬼数字）。
- `Tokens/Typography.swift`: 排版与字号层级，映射为逻辑缩放大小。
- `Tokens/Animations.swift`: 系统级物理动效定义。

## 2. UIComponents (公共 UI 组件)

通用且无业务状态（Stateless）的视觉积木，位于 `Sources/Shared/UIComponents/`。

- `Buttons/`: 各种应用级别按钮。
- `Cards/`: 数据展示卡片（如 `AppCard`, `StatCard`）。
- `Feedback/`: 轻提示、加载浮层（如 `AppToast`, `AppEmptyState`）。
- `Modifiers/`: 视觉修饰符封装，例如 `GlassStyle` 玻璃拟态。

## 3. Layouts (布局模板)

用于界面的骨架约束结构，位于 `Sources/Shared/UIComponents/Layouts/`。用于存放本界面的特殊定制标准。

- `StandardSection.swift`: 标准区块布局，提供一致的内边距和流式排列。
- `FlowLayout.swift`: 流式自适应包裹布局，多用于标签云等可换行内容。
- `VaultLayout.swift`: 特定于金库模块的专属布局模板。
- **业务定制要求**：在重构过程中，需要保持既有布局效果不被破坏。遇到特定业务界面的定制布局需求时，禁止在 View 层直接硬编码堆叠，而是应提炼模板并存放到 `Layouts` 下（或对应模块的特定 Layout 子目录中）。所有特定的约束、间距应映射至 `DesignSystem` 常量。

---

## 3.5 Mac 原生组件 (macOS Native Components)

macOS 原生 App (ZhiYuMac) 在 `Sources/Platforms/macOS/Scenes/` 提供平台专属组件，采用"**薄壳包装 + 复用单一来源**"策略，不重写业务布局：

| 组件 | 文件 | 组装策略 |
|------|------|---------|
| `MacMainWindow` | `Sources/Platforms/macOS/Scenes/MacMainWindow.swift` | 仅 `ContentView()` 包装，登录分派/三栏/浮层/锁定/注入全部复用 |
| `MacSceneBuilder` | `Sources/Platforms/macOS/Scenes/MacSceneBuilder.swift` | 主窗口 + Settings + 辅助窗口（profile/plan/plugins/notebook-hub）三组 scene |
| `MacMenuCommands` | `Sources/Platforms/macOS/Scenes/MacMenuCommands.swift` | ⌘N 新建、⌘P 命令面板、⌃⌘S 侧边栏、辅助窗口、帮助 |
| `MacSettingsView` | `Sources/Platforms/macOS/Scenes/MacSettingsView.swift` | 复用 `SettingsView` 的 `.mac` 分支（sidebarColumn + detailColumn 双栏） |

**设计要点**：
- `AppSceneBuilder` 为唯一 `#if os` 场景分发点，`MacSceneBuilder` 在其 macOS 分支内组合场景。
- 环境注入统一收敛于 `SceneEnvironmentInjection` ViewModifier，iOS/macOS 共用，避免平台层重复。
- macOS 不再使用全屏 sheet 弹窗（`ContentView` 中以 `#if !os(macOS)` 关闭），设置走原生 `Settings` 场景、资料/订阅/插件走辅助 `Window` 场景。

#### 3.5.1 macOS 桌面端视觉精修规范（Unslop）
- **石墨中性画布**：`PageBackgroundView` 在 `interfaceIdiom == .mac` 时使用沉静的 `Color.appBackground` 纯色中性画布，避免大屏 Mesh 渐变产生色带与视觉疲劳（iOS/iPadOS/watchOS 保持原有氛围渐变不变）。
- **单色侧边栏降噪**：`AdaptiveSidebarView` 中未选中导航项与高频标签图标统一使用次级中性色，仅当前激活项以 `Color.appAccent` 与加粗字重高亮。
- **数据主图与卡片克制**：
  - `ConnectionDensityChartView` 在 macOS 下使用主强调色（向外关联）与中性次级灰（向内引用）双段条，并在行尾展示 `monospacedDigit()` 精确合计数；
  - `SynthesisActionButton` 的 `.studioCard` / `.compactStrip` 与 `TaskCenterView` 摘要卡统一采用中性卡片底面 + 1pt 极细描边，仅在 Hover / 生成中 / 选中态点亮 `Color.appAccent`；
  - `NotebookCard` 与 `PluginCard` 在 macOS 下收敛为安静等宽数字元信息与中性描边标签，去掉发光彩色胶囊。

### 3.6 跨平台弹窗（Sheet / Popover）统一规范

所有业务弹窗必须通过 `appAdaptiveSheet(isPresented:preset:)` / `appAdaptiveSheet(item:preset:)` 弹出，内部使用语义化的 `AppSheetContainer(title:mode:)`，禁止裸写无关闭按钮的弹窗或在视图内部重复叠加背景：

| 模式 (`AppSheetMode`) | 适用场景 | macOS 布局与快捷键 | iOS/iPadOS 自动映射 |
| :--- | :--- | :--- | :--- |
| `.form(...)` | 表单创建、配置提交、导入保存 | 顶栏标题 + `Divider` + 内容区 + `Divider` + 底栏右对齐 `[取消(Esc)] [主操作(Return, .borderedProminent)]`，禁止重复放右上角 `×` 与 `AppFilledActionButton` | `NavigationStack` 左「取消」+ 右「主操作」 |
| `.inspector(...)` | 只读预览、反向链接、版本历史、性能诊断、洞察指南 | 同上三段式骨架，顶栏右侧仅放辅助动作（如刷新/复制/导出），底栏右对齐单按钮 `[完成(Esc)]`（统一 `L10n.Common.done`） | `NavigationStack` 右「完成」+ 辅助动作 |

- **单层主题背景**：macOS Sheet 统一由外层 `DesktopSheetSizeModifier` 的 `.presentationBackground { theme.pageBackground() }` 单层渲染，内部视图严禁再叠 `PageBackgroundView` 或私自覆盖 `.ultraThinMaterial`。
- **iOS 修饰符隔离**：macOS Sheet 禁止使用 `.presentationDetents` / `.presentationDragIndicator` 等 iOS 半屏抽屉修饰符。

---

为实现卓越工程，确保所有的需求（SRS）、架构设计（Architecture）、源代码（Code）和测试用例（Tests）均能精准对齐。

### 4.1 溯源关系映射

| SRS 编号 | 需求名称 | 架构 / 设计文档映射 | 代码模块映射 (Sources) | 测试用例映射 (Tests) |
| :--- | :--- | :--- | :--- | :--- |
| **SR-01/02** | 数据隔离与沙盒 | `SECURITY_DESIGN.md` | `VaultStorageSecurityService.swift`, `SQLiteStore.swift` | `VaultSecurityTests.swift` |
| **SR-03/04** | 身份鉴权与插件沙盒 | `AuthArchitecture.md`, `PLUGIN_SDK.md` | `AuthService.swift`, `PluginRegistry.swift` | `AuthTests.swift`, `PluginSandboxTests.swift` |
| **PR-01/02** | FTS5 与 RAG 性能 | `DETAILED_DESIGN.md`, `RAG_GOVERNANCE.md` | `SQLiteStore.swift`, `VectorIndexer.swift` | `SearchPerformanceTests.swift`, `RAGPipelineTests.swift` |
| **PR-05** | 数据库冷启动加载 | `ARCHITECTURE_4PLUS1.md` | `AppEnvironment.swift`, `SQLiteStore.swift` | `DatabaseStartupTests.swift` |
| **RR-01/03** | ACID 与 内存管控 | `DETAILED_DESIGN.md` | `SQLiteStore.swift`, `PerformanceBenchmarker.swift` | `TransactionTests.swift`, `MemoryFootprintTests.swift` |

### 4.2 代码中的强制溯源

代码中必须以注释的形式显式标注其对应的需求编号，以实现最强的可回溯性。

示例：

```swift
// MARK: @SR-03 (金库级锁定实现)
/// 遵循 @Docs/Requirements/SOFTWARE_REQUIREMENTS_SPECIFICATION.md
```

## 5. DFX 与可观测性 (Log/Tracing/Metric)

系统在 `Sources/Core/System/Logger/Logger.swift` 和 `Sources/Infrastructure/Performance/PerformanceBenchmarker.swift` 中集中落实 DFX 要求：

1. **功能单一性 (SOLID)**：`Logger` 仅负责操作日志的内存聚合与磁盘原子写入；`PerformanceBenchmarker` 仅负责耗时指标的计算与分析。两者通过 `AppEventBus` 松耦合交互。
2. **追踪与度量 (Tracing & Metric)**：
   - 核心耗时路径（如向量查询、图谱布局）使用 `logTimed` 高阶函数包裹，自动采集并写入带有时序标记的 `LogEntry`。
   - 所有操作日志（包括执行耗时、成功/失败状态）会持久化到磁盘，支持通过 `LogView` 在开发者菜单中可视化追溯。
3. **命名原则 (KISS & Clean Code)**：
   - 文件与类名必须做到“见名知意”，如 `DataCoordinator` (数据协调)、`SQLiteStore` (SQL存储)。
   - 绝不出现如 `Utils.swift` 或 `Manager.swift` 这种指代不明的巨型神仙类。

## 6. xcstrings (本地化) 分表架构规范

为避免单一主表过大引起的冲突与构建性能损耗，系统采用多维度分表存储架构（物理文件存放在 `Sources/Localization/Catalogs/`）。
具体的逻辑子域（路由）与物理 `.xcstrings` 映射关系如下：

### 6.1 本地化映射路由表

| 物理 Catalog 文件 | 对应的逻辑模块子域（表名） | 覆盖的业务 Features 范畴 |
| :--- | :--- | :--- |
| **`Common.xcstrings`** | `Common`, `Localizable`, `Accessibility`, `Search` | 全局基础、无障碍标记、通用检索 |
| **`Knowledge.xcstrings`** | `KnowledgeBase`, `Editor`, `Creation`, `Vault`, `Quiz` | 知识图谱、编辑器、新建向导、锁定金库 |
| **`AI.xcstrings`** | `Chat`, `Voice`, `AITasks` | 对话助手、语音笔记、任务合成 |
| **`Insight.xcstrings`** | `Graph`, `Dashboard` | 3D图谱计算、巡检看板 |
| **`System.xcstrings`** | `Auth`, `Settings`, `Lint`, `Onboarding`, `Coachmark` | 注册登录、系统设置、深度健康检查、新手引导 |
| **`Ingest.xcstrings`** | `Sync`, `Transfer` | 云同步、迁移导入 |
| **`Plugin.xcstrings`** | `Collaboration` | 插件市场、协同服务 |
| **`Platform.xcstrings`** | `Watch`, `Widget` | watchOS 宿主、桌面微件平台桥接 |

### 6.2 语言调用红线约束

- **强类型向 L10n 收口**：严禁直接调用底层的 `Localized.tr()` 隐式动态加载（以防拼写错误在编译期无法被捕获）。必须通过 `L10n.<Domain>.<Key>` 强类型访问。
- **严禁硬编码中文字面量**：任何直接写在 UI View 中的中文字串都会被 `check-code-localization.py` 静态审查拦截并导致构建中断。

## 宽屏与桌面工作台 V2 组件规范（macOS + iPadOS）

### 1. `AdaptiveSplitPane`（[AdaptiveSplitPane.swift](file:///Users/constantine/Documents/work/code/projects/ZhiYu/Sources/Shared/UIComponents/Layout/AdaptiveSplitPane.swift)）
- **职责**：跨端宽画布双栏容器，统一承载知识库三栏、搜索双栏、任务中心双栏、来源双栏与合成双栏。
- **平台差异**：macOS 支持 8pt 拖拽热区自由调宽，并通过 `SplitPaneWidthStore` 按 `FeatureConstants.WorkspaceV2.SplitPersistenceKey` 持久化且强制钳制于 `[minWidth, maxWidth]`；iPadOS 横屏宽窗降级为触控友好的固定比例 `HStack + Divider`。

### 2. `MacGlobalStatusBar`（[MacGlobalStatusBar.swift](file:///Users/constantine/Documents/work/code/projects/ZhiYu/Sources/Platforms/macOS/Scenes/MacGlobalStatusBar.swift)）
- **职责**：macOS 专属 28pt 极简底部状态栏（iOS / iPadOS 不渲染，避让 Home Indicator），展示当前知识库、页面总数、总字数、后台任务运行态脉冲及快捷搜索入口。

### 3. 全链路 Mermaid 渲染与实时分屏编辑
- [FormattedMarkdownText.swift](file:///Users/constantine/Documents/work/code/projects/ZhiYu/Sources/Features/Knowledge/Ingest/View/Components/FormattedMarkdownText.swift) 内置 `MermaidSegmentParser`，将 ` ```mermaid ` 围栏块委托给 [MermaidWebView.swift](file:///Users/constantine/Documents/work/code/projects/ZhiYu/Sources/Shared/UIComponents/Editors/MermaidWebView.swift) 渲染，未闭合围栏优雅降级为纯文本。
- [IngestView.swift](file:///Users/constantine/Documents/work/code/projects/ZhiYu/Sources/Features/Knowledge/Ingest/View/IngestView.swift) 手动编辑表单在 `isWideCanvas` 下支持「编辑 | 预览 | 分屏」+ 常用 Mermaid 模板插入，iPhone / iPad 竖屏自动切换「编辑 | 预览」。

### 4. 四端易用性与指针微交互（V4 抛光）
- **`AdaptiveSplitPane` 拖拽光标与高亮**：macOS 分隔条悬停切换 `NSCursor.resizeLeftRight`（[PlatformModifiers.swift](file:///Users/constantine/Documents/work/code/projects/ZhiYu/Sources/Shared/UIComponents/Modifiers/PlatformModifiers.swift) `appHorizontalResizeCursor`）并高亮提示可拖拽区域。
- **`PageRowView` 悬停高亮**：通过 `onHoverIfAvailable` 为桌面与 iPadOS 触控板提供柔和边框与背景提亮反馈。
- **watchOS 10+ OLED 纯黑统一**：`WatchDictationView`、`WatchFlashView` 与 `WatchBriefingView` 统一采用 `Color.theme.black.gradient` OLED 纯黑底座与 `Color.appAccent` 主强调色，`WatchBriefingView` 支持 1.0x/1.25x/1.5x 播报倍速与手动刷新；`WatchWatchSyncService` 通过 App Group 同步真实今日捕获计数与每日洞察，并在断连时提供离线文本队列。
- **灵动岛与锁屏实时活动**：`AIProcessingActivityWidget` 与 `LiveActivityView` 统一支持 `ActivityKind`、`ActivityPhase`（`.completed` / `.failed` 短暂停留摘要）、`minimal` 环形 `Gauge` 进度、`CancelAIProcessingIntent` 交互取消与 `zhiyu://task-center` 深链直达。
- **折叠屏 / iPhone Duo 自适应工作台（已落地）**：
  - 展开态（`horizontalSizeClass == .regular`）不再受限于 `userInterfaceIdiom == .pad`，自动启用 `isWideCanvas`、`AdaptiveSplitPane`（`maxLeadingWidthRatio = 0.44` 窄容器比例保护，防右栏挤压重叠）与 `NotebookCard` 右上角编辑/删除快捷按钮。
  - 折叠态（`.compact`）与展开态之间通过共享 `Router` 状态保持导航栈、编辑进度与 AI 对话连续性；主 `TabView` 启用 `appTabViewSidebarAdaptable()`，避免横屏挤压到右侧竖条；`NotebookHubView` 顶栏仅保留个人头像，将 AI 洞察/排序/视图切换合并至搜索栏右侧同一控制条。
  - 全仓页面背景 `.background(PageBackgroundView/pageBackground())` 强制 `.ignoresSafeArea()`，移除 `PageBackgroundView` 离屏 `.drawingGroup()`，`PageDetailView` 仅 macOS 挂载 `.inspector` 且嵌入式分栏不重复绘制背景，全仓 `TextEditor` 统一配置 `.scrollContentBackground(.hidden)`，`SplashView` 自动去重与产品名相同的署名行。
- **笔记本工作台桌面页边距**：macOS 下 Hero 条、状态横幅与卡片网格统一使用 `DesignSystem.Vault.desktopHomePadding`（32pt），移动端继续使用 `homePadding`（16pt），避免大字号标题与卡片贴住窗口左右边缘。
