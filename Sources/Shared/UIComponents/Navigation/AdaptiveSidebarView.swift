//
//  AdaptiveSidebarView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 共享标准层
//  核心职责：构建 AdaptiveSidebar 界面的 UI 视图层组件。
//
import SwiftUI
import UFPDesignSystem

/// 左侧栏快捷访问聚合器（置顶页面 / 最近访问 / 高频标签），纯函数便于单元测试
enum SidebarQuickAccessBuilder {
    static func pinnedPages(from pages: [KnowledgePage], limit: Int) -> [KnowledgePage] {
        guard limit > 0 else { return [] }
        return pages
            .filter(\.isPinned)
            .sorted { $0.updatedAt > $1.updatedAt }
            .prefix(limit)
            .map { $0 }
    }

    static func recentPages(
        from pages: [KnowledgePage],
        excluding pinnedIDs: Set<UUID>,
        limit: Int
    ) -> [KnowledgePage] {
        guard limit > 0 else { return [] }
        return pages
            .filter { !pinnedIDs.contains($0.id) }
            .sorted { $0.updatedAt > $1.updatedAt }
            .prefix(limit)
            .map { $0 }
    }

    static func topTags(from pages: [KnowledgePage], limit: Int) -> [(tag: String, count: Int)] {
        guard limit > 0 else { return [] }
        var counts: [String: Int] = [:]
        for page in pages {
            for tag in page.tags where !tag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                counts[tag, default: 0] += 1
            }
        }
        return counts
            .map { (tag: $0.key, count: $0.value) }
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.tag < rhs.tag
            }
            .prefix(limit)
            .map { $0 }
    }
}

/// 响应式侧边栏 (iPad/Mac 专属)
/// 将传统的底部 Tab 转换为更符合大屏习惯的垂直侧边栏。
/// 响应式侧边栏视图 (iPad/Mac 专属)
/// 负责将大屏环境下的导航从底部 Tab 切换为侧边栏 List 模式，优化空间利用率与交互路径
@MainActor
struct AdaptiveSidebarView: View {
    @Environment(AppStore.self) var store
    @Environment(Router.self) var router
    @Environment(\.interfaceIdiom) private var idiom
    @Binding var selectedTab: AppTab
    
    var body: some View {
        // 在 iOS/Mac Catalyst 平台上，SwiftUI List 的单选绑定（selection）仅支持可选值类型（Optional）。
        // 因此通过自定义 Binding 将 Binding<AppTab> 桥接转换为 Binding<AppTab?>，以通过编译并保持行为一致。
        List(selection: Binding<AppTab?>(
            get: {
                if idiom == .mac && selectedTab == .knowledge,
                   let sel = router.sidebarSelection,
                   sel != .tool(.pageList) {
                    return nil
                }
                return selectedTab
            },
            set: {
                if let val = $0 {
                    if val == .knowledge {
                        router.sidebarSelection = .tool(.pageList)
                    }
                    selectedTab = val
                }
            }
        )) {
            Section(L10n.Common.Sidebar.knowledge) {
                sidebarRow(for: .knowledge)
                if idiom == .mac {
                    knowledgeToolRow(.dashboard, title: L10n.Common.Sidebar.dashboard, icon: DesignTokens.Icons.dashboard, tint: .secondary)
                    knowledgeToolRow(.weeklyReport, title: L10n.Common.Sidebar.weeklyInsight, icon: DesignTokens.Icons.weeklyInsight, tint: .secondary)
                    knowledgeToolRow(.lint, title: L10n.Common.Sidebar.healthCheck, icon: DesignTokens.Icons.healthCheck, tint: .secondary)
                    knowledgeToolRow(.tagCloud, title: L10n.Common.Sidebar.tagManager, icon: DesignTokens.Icons.tagFill, tint: .secondary)
                    knowledgeToolRow(.collab, title: L10n.Common.Sidebar.collaboration, icon: DesignTokens.Icons.collaborationPeers, tint: .secondary)
                }
            }
            
            Section(L10n.Common.Sidebar.tools) {
                sidebarRow(for: .chat)
                sidebarRow(for: .ingest)
                sidebarRow(for: .synthesis)
                sidebarRow(for: .graph)
                
                // 快捷跳转到任务中心 (作为 Knowledge 模块的子操作)
                // 挂载 "SidebarTab_taskCenter" 标识符供 UI 自动化测试精准定位
                let isTaskCenterActive = selectedTab == .knowledge && router.sidebarSelection == .tool(.taskCenter)
                Button(action: handleTaskCenterClick) {
                    Label(L10n.AI.Task.centerTitle, systemImage: "arrow.triangle.2.circlepath")
                        .font(.subheadline.weight(isTaskCenterActive ? .semibold : .regular))
                        .foregroundStyle(isTaskCenterActive ? Color.appAccent : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("SidebarTab_taskCenter")
            }

            let pinned = SidebarQuickAccessBuilder.pinnedPages(
                from: store.pages,
                limit: FeatureConstants.WorkspaceV2.sidebarPinnedLimit
            )
            if !pinned.isEmpty {
                Section(L10n.Common.Sidebar.pinnedPages) {
                    ForEach(pinned) { page in
                        quickAccessPageRow(page, icon: DesignTokens.Icons.pinFill, tint: .secondary)
                    }
                }
            }

            let recents = SidebarQuickAccessBuilder.recentPages(
                from: store.pages,
                excluding: Set(pinned.map(\.id)),
                limit: FeatureConstants.WorkspaceV2.sidebarRecentLimit
            )
            if !recents.isEmpty {
                Section(L10n.Common.Sidebar.recentPages) {
                    ForEach(recents) { page in
                        quickAccessPageRow(page, icon: DesignTokens.Icons.clock, tint: .secondary)
                    }
                }
            }

            let tags = SidebarQuickAccessBuilder.topTags(
                from: store.pages,
                limit: FeatureConstants.WorkspaceV2.sidebarTopTagsLimit
            )
            if !tags.isEmpty {
                Section(L10n.Common.Sidebar.topTags) {
                    ForEach(tags, id: \.tag) { entry in
                        let isActive = selectedTab == .knowledge && router.sidebarSelection == .tag(entry.tag)
                        Button {
                            openTagFromSidebar(entry.tag)
                        } label: {
                            HStack(spacing: DesignTokens.Spacing.small) {
                                Image(systemName: DesignTokens.Icons.tagFill)
                                    .font(.caption)
                                    .foregroundStyle(isActive ? Color.appAccent : .secondary)
                                Text(entry.tag)
                                    .font(.subheadline)
                                    .fontWeight(isActive ? .semibold : .regular)
                                    .foregroundStyle(isActive ? Color.appAccent : .primary)
                                    .lineLimit(1)
                                Spacer()
                                Text("\(entry.count)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(isActive ? Color.appAccent : .secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle(L10n.Common.appName)
        .toolbar {
            // macOS 端由 NavigationSplitView 的 appCustomSidebarToggle 统一按「折叠按钮 → VaultBadge」顺序渲染，
            // 避免重复渲染及位置颠倒。
            if idiom != .mac {
                ToolbarItem(placement: .navigation) {
                    VaultBadge()
                }
            }
            // macOS 原生 NavigationSplitView 会把各列 toolbar 合并到窗口顶部，
            // 内容区 appTabToolbar / appSubPageToolbar 已追加头像，此处不再重复注入。
            if idiom != .mac {
                ToolbarItem(placement: .automatic) {
                    UserProfileMenu()
                }
            }
        }
        .id(router.languageForceUpdate)
    }
    
    /// 触发任务中心跳转逻辑，提供单元测试直接调用的入口
    func handleTaskCenterClick() {
        selectedTab = .knowledge
        router.navigateToTool(.taskCenter)
    }

    private func selectKnowledgeTool(_ tool: ToolItem) {
        selectedTab = .knowledge
        router.navigateToTool(tool)
    }

    private func knowledgeToolRow(_ tool: ToolItem, title: String, icon: String, tint: Color) -> some View {
        let isActive = selectedTab == .knowledge && router.sidebarSelection == .tool(tool)
        return Button {
            selectKnowledgeTool(tool)
        } label: {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? Color.appAccent : .primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func openPageFromSidebar(_ page: KnowledgePage) {
        // 统一通过 sidebarSelection 切换页面，自动清栈、触发 onFileOpen 事件并避免 NavigationStack 复用旧详情协调器
        router.sidebarSelection = .page(page.id)
        selectedTab = .knowledge
    }

    private func openTagFromSidebar(_ tag: String) {
        // 统一通过 sidebarSelection.tag 跳转并选中目标标签，自动同步至知识库并刷新双栏标签列表
        router.sidebarSelection = .tag(tag)
        selectedTab = .knowledge
    }

    private func quickAccessPageRow(_ page: KnowledgePage, icon: String, tint: Color) -> some View {
        let isActive = selectedTab == .knowledge && router.sidebarSelection == .page(page.id)
        return Button {
            openPageFromSidebar(page)
        } label: {
            HStack(spacing: DesignTokens.Spacing.small) {
                Image(systemName: icon)
                    .font(.caption)
                    .foregroundStyle(isActive ? Color.appAccent : tint)
                Text(page.title)
                    .font(.subheadline)
                    .fontWeight(isActive ? .semibold : .regular)
                    .foregroundStyle(isActive ? Color.appAccent : .primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 渲染侧边栏中的单个导航行
    /// - Parameter tab: 要渲染的 AppTab 类型项
    /// - Returns: 返回挂载了唯一定位测试标识符 "SidebarTab_\(tab.rawValue)" 的视图行
    private func sidebarRow(for tab: AppTab) -> some View {
        let isActive = selectedTab == tab
        return Label(tab.displayTitle, systemImage: tab.icon)
            .font(.subheadline.weight(isActive ? .semibold : .regular))
            .foregroundStyle(isActive ? Color.appAccent : .primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            // 在 iOS (iPadOS) 下，List 中的非 NavigationLink 普通行在点击时
            // 不会自动触发 selection 绑定值修改。因此我们通过 onTapGesture
            // 手动执行选中切换，保证大分类 Tab 能够随之被完美切换刷新。
            .onTapGesture {
                if tab == .knowledge {
                    router.sidebarSelection = .tool(.pageList)
                }
                selectedTab = tab
            }
            .accessibilityIdentifier("SidebarTab_\(tab.rawValue)")
            .tag(tab)
    }
}

/// 响应式主内容区域
/// 响应式主内容区域视图
/// 负责根据侧边栏选中项动态分发内容视图，支持跨平台的导航逻辑一致性
@MainActor
struct AdaptiveDetailView: View {
    @Environment(AppStore.self) var store
    @Environment(Router.self) var router
    @Binding var selectedTab: AppTab
    @Binding var selection: SidebarSelection?
    // // @Binding var languageForceUpdate: Bool
    var heroNamespace: Namespace.ID

    init(selectedTab: Binding<AppTab>, selection: Binding<SidebarSelection?>, heroNamespace: Namespace.ID) {
        self._selectedTab = selectedTab
        self._selection = selection
        self.heroNamespace = heroNamespace
    }

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.path) {
            Group {
                switch selectedTab {
                case .knowledge:
                    DetailContentView(selection: $selection, selectedTab: $selectedTab)
                case .chat:
                    ChatView(selectedTab: $selectedTab)
                case .graph:
                    GraphContainerView(heroNamespace: heroNamespace, selectedTab: $selectedTab)
                case .synthesis:
                    SynthesisView(selection: $selection, selectedTab: $selectedTab)
                case .ingest:
                    IngestView(selectedTab: $selectedTab)
                }
            }
            .navigationDestination(for: AppRoute.self) { route in
                makeDestinationView(for: route)
            }
            .navigationDestination(for: KnowledgePage.self) { page in
                makePageDetailView(for: page)
            }
        }
        .id(selectedTab)
    }

    /// 根据路由构建对应的内容视图，提供单元测试直接调用的入口
    /// - Parameter route: 路由目的地类型 AppRoute
    /// - Returns: 目标内容视图
    @ViewBuilder

    /// 创建DestinationView
    func makeDestinationView(for route: AppRoute) -> some View {
        ViewFactory.makeView(for: route)
    }

    /// 根据知识库页面构建对应的详情视图，提供单元测试直接调用的入口
    /// - Parameter page: 知识库页面数据模型
    /// - Returns: 页面详情视图
    @ViewBuilder

    /// 创建PageDetailView
    func makePageDetailView(for page: KnowledgePage) -> some View {
        ViewFactory.makeView(for: .pageDetail(id: page.id))
    }
}
