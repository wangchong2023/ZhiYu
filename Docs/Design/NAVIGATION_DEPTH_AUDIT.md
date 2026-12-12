# 导航层级与模态嵌套审计（含 macCatalyst 死代码清理）

> 审计日期：2026-12-10
>
> 审计基线：`fix/notebook-card-and-initial-seeding` 工作区
>
> 审计范围：`Sources/`、`project.yml`、`Config/`
>
> 审计方式：静态代码审计（SwiftUI 呈现关系、Router 路由、入口引用、平台 Target 配置），未做真机逐页点击
>
> 维护约定：问题修复后在第 7 节登记修复记录，不删除历史问题；新增问题追加编号

---

## 1. 平台基线

| 平台 | 状态 | 依据 |
|------|------|------|
| iPhone | 活跃 | `ZhiYu` target，compact 布局 |
| iPad | 活跃 | `ZhiYu` target，regular 布局与三栏工作台 |
| macOS | 活跃 | `ZhiYuMac` target，原生 AppKit/SwiftUI 窗口 |
| watchOS | 活跃 | `ZhiYuWatch` target |
| macCatalyst | 未启用，视为废弃 | `project.yml` 无 Catalyst target；`InterfaceIdiom` 永不返回 `.macCatalyst` |

`Sources/Shared/Platforms/Adaptor/PlatformTraits.swift:35-45` 的 `interfaceIdiom` 只会返回 `.iPhone` / `.iPad` / `.mac` / `.watch`，因此所有 `idiom == .macCatalyst` 运行时分枝都是不可达死代码。

---

## 2. 结论摘要

本次确认三类问题：

1. **iPhone 知识阅读主链路偏深**：知识 Tab 根页是目录菜单，不是内容页。
2. **模态套模态**：详情、摄入、聊天、设置、插件、合成导出等流程存在 Sheet 内再弹 Sheet。
3. **快捷入口断链**：命令面板、⌘N、反链跳转不可用，导致用户只能绕路。

macOS 的主要问题不是点击层级，而是栏位堆叠与快捷命令失效；watchOS 不是层级过多，而是导航语义错误与入口缺失；macCatalyst 只作为死代码清理项，不计入用户侧平台问题。

---

## 3. macCatalyst 死代码清理（已完成）

> 清理结果：`Sources/`、`Packages/`、`Tests/`、`Config/` 已无 `macCatalyst` 引用；`InterfaceIdiom.macCatalyst`、`Tests/UI/ZhiYuPlatformUITests.swift` 中的 Catalyst 专用测试类、`Tools/CI/run-test-mac-catalyst.sh` 已删除，SPM 依赖条件已移除 `.macCatalyst`。`Tools/` 仅保留 CI 守卫脚本与守卫测试中的 `macCatalyst` 字面量，用于拦截历史写法回潮。

### 3.1 清理原则

- `.macCatalyst` 运行时永不构造，`idiom == .macCatalyst` 恒为 false，可直接等价化简。
- `#if !targetEnvironment(macCatalyst)` 在 iOS target 中恒为 true，确认无 Catalyst 构建后统一删除。
- `#available(..., macCatalyst 18.0, *)` 不影响运行时行为，随目标平台收敛统一删除。
- `Packages/UFPDesignSystem/Package.swift` 的 SPM 平台条件同步移除 `.macCatalyst`，避免无目标平台的条件残留。

### 3.2 清理清单（已执行，保留作为审计记录）

| 编号 | 位置 | 现状 | 清理方式 | 优先级 |
|------|------|------|----------|--------|
| CAT-01 | `Sources/Shared/Platforms/Adaptor/PlatformTraits.swift:23` | `InterfaceIdiom` 保留 `.macCatalyst` case | 第二阶段删除 case，并修复所有穷举 switch | P2 |
| CAT-02 | `Sources/Shared/Platforms/Adaptor/PlatformTraits.swift:101` | `return idiom != .mac && idiom != .macCatalyst` | 等价化简为 `return idiom != .mac` | P2 |
| CAT-03 | `Sources/Shared/Platforms/Adaptor/PlatformTraits.swift:138` | `case .mac, .macCatalyst:` | 改为 `case .mac:` | P2 |
| CAT-04 | `Sources/Shared/UIComponents/Layout/AdaptiveSplitPane.swift:116` | `idiom == .mac \|\| idiom == .macCatalyst` | 改为 `idiom == .mac` | P2 |
| CAT-05 | `Sources/Shared/UIComponents/Overlays/LockOverlayView.swift:33` | `case .mac, .macCatalyst, .iPad:` | 删除 `.macCatalyst` | P2 |
| CAT-06 | `Sources/Features/System/Settings/View/System/SettingsView.swift:130`、`:358` | `idiom == .macCatalyst \|\| idiom == .mac` | 改为 `idiom == .mac` | P2 |
| CAT-07 | `Sources/App/Scenes/ContentView.swift:193`、`:206`、`:244`；`Sources/App/Scenes/Layout/Components/AppLayoutComponents.swift:82`、`:93`、`:99`、`:214`；`Sources/Shared/UIComponents/Modifiers/PlatformModifiers.swift:143` | `#available(..., macCatalyst 18.0, *)` | 可选清理，统一为 `iOS 18.0, macOS 15.0` | P3 |
| CAT-08 | `Sources/Platforms/iOS/Services/iOSHapticService.swift:20`、`LiveActivityIntents.swift:15`、`AIProcessingAttributes.swift:13`、`LiveActivityView.swift:13`、`Sources/Platforms/Apple/Services/ActivityService.swift:12/46/57/106/175/199/215`、`iOSAccessibilityService.swift:12` | `#if !targetEnvironment(macCatalyst)` 或 `os(iOS) \|\| targetEnvironment(macCatalyst)` | 确认不再构建 Catalyst 后，删除冗余条件；`iOSAccessibilityService` 可收敛为 `#if os(iOS)` | P3 |
| CAT-09 | `Sources/App/Navigation/Router.swift:177`、`Sources/Features/System/Auth/Strategy/AppAuthGoogleProvider.swift:105`、`Sources/Platforms/macOS/Registrar/MacAppEnvironment.swift:14`、`Sources/Platforms/Apple/Services/ZIPFoundationArchiver.swift:11/17`、`Sources/Shared/UIComponents/Navigation/AdaptiveSidebarView.swift:69`、`Sources/Platforms/iOS/Services/iOSAccessibilityService.swift:9/15`、`Config/exemptions/manual_whitelist.yml:984/990` | 注释与豁免理由仍提 Catalyst | 更新为“iOS 历史兼容”或删除过时描述 | P3 |

### 3.3 清理顺序

1. **Phase A**：化简 `idiom == .macCatalyst` 运行时分枝，不改变任何活跃平台行为。
2. **Phase B**：删除 `InterfaceIdiom.macCatalyst` case，修复穷举 switch。
3. **Phase C**：清理冗余 `#available` 与 `#if !targetEnvironment(macCatalyst)`。
4. **Phase D**：更新注释、文档与豁免理由。

### 3.4 验收标准

- `rg "macCatalyst" Sources Packages Tests Tools Config` 返回 0 条。
- `make ios`、`make mac`、`make watch` 编译通过。
- `make lint`、`make audit` 通过。
- iPhone/iPad/macOS/watchOS 行为无回归。

---

## 4. 模态嵌套问题清单

| 编号 | 严重度 | 链路 | 代码位置 | 问题 | 建议 |
|------|--------|------|----------|------|------|
| MOD-01 | P1 | 页面详情 → 历史 Sheet → 快照 Sheet → alert | `Sources/Features/Insight/Dashboard/View/PageDetailView.swift:408-410`、`Sources/Features/Insight/Dashboard/View/Subviews/PageHistoryView.swift:59`、`:67` | 三层模态叠加，返回路径长 | 历史页内部用 `NavigationStack`；快照详情改为历史页内推栈或 inspector |
| MOD-02 | P1 | 摄入 → 语音/OCR Sheet → 保存/图标选择 Sheet | `Sources/Features/Knowledge/Ingest/View/IngestView.swift:68-106`、`Sources/Features/AI/VoiceNote/View/VoiceNoteView.swift:67`、`Sources/Features/Knowledge/Ingest/View/OCRScanView.swift:82` | 导入主流程连续叠层 | 将保存表单/图标选择改为当前 Sheet 内表单或内部导航 |
| MOD-03 | P1 | Chat 宽屏 → 上下文 Sheet → 提示词工坊 Sheet | `Sources/Features/AI/Chat/View/ChatView.swift:537-546`、`Sources/Features/AI/Chat/View/ChatView+Inspector.swift:41`、`Sources/Features/AI/Chat/View/ChatView.swift:455` | iPad 宽屏可用 inspector，却使用 Sheet 套 Sheet | 非 mac 宽屏改为 inspector 或内联面板；工坊在检查器内展开 |
| MOD-04 | P1 | 设置/插件/订阅 FullScreenCover → 详情/升级 Sheet | `Sources/App/Scenes/ContentView.swift:380-432`、`Sources/Features/System/Settings/View/Plugins/PluginCenterView.swift:84-103`、`Sources/Features/System/Settings/View/System/SettingsView+Sections.swift:150`、`Sources/Features/System/Settings/View/System/iCloudSyncView.swift:140` | 全局任务 Cover 内继续叠 Sheet | 插件详情优先 inspector；升级/冲突使用短 Sheet 可以保留，但需统一宿主 |
| MOD-05 | P0 | 合成输出 Sheet → PDF 预览 Sheet | `Sources/Features/AI/Synthesis/View/SynthesisView+Presentations.swift:40-51`、`Sources/Features/AI/Synthesis/View/SynthesisView+Components.swift:56` | 两个 Sheet 挂在同一宿主，iOS 通常只允许一个，导出预览可能被静默忽略 | 将 PDF 预览放入输出 Sheet 内部导航，或先关闭输出 Sheet 再呈现 PDF |
| MOD-06 | P1 | 模型实验室 FullScreenCover → 配置 Sheet | `Sources/Features/System/ModelManager/View/ModelLabView.swift:119-124`、`Sources/Features/System/ModelManager/View/Sections/ModelLabSandboxPanel.swift:252-254` | 配置 Sheet 与 Cover 同宿主，存在无法呈现风险 | 配置面板改为 Cover 内容内的 inspector/弹层，或将配置状态提升到 Cover 内部 |
| MOD-07 | P1 | 6 个全局 FullScreenCover 并列 | `Sources/App/Scenes/ContentView.swift:380-432` | 无互斥状态机，多个布尔同时为 true 时只有一个能呈现 | 建立单一浮层路由枚举 + 单一宿主 |
| MOD-08 | P2 | 详情页反链按钮 → 反链 Sheet | `Sources/Features/Insight/Dashboard/View/PageDetailView.swift:391-392`、`:335-338` | 反链内容已内联，工具栏按钮又弹一份 | 工具栏按钮改为滚动定位或删除重复入口 |

---

## 5. 导航深度与断链清单

| 编号 | 严重度 | 平台 | 问题 | 代码位置 | 建议 |
|------|--------|------|------|----------|------|
| NAV-01 | P0 | iPhone | 知识 Tab 根页是目录菜单，进入正文需多次点击 | `Sources/App/Scenes/Layout/Components/AppLayoutComponents.swift:309-322`、`Sources/App/Scenes/Layout/SidebarView.swift:85-95`、`Sources/App/Scenes/Layout/Components/SidebarRowComponents.swift:148-156` | compact 下直接落页面列表/最近编辑，侧栏改抽屉或二级入口 |
| NAV-02 | P1 | 全平台 | 反链列表行是静态视图，无法跳转 | `Sources/Features/Insight/Dashboard/View/BacklinksView.swift:51-53`、`:90-108` | 行增加 `onTapGesture`/`NavigationLink`，复用页面跳转 |
| NAV-03 | P1 | 全平台 | 命令面板快捷动作与最近访问只关闭面板 | `Sources/Features/Knowledge/Search/View/CommandPaletteView.swift:47-53`、`:74-80` | 接入真实动作：新建页面、打开页面、跳转搜索 |
| NAV-04 | P1 | iOS/macOS | `.createNewPage` 通知只有发送者，没有监听者 | `Sources/Platforms/macOS/Scenes/MacMenuCommands.swift:20-25`、`Sources/Features/Insight/Dashboard/View/KnowledgePageListView.swift:154` | 在知识根视图统一监听并创建页面，或改为 Router 动作 |
| NAV-05 | P1 | macOS | ⌘1–⌘6 只改 `selectedTab`，不清 `sidebarSelection` | `Sources/Platforms/macOS/Scenes/MacMenuCommands.swift:55-83`、`Sources/App/Navigation/Router.swift:217-227` | 快捷切换时同步重置侧栏选择，或定义明确的“切换后落点” |
| NAV-06 | P2 | 全平台 | Quiz/勋章墙/帮助路由返回占位视图 | `Sources/Features/AI/AIViewProvider.swift:29-30`、`Sources/Features/Insight/InsightViewProvider.swift:27-28`、`Sources/Features/System/SystemViewProvider.swift:25-26` | 接入真实页面或移除入口，避免死胡同 |
| NAV-07 | P1 | iPad | 设置页在 iPad 仍为单列 FullScreenCover | `Sources/Features/System/Settings/View/System/SettingsView.swift:130-175` | iPad regular 使用双栏或三栏设置，至少侧栏+详情 |
| NAV-08 | P2 | iPad | 宽画布能力未统一使用：反链/上下文/插件仍用 Sheet | `Sources/App/Scenes/Layout/Components/AppLayoutComponents.swift:193-205`、`Sources/Features/Insight/Dashboard/View/PageDetailView.swift:270-292`、`Sources/Features/AI/Chat/View/ChatView.swift:517-548` | 详情类内容优先 inspector，形成一致的大屏范式 |
| NAV-09 | P2 | macOS | 最多同时出现全局侧栏、知识二级侧栏、列表、正文、inspector 五个区域 | `Sources/App/Scenes/Layout/Components/AppLayoutComponents.swift:159-185` | 这是桌面端合理模式，但需限制正文最小宽度并提供一键收起 |
| NAV-10 | P2 | iOS | 没有可见的全局搜索入口，`SearchView` 主要靠 deep link/菜单 | `Sources/App/Scenes/Layout/Components/AppLayoutComponents.swift:379-381`、`Sources/Features/Knowledge/Search/View/SearchView.swift` | 在知识 Tab 工具栏或侧栏增加搜索入口 |
| NAV-11 | P1 | watchOS | 根页再包 `NavigationStack`，取消按钮 `dismiss()` 无效 | `Sources/Platforms/watchOS/Resources/ZhiYuWatchApp.swift:24-32`、`Sources/Platforms/watchOS/Views/WatchDictationView.swift:25/47-50`、`Sources/Platforms/watchOS/Views/WatchBriefingView.swift:20/50` | 统一由单一 `NavigationStack` 承载，取消改为显式 `@Environment(\.dismiss)` 或状态回退 |
| NAV-12 | P2 | watchOS | 纵向 Tab 内再嵌横向 TabView，手势冲突 | `Sources/Platforms/watchOS/Views/WatchFlashView.swift:39-68` | 改为单层分页或列表，避免嵌套 Tab |
| NAV-13 | P2 | watchOS | 未注册 watchOS Widget 定义；语音视图仅 Preview 引用 | 已删除（见 FIX-22） | 注册 Widget 或删除死代码；语音入口接入真实导航或删除 |

---

## 6. 分平台结论

### iPhone

是，问题最明显。知识 Tab 根页是目录，正文入口偏深；历史、反链、摄入、导出存在叠层。建议优先修知识 Tab 落点与 Sheet 套 Sheet。

### iPad

是，但表现为“能力不一致”：知识页已使用三栏，设置仍为单列 Cover，反链/上下文/插件仍用 Sheet。建议统一详情类内容的 inspector 范式。

### macOS

不是点击层级问题，而是栏位堆叠与快捷命令失效。五区域布局符合桌面习惯，但需控制正文宽度；⌘N、⌘1–⌘6、命令面板需要真正缩短路径。

### watchOS

不是层级过多，而是导航语义错误与入口缺失：根页重复包导航栈、取消无效、嵌套 Tab、Widget/语音入口未接入。

### macCatalyst

未启用，不计入用户侧平台问题。相关分支作为死代码在后续任务中清理，见第 3 节。

---

## 7. 本轮已修复项

| 编号 | 问题 | 修复 | 状态 |
|------|------|------|------|
| FIX-01 | 图谱工具栏与详情卡间距过大 | `Spacing.swift` 中 `toolbarPaddingBottomExpanded` 由 150 改为 116 | 已修复 |
| FIX-02 | 图谱概念指南入口二次弹窗层级过深 | `Sources/Features/Knowledge/Graph/View/Components/GraphInfoPanel.swift` 改为内联展开 `GraphConceptGuideContent`，移除嵌套 Sheet | 已修复 |
| FIX-03 | macCatalyst 全仓残留 | 删除 `InterfaceIdiom.macCatalyst`；化简全部运行时分枝；移除 `#available`/`#if` Catalyst 条件与注释；删除 `Tests/UI/ZhiYuPlatformUITests.swift` 中的 Catalyst 专用测试类与 CI 脚本；移除 SPM `.macCatalyst` 条件 | 已修复 |
| FIX-04 | MOD-05 合成输出 Sheet 与 PDF 预览同宿主冲突 | `Sources/Features/AI/Synthesis/View/SynthesisView+Presentations.swift` 增加 `onOutputDismiss` 回调；`SynthesisView.swift` 新增 `pendingPDFURL`，输出 Sheet 关闭后由 `onDismiss` 呈现 PDF；`SynthesisView+Components.swift` 导出按钮先写 `pendingPDFURL` 再关闭输出 Sheet | 已修复，24 项合成相关单测通过 |
| FIX-05 | MOD-06 模型实验室 Cover 内配置 Sheet 无法呈现 | 将 `appAdaptiveSheet` 从 `ModelLabView` 根宿主移入 `appFullScreenCover` 的 `useCaseDetailPanel` 内容视图，使配置 Sheet 由 Cover 内部呈现 | 已修复，iOS 编译与 ModelLab 相关单测通过 |
| FIX-06 | NAV-01 iPhone 知识 Tab 根页为目录菜单 | compact 根页改为 `KnowledgePageListView`，工具栏补回 `VaultBadge` 知识库切换入口，页面列表仅在根页展示侧栏按钮（FIX-23 改为通知唤起抽屉，不再推栈） | 已修复，iOS/macOS 编译与 App 导航/页面列表单测通过 |
| FIX-07 | MOD-01 页面历史 Sheet 内快照二级 Sheet | `PageHistoryView` 在非 macOS 下用 `navigationDestination(item:)` 推栈进入 `SnapshotDetailView(presentation: .pushed)`，macOS 保留独立 Sheet；`SnapshotInfo` 增加 `Hashable`；回滚 alert 保留在历史列表 | 已修复，iOS/macOS 编译与详情/历史单测通过 |
| FIX-08 | NAV-04 `.createNewPage` 通知无监听者 | iPhone 页面列表悬浮按钮与 macOS ⌘N 改为直接设置 `AppStore.showCreateSheet`，复用全局 `CreatePageView` Sheet；移除死通知 `AppNotifications.createNewPage` | 已修复，iOS/macOS 编译与 AppStore/Mac 场景单测通过 |
| FIX-09 | NAV-05 macOS ⌘1–⌘6 残留侧栏选择 | `Router` 新增 `switchTab(to:)`，切换主 Tab 时同步清空 `sidebarSelection` 与推栈路径；`MacMenuCommands` 全部改走该入口 | 已修复，`iPadRouterTests` 新增切换复位用例并通过 |
| FIX-10 | NAV-02 反链行静态不可跳转 | `BacklinksView` 链接行改为 `Button`，点击先关闭反链 Sheet，再通过 `Router.navigateToPage(id:)` 跳转目标页 | 已修复，iOS/macOS 编译与 Dashboard/详情单测通过 |
| FIX-11 | NAV-03 命令面板动作只关闭面板 | 新增 `Router.PaletteAction` 与 `consumePendingPaletteAction`；命令面板将新建页面/打开 Chat/最近页面写入挂起动作，由 `CommandPaletteSheetModifier` 的 `onDismiss` 在面板关闭后消费，避免叠 Sheet | 已修复，iOS/macOS 编译与 `iPadRouterTests` 新增用例通过 |
| FIX-12 | NAV-11 watchOS 根页重复 NavigationStack | 移除 `WatchDictationView`/`WatchBriefingView` 内部重复 `NavigationStack`；听写取消改为仅清空输入，删除无效 `dismiss()`。入口一度改为单一栈包裹 TabView，FIX-26 进一步改为每 Tab 独立栈 | 已修复，watchOS 编译与 SwiftLint 通过 |
| FIX-13 | MOD-02 摄入流程内嵌 Sheet 死代码 | 移除 `VoiceNoteView` 中从未触发的 `SaveVoiceNoteSheet` 嵌套弹窗及 `noteTitle`/`store` 残留；移除 `OCRScanView` 中从未触发的图标选择嵌套弹窗及 `targetCustomIcon`/`showIconPicker` 状态 | 已修复，iOS/macOS 编译、AI/Ingest 单测与 `make audit` 通过 |
| FIX-14 | MOD-03 Chat 宽屏上下文 Sheet 套工坊 Sheet | 仅 macOS 使用原生 `.inspector`；iPad/iPhone/iPhone Duo 回退 `.appAdaptiveSheet`。iPadOS 26 的 inspector 修饰符会把主内容包成内嵌圆角卡片并在顶部产生大块黑边，故不启用 | 已修复，iOS/macOS 编译与 Chat 单测通过 |
| FIX-15 | MOD-07 六个全局 FullScreenCover 并列 | `Router` 新增 `GlobalOverlayRoute`、`activeGlobalOverlay`、`presentGlobalOverlay`、`dismissGlobalOverlay`；`MainOverlayCoversModifier` 收敛为单一 `appFullScreenCover(item:)` 宿主按路由分派，多布尔同时为真时按固定优先级只呈现一个 | 已修复，iOS/macOS 编译与 Router/ContentView 单测通过 |
| FIX-16 | MOD-04 设置/插件 Cover 内叠 Sheet | `PluginCenterView` 插件详情在 iOS/iPadOS 改为宿主导航栈内 `navigationDestination(item:)`，macOS 窗口保留单层 Sheet；设置升级与 iCloud 冲突详情改为 `navigationDestination` 推栈；`MarketPlugin`/`PluginManifest`/`MonetizationInfo` 补齐 `Hashable` | 已修复，iOS/macOS 编译与插件/设置单测通过 |
| FIX-17 | NAV-07 iPad 设置仍为单列 | `SettingsView` 新增 `usesSplitLayout`：macOS 与 iPad 常规宽度共用侧栏 + 详情双栏，iPad 紧凑宽度与 iPhone 保持单列 `NavigationStack` | 已修复，iOS/macOS 编译与设置单测通过 |
| FIX-18 | MOD-08 页面详情重复反链入口 | 移除非 macOS 工具栏反链按钮与 `showBacklinks` Sheet；反链统一由 `PageDetailMetadataSection` 内联区展示，macOS 保留 inspector 切换按钮；同步删除 `PageDetailCoordinator.showBacklinks` 与相关测试断言 | 已修复，iOS/macOS 编译与页面详情单测通过 |
| FIX-19 | NAV-12 watchOS 纵向 Tab 内嵌横向 TabView | `WatchFlashView` 将内层 `.tabViewStyle(.page)` 改为横向分页 `ScrollView` + `scrollTargetBehavior(.paging)` + `scrollPosition(id:)`，避免嵌套 TabView 手势冲突 | 已修复，watchOS 编译与 SwiftLint 通过 |
| FIX-20 | NAV-06 Quiz/勋章墙/帮助占位路由 | 移除无数据来源的 `AppRoute.quiz` 及其 provider 分支；勋章墙路由接入真实 `MedalWallView` 并注入 `MedalService`；帮助路由接入 `FeedbackView(isEmbedded: true)`，避免占位文本死胡同 | 已修复，iOS/macOS 编译与 App 导航单测通过 |
| FIX-21 | NAV-10 缺少全局搜索入口 | 全局侧栏工具区新增 `SidebarSelection.tool(.search)` 搜索入口，复用现有混合搜索中心 | 已修复，iOS/macOS 编译与侧栏单测通过 |
| FIX-22 | NAV-13 未注册 watchOS Widget 与冗余语音入口 | 删除未注册的 `Sources/Platforms/watchOS/Views/WatchWidgets.swift` 与无导航入口的 `Sources/Platforms/watchOS/WatchVoiceCaptureView.swift`；移除 `Tests/Platforms/WatchViewTests.swift` 中 `testWatchWidgetsAndIntents` 及 WidgetKit/AppIntents 导入；清理 `Config/exemptions/inject_deprecated_whitelist.yml` 僵尸条目并重新生成工程 | 已修复，iOS/macOS/watchOS 编译通过，Gatekeeper 通过；同步修复 watch 测试 target 误纳入全量 TestMocks、private 方法访问与测试隔离问题，watch 单测 14/14 通过 |
| FIX-23 | compact 知识根页侧栏入口推栈导致层级反增 | `KnowledgePageListView` 的侧栏入口改为 post `.toggleSidebar` 通知，复用 `ContentView` 的 compact 抽屉；删除 `SidebarRootRoute`、`AppLayoutComponents` 中对应 `navigationDestination` 与侧栏入口的推栈路径 | 已修复，iOS 编译通过 |
| FIX-24 | NAV-07 iPad 设置页双标题/双导航栏与右侧黑底 | `SettingsView` 的自定义 `macDetailHeaderBar` 仅在 macOS 渲染，iPad 双栏由内层 `NavigationStack` 系统导航栏提供唯一标题；详情列补 `themeManager.pageBackground()` 背景层，避免内层栈默认不透明黑底盖住主题渐变 | 已修复，iOS/macOS 编译通过 |
| FIX-25 | 图谱概念指南在窄 inspector 双列挤压 | `GraphConceptGuideContent` 按实测内容宽度在双列/单列间切换（`guideTwoColumnMinWidth`）；选中节点卡标题与副标题限制单行，保证 `toolbarPaddingBottomExpanded` 116 的推导高度成立 | 已修复，iOS/macOS 编译通过 |
| FIX-26 | NAV-11 watchOS 工具栏串页 | watchOS 入口改为每个 Tab 各自 `NavigationStack`，避免单一栈包裹 `TabView` 时导航栏标题随竖向翻页串到其他 Tab | 已修复，watchOS 编译通过 |
| FIX-27 | 文档与代码事实不一致（Trait 表/幽灵引用/⌘ 快捷键） | 更新 `PLATFORM_PROTOCOL_ARCHITECTURE.md` 与 `implementation-patterns.md` 的 `InterfaceIdiom` 取值为 `.iPhone/.iPad/.mac/.watch`；修正 Tools 目录 Catalyst 守卫说明；移除 `WatchWidgets.swift` 幽灵引用；FIX-09 统一为 ⌘1–⌘6 | 已修复，文档审查通过 |
| FIX-28 | 导出完成前关闭输出 Sheet 导致 pendingPDFURL 残留 | `exportAction` 仅在输出 Sheet 仍呈现时写入 `pendingPDFURL` 并关闭；已被提前关闭时直接呈现 PDF，避免下次关闭误弹旧文件 | 已修复，Synthesis 单测通过 |
| FIX-29 | iCloud 冲突详情导航缺少 Hashable | `ConflictInfo` 实现 `Hashable`，以一次冲突实例的 `id` 比较（continuation 不参与） | 已修复 |
| FIX-30 | 全局浮层写入侧绕过互斥入口 | `UserProfileMenu`、`AISettingsLauncher`、`AIRainbowGlowBadge` 等直接置位改为统一走 `router.presentGlobalOverlay(_:)`，避免低优先级浮层状态被静默保留/丢弃 | 已修复，iOS/macOS 编译通过 |
| FIX-31 | 命令面板关闭动画期间竞争呈现 Sheet | `CommandPaletteSheetModifier` 在 `onDismiss` 中延迟 `dismissDelayNS` 后再消费挂起动作，避开关闭动画竞争 | 已修复，iOS 编译通过 |
| FIX-32 | 出链入口丢失与推栈快照无主题背景 | `PageDetailMetadataSection` 新增出链内联区并解析标题为可导航页面；`SnapshotDetailView` 推栈分支补主题背景，恢复容器语义 | 已修复，PageDetail 单测通过 |
| FIX-33 | watch 平台测试断言弱化 | `WatchSyncTests` 建立有效基线并 `await Task.yield()` 后校验无效输入不覆盖；`WatchViewTests` 收紧缺失 key 断言；`PlatformTraitsTests` 改用 `CaseIterable` 真实校验枚举成员 | 已修复，PlatformTraits 单测通过 |

---

## 8. 修复优先级与验收标准

### P0

1. MOD-05：合成导出 Sheet 同宿主冲突（已完成，见 FIX-04）。
2. MOD-06：模型实验室 Cover 内配置 Sheet（已完成，见 FIX-05，仍需真机确认）。
3. NAV-01：iPhone 知识 Tab 根页落点（已完成，见 FIX-06）。
4. MOD-01：页面历史三层模态（已完成，见 FIX-07）。

> P0 四项已全部完成，后续进入 P1。

### P1

MOD-02、MOD-03、MOD-04、MOD-07；NAV-02、NAV-03、NAV-04、NAV-05、NAV-07、NAV-11。

> P1 上述事项已全部完成，见 FIX-08 ~ FIX-17。

### P2/P3

MOD-08、NAV-06、NAV-10、NAV-12、NAV-13 已完成，见 FIX-18 ~ FIX-22。NAV-08 已由 FIX-14/FIX-16/FIX-18 覆盖；NAV-09 现有 `splitColumnVisibility` 与 `secondaryVisibility` 双折叠入口满足桌面端五区域约束。NAV-13 已按删除死代码完成，见 FIX-22：未注册的 watchOS Widget 与无导航入口的语音视图已移除，语音采集统一保留 `WatchDictationView`。macCatalyst 全仓清理已完成，后续不再保留 Catalyst 专用代码路径。

### 验收标准

- 主流程中不再出现 Sheet 内再弹 Sheet；同一宿主最多一个模态。
- iPhone 进入页面列表无需额外点击，进入详情不超过 2 次点击。
- 反链行可跳转；命令面板动作真实执行；⌘N 可创建页面。
- iPad 设置与详情类内容优先使用分栏/inspector，不再统一使用单列 Cover。
- watchOS 取消/返回可用，不再嵌套 TabView。
- macCatalyst 清理后三平台编译与门禁通过，活跃平台行为无回归。

---

## 9. 运行时复核清单

静态审计无法完全确认 SwiftUI 同宿主多模态的最终表现，修复前建议逐项复核：

1. 合成输出 Sheet 内点击导出，PDF 预览是否出现。
2. 模型实验室 FullScreenCover 内点击配置，配置 Sheet 是否出现。
3. 插件中心 Cover 内点击插件详情，详情 Sheet 是否出现。
4. 设置 Cover 内触发升级订阅，升级 Sheet 是否出现。
5. 页面历史 Sheet 内打开快照，快照 Sheet 是否叠加。
6. iPhone 知识 Tab 从冷启动到正文的实际点击次数。
7. watchOS 语音/简报页取消按钮是否真正返回。
8. macOS ⌘1–⌘6 切换后侧栏选择与详情是否一致。

---

## 10. 参考文件

- `Sources/App/Scenes/ContentView.swift`
- `Sources/App/Scenes/Layout/Components/AppLayoutComponents.swift`
- `Sources/App/Navigation/Router.swift`
- `Sources/Features/Insight/Dashboard/View/PageDetailView.swift`
- `Sources/Features/Insight/Dashboard/View/Subviews/PageHistoryView.swift`
- `Sources/Features/Insight/Dashboard/View/BacklinksView.swift`
- `Sources/Features/Knowledge/Ingest/View/IngestView.swift`
- `Sources/Features/Knowledge/Ingest/View/OCRScanView.swift`
- `Sources/Features/AI/VoiceNote/View/VoiceNoteView.swift`
- `Sources/Features/AI/Chat/View/ChatView.swift`
- `Sources/Features/AI/Chat/View/ChatView+Inspector.swift`
- `Sources/Features/AI/Synthesis/View/SynthesisView+Presentations.swift`
- `Sources/Features/System/ModelManager/View/ModelLabView.swift`
- `Sources/Features/System/Settings/View/Plugins/PluginCenterView.swift`
- `Sources/Features/System/Settings/View/System/SettingsView.swift`
- `Sources/Features/Knowledge/Search/View/CommandPaletteView.swift`
- `Sources/Platforms/macOS/Scenes/MacMenuCommands.swift`
- `Sources/Platforms/watchOS/Resources/ZhiYuWatchApp.swift`
- `Sources/Platforms/watchOS/Views/WatchDictationView.swift`
- `Sources/Platforms/watchOS/Views/WatchBriefingView.swift`
- `Sources/Platforms/watchOS/Views/WatchFlashView.swift`
- `Sources/Shared/Platforms/Adaptor/PlatformTraits.swift`
- `Sources/Shared/UIComponents/Layout/AdaptiveSplitPane.swift`
- `Sources/Shared/UIComponents/Overlays/LockOverlayView.swift`
