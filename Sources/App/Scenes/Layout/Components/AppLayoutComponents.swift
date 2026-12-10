//
//  AppLayoutComponents.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 应用层
//  核心职责：SwiftUI 视图组件，构建应用的导航、侧边栏、布局等 UI 结构。
//
import SwiftUI
import UFPCore
import UFPDesignSystem

extension ContentView {
    
    // MARK: - Main Containers
    
    @ViewBuilder

    /// mainContainer
    /// - Parameter tintColor: 着色Color
    func mainContainer(tintColor: Color) -> some View {
        if authSession.isLoggedIn || authSession.isGuest {
            Group {
                if let vaultID = vaultService.selectedVaultID {
                    mainContent(tintColor: tintColor)
                        // 桌面分栏持有原生窗口工具栏，切换笔记本时保留分栏实例。
                        .id(idiom == .mac && appEnv.screenClass != .compact ? nil : vaultID)
                        .transition(.opacity)
                } else {
                    NavigationStack {
                        NotebookHubView()
                            .id(router.languageForceUpdate)
                    }
                    .id("NotebookHub")
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        } else {
            AuthView()
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
    
    @ViewBuilder

    /// mainContent
    /// - Parameter tintColor: 着色Color
    func mainContent(tintColor: Color) -> some View {
        ZStack {
            adaptiveTabView(tintColor: tintColor)
            
            globalOverlaySheets()
            
            // 辅助退出入口：根据导航布局策略决策是否挂载辅助退出按钮
            if navigationLayoutPolicy.enablesAuxiliaryExitAccess {
                Button {
                    vaultService.exitVault()
                } label: {
                    Color.clear
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("UITest_ExitVaultButton")
                .frame(width: DesignTokens.Metrics.uiTestButtonSize, height: DesignTokens.Metrics.uiTestButtonSize)
                .position(x: DesignTokens.Metrics.uiTestButtonSize / 2, y: DesignTokens.Metrics.uiTestButtonSize / 2)
            }
        }
        .appToast()
    }

    /// 渲染适配当前硬件平台与策略模式下的核心 TabView/SplitView 容器
    /// - Parameter tintColor: 全局着色色彩
    /// - Returns: 返回经过平台决策后的主内容容器视图
    @ViewBuilder
    private func adaptiveTabView(tintColor: Color) -> some View {
        if idiom == .mac {
            // 1. macOS 桌面端运行环境：非 compact 屏使用 2 栏 SplitView，紧凑屏降级为 TabView
            if appEnv.screenClass != .compact {
                adaptiveSplitView(tintColor: tintColor)
            } else {
                if #available(iOS 18.0, macOS 15.0, *) {
                    modernTabView(tintColor: tintColor)
                } else {
                    legacyTabView(tintColor: tintColor)
                }
            }
        } else {
            // 2. iOS/iPadOS 移动端与平板运行环境：遵循布局策略与屏幕类型
            if navigationLayoutPolicy.prefersLegacyTabView {
                legacyTabView(tintColor: tintColor)
            } else if appEnv.screenClass != .compact {
                if #available(iOS 18.0, macOS 15.0, *) {
                    modernTabView(tintColor: tintColor)
                } else {
                    legacyTabView(tintColor: tintColor)
                }
            } else {
                if #available(iOS 18.0, macOS 15.0, *) {
                    modernTabView(tintColor: tintColor)
                } else {
                    legacyTabView(tintColor: tintColor)
                }
            }
        }
    }

    /// 渲染全局弹出的各种 Sheet 及悬浮引导图层
    /// - Returns: 返回附加了各种 sheet 和浮层的 overlay 视图
    @ViewBuilder
    private func globalOverlaySheets() -> some View {
        @Bindable var store = store
        @Bindable var router = router
        
        Color.clear
            .appAdaptiveSheet(isPresented: $store.showCreateSheet, preset: .standard) {
                CreatePageView()
                    .applySettingsPresentationSizing(screenClass: appEnv.screenClass)
            }
            
            // 统一挂载性能监控 Sheet，避免分散在互斥视图分支导致状态丢失
            .appAdaptiveSheet(isPresented: $store.showPerfDashboard, preset: .large) {
                PerformanceDashboardView(service: store.performanceService, isPresentedAsSheet: true)
            }
            .background {
                ZStack {
                    // 全局奖章奖励弹窗
                    if let medal = medalService.newlyEarnedMedal {
                        MedalRewardPopup(medal: medal) {
                            withAnimation(.spring()) {
                                medalService.dismissNewlyEarnedMedal()
                            }
                        }
                        .zIndex(DesignTokens.ZIndex.medalPopup)
                        .transition(.asymmetric(insertion: .opacity, removal: .scale.combined(with: .opacity)))
                    }
                    
                    // 功能引导弹窗 (Coach Marks)
                    if let coachMark = store.pendingCoachMark {
                        CoachMarkOverlay(type: coachMark, selectedTab: $router.selectedTab) {
                            store.pendingCoachMark = nil
                        }
                        .zIndex(DesignTokens.ZIndex.coachMark)
                    }
                }
            }
    }
    
    // MARK: - iPad/Mac Adaptive SplitView
    
    @ViewBuilder

    /// adaptive拆分View
    /// - Parameter tintColor: 着色Color
    func adaptiveSplitView(tintColor: Color) -> some View {
        @Bindable var store = store
        @Bindable var router = router
        Group {
            if idiom == .mac {
                // macOS 统一使用单一 2 栏 NavigationSplitView，消除切 Tab 重建闪烁；
                // 主侧边栏伸展按钮保留系统原生位置（左侧窗体交通灯右侧），符合 Apple macOS HIG；
                // 知识库二级导航内嵌在 detail 左侧，由 detail 工具栏的 secondaryVisibility 按钮平滑折叠/展开。
                NavigationSplitView(columnVisibility: $splitColumnVisibility) {
                    AdaptiveSidebarView(selectedTab: $router.selectedTab)
                        .macSidebarColumnWidth()
                } detail: {
                    HStack(spacing: 0) {
                        if router.selectedTab == .knowledge && isKnowledgeSidebarVisible {
                            SidebarView(heroNamespace: heroNamespace, selection: $router.sidebarSelection)
                                .frame(width: DesignTokens.Metrics.macSidebarWidth)
                                .transition(.move(edge: .leading).combined(with: .opacity))

                            Divider()
                                .background(Color.appBorder.opacity(DesignTokens.Opacity.soft))
                        }

                        AdaptiveDetailView(selectedTab: $router.selectedTab, selection: $router.sidebarSelection, heroNamespace: heroNamespace)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .id(vaultService.selectedVaultID)
                    .appCustomSidebarToggle(
                        visibility: $splitColumnVisibility,
                        secondaryVisibility: router.selectedTab == .knowledge ? $isKnowledgeSidebarVisible : nil
                    )
                }
            } else if router.selectedTab == .knowledge {
                NavigationSplitView(columnVisibility: $splitColumnVisibility) {
                    AdaptiveSidebarView(selectedTab: $router.selectedTab)
                        .macSidebarColumnWidth()
                        .appHideSystemSidebarToggle()
                } content: {
                    SidebarView(heroNamespace: heroNamespace, selection: $router.sidebarSelection)
                } detail: {
                    AdaptiveDetailView(selectedTab: $router.selectedTab, selection: $router.sidebarSelection, heroNamespace: heroNamespace)
                        .appCustomSidebarToggle(visibility: $splitColumnVisibility)
                }
            } else {
                NavigationSplitView(columnVisibility: $splitColumnVisibility) {
                    AdaptiveSidebarView(selectedTab: $router.selectedTab)
                        .macSidebarColumnWidth()
                        .appHideSystemSidebarToggle()
                } detail: {
                    AdaptiveDetailView(selectedTab: $router.selectedTab, selection: $router.sidebarSelection, heroNamespace: heroNamespace)
                        .appCustomSidebarToggle(visibility: $splitColumnVisibility)
                }
            }
        }
        .tint(tintColor)
        .commandPaletteSheet(isPresented: $router.showCommandPalette)
    }
    
    // MARK: - TabViews

    @available(iOS 18.0, macOS 15.0, *)
    @ViewBuilder

    /// modernTabView
    /// - Parameter tintColor: 着色Color
    func modernTabView(tintColor: Color) -> some View {
        @Bindable var store = store
        @Bindable var router = router
        TabView(selection: $router.selectedTab) {
            Tab(AppTab.knowledge.displayTitle, systemImage: AppTab.knowledge.icon, value: AppTab.knowledge) {
                knowledgeTabContent
                    .appHiddenTabBarBackground()
            }
            .accessibilityIdentifier("Knowledge")

            Tab(AppTab.chat.displayTitle, systemImage: AppTab.chat.icon, value: AppTab.chat) {
                chatTabContent
                    .appHiddenTabBarBackground()
            }
            .accessibilityIdentifier("Chat")

            Tab(AppTab.ingest.displayTitle, systemImage: AppTab.ingest.icon, value: AppTab.ingest) {
                ingestTabContent
                    .appHiddenTabBarBackground()
            }
            .accessibilityIdentifier("Ingest")

            Tab(AppTab.synthesis.displayTitle, systemImage: AppTab.synthesis.icon, value: AppTab.synthesis) {
                synthesisTabContent
                    .appHiddenTabBarBackground()
            }
            .accessibilityIdentifier("Synthesis")

            Tab(AppTab.graph.displayTitle, systemImage: AppTab.graph.icon, value: AppTab.graph) {
                graphTabContent
                    .appHiddenTabBarBackground()
            }
            .accessibilityIdentifier("Graph")
        }
        .appTabViewSidebarAdaptable()
        .applyTabViewCommonModifiers(tintColor: tintColor, deepLinkService: deepLinkService, showCommandPalette: $router.showCommandPalette, consumeDeepLink: consumeDeepLink)
    }
    
    @ViewBuilder

    /// legacyTabView
    /// - Parameter tintColor: 着色Color
    func legacyTabView(tintColor: Color) -> some View {
        @Bindable var store = store
        @Bindable var router = router
        TabView(selection: $router.selectedTab) {
            knowledgeTabContent
                .tabItem {
                    Label(AppTab.knowledge.displayTitle, systemImage: AppTab.knowledge.icon)
                }
                .accessibilityIdentifier("Knowledge")
                .tag(AppTab.knowledge)

            chatTabContent
                .accessibilityIdentifier("Chat")
                .tabItem {
                    Label(AppTab.chat.displayTitle, systemImage: AppTab.chat.icon)
                }
                .tag(AppTab.chat)

            ingestTabContent
                .accessibilityIdentifier("Ingest")
                .tabItem {
                    Label(AppTab.ingest.displayTitle, systemImage: AppTab.ingest.icon)
                }
                .tag(AppTab.ingest)

            synthesisTabContent
                .accessibilityIdentifier("Synthesis")
                .tabItem {
                    Label(AppTab.synthesis.displayTitle, systemImage: AppTab.synthesis.icon)
                }
                .tag(AppTab.synthesis)

            graphTabContent
                .accessibilityIdentifier("Graph")
                .tabItem {
                    Label(AppTab.graph.displayTitle, systemImage: AppTab.graph.icon)
                }
                .tag(AppTab.graph)
        }
        .appTabViewSidebarAdaptable()
        .applyTabViewCommonModifiers(tintColor: tintColor, deepLinkService: deepLinkService, showCommandPalette: $router.showCommandPalette, consumeDeepLink: consumeDeepLink)
    }
    
    // MARK: - Tab Contents
    
    @ViewBuilder
    var knowledgeTabContent: some View {
        @Bindable var router = router
        if appEnv.screenClass == .compact {
            NavigationStack(path: $router.path) {
                KnowledgePageListView()
                    .id(router.languageForceUpdate)
                    .navigationDestination(for: AppRoute.self) { route in
                        ViewFactory.makeView(for: route)
                    }
                    .navigationDestination(for: SidebarSelection.self) { selection in
                        ViewFactory.makeView(for: selection.asRoute())
                    }
                    .navigationDestination(for: KnowledgePage.self) { page in
                        ViewFactory.makeView(for: .pageDetail(id: page.id))
                    }
                    .navigationDestination(for: SidebarRootRoute.self) { _ in
                        SidebarView(heroNamespace: heroNamespace, selection: $router.sidebarSelection)
                    }
            }
        } else {
            NavigationView(selectedTab: $router.selectedTab, heroNamespace: heroNamespace)
                .id(router.languageForceUpdate)
        }
    }
    
    @ViewBuilder
    var chatTabContent: some View {
        @Bindable var router = router
        standardTabContent {
            ChatView(selectedTab: $router.selectedTab)
        }
    }
    
    @ViewBuilder
    var graphTabContent: some View {
        @Bindable var router = router
        standardTabContent {
            GraphContainerView(heroNamespace: heroNamespace, selectedTab: $router.selectedTab)
        }
    }
    
    @ViewBuilder
    var synthesisTabContent: some View {
        @Bindable var router = router
        standardTabContent {
            SynthesisView(selection: $router.sidebarSelection, selectedTab: $router.selectedTab)
        }
    }

    @ViewBuilder
    var ingestTabContent: some View {
        @Bindable var router = router
        standardTabContent {
            IngestView(selectedTab: $router.selectedTab)
        }
    }

    /// 消费当前挂起的深度路由链接，并触发全局 UI 的无转场或 Tab 页切换
    func consumeDeepLink() {
        // 关键过程：从服务容器提取未消费的挂起链接，并在取出时自动清空挂起状态
        guard let link = deepLinkService.consumeDeepLink() else { return }
        
        switch link {
        case .openPage(let id):
            // 直达特定笔记详情页
            router.navigateToPage(id: id)
            
        case .openPageByTitle(let t):
            // 根据标题异步查找对应笔记，成功后跳转
            Task {
                if let p = await store.pageByTitle(t) {
                    await MainActor.run { router.navigateToPage(id: p.id) }
                }
            }
            
        case .search(let query):
            // 🟢 切换至搜索 Tab，并注入待搜索关键词
            router.navigateToTool(.search)
            store.searchStore.searchText = query
            
        case .create:
            // 🟢 补全：拉起全局新建卡片 Sheet 弹窗，用户可随时输入
            store.showCreateSheet = true
            
        case .ingest:
            // 🟢 补全：快捷切换到“知识摄入中心” Tab
            router.navigateToTool(.ingest)
            
        case .graph:
            // 🟢 补全：快捷切换到“知识关系图谱” Tab
            router.navigateToTool(.graph)
            
        case .chat:
            // 🟢 补全：快捷切换到“AI 智能对话” Tab
            router.navigateToTool(.chat)

        case .taskCenter:
            // 🟢 补全：从灵动岛点击直达“任务中心”
            router.navigateToTool(.taskCenter)
        }
    }
}

// MARK: - 侧边栏列宽修饰器
// 侧边栏列宽修饰器已统一收敛至 PlatformModifiers.swift (macSidebarColumnWidth)，消除重复定义。
