//
//  GraphView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：构建 Graph 界面的 UI 视图层组件。
//
import SwiftUI
import Observation
import UFPDesignSystem

// MARK: - 图谱容器
@MainActor
/// 知识图谱顶层容器
/// 负责管理图谱画布、统计信息、过滤器及详情卡片的组合布局
struct GraphContainerView: View {
    @Environment(AppStore.self) var appStore
    @Environment(KnowledgeStore.self) var store
    @Environment(Router.self) var router
    var heroNamespace: Namespace.ID
    @Binding var selectedTab: AppTab
    @Environment(ThemeManager.self) var themeManager
    @Environment(\.interfaceIdiom) private var idiom
    @State private var viewModel = GraphViewModel()
    @StateObject private var tooltipManager = TooltipManager.shared
    /// Bug #67 修复：保存布局 Task 引用，新布局启动前取消旧任务，避免竞态覆盖。
    @State private var layoutTask: Task<Void, Never>?

    /// 每个节点最多保留的重要连线数
    private var maxEdgesPerNode: Int { GraphConstants.maxEdgesPerNode }

    /// 动态过滤后的边列表：每节点仅保留最重要 K 条连线，避免密集时视觉混乱。
    /// Bug #68 修复：改为读取缓存，避免在 body 中重复计算 3 次。
    private var currentFilteredEdges: [GraphEdge] {
        viewModel.cachedFilteredEdges
    }

    /// 是否正在截断连线
    /// Bug #68 修复：改为读取缓存，避免重复计算。
    private var isTruncatingEdges: Bool {
        viewModel.cachedIsTruncatingEdges
    }

    /// 重新计算过滤后的边列表并缓存到 viewModel。
    /// 在 nodes/edges/filterType 变化时调用。
    private func refreshFilteredEdgesCache() {
        let filteredNodes = viewModel.getFilteredNodes()
        let allEdges = viewModel.getFilteredEdges(for: filteredNodes)
        let filteredIDs = Set(filteredNodes.map(\.id))

        // 计算每条边的权重（两端节点 linkCount 之和）
        var edgeWeights: [UUID: Int] = [:]
        for edge in allEdges where filteredIDs.contains(edge.source) && filteredIDs.contains(edge.target) {
            let srcLinks = viewModel.nodes.first(where: { $0.id == edge.source })?.linkCount ?? 0
            let tgtLinks = viewModel.nodes.first(where: { $0.id == edge.target })?.linkCount ?? 0
            edgeWeights[edge.id] = srcLinks + tgtLinks
        }

        // 按每个 source 节点分组，取 Top K 权重边
        let groupedBySource = Dictionary(grouping: allEdges) { $0.source }
        let topEdges = groupedBySource.flatMap { _, edges in
            edges.sorted { (edgeWeights[$0.id] ?? 0) > (edgeWeights[$1.id] ?? 0) }
                .prefix(maxEdgesPerNode)
        }

        viewModel.cachedFilteredEdges = topEdges

        // 计算是否截断
        let relevantEdges = allEdges.filter { filteredIDs.contains($0.source) && filteredIDs.contains($0.target) }
        viewModel.cachedIsTruncatingEdges = relevantEdges.count > topEdges.count
    }

    var body: some View {
        // 强制 @Observable 追踪：确保 store.pages 变更时触发重绘
        ZStack {
            // 始终捕获画布尺寸，避免鸡-蛋死锁：
            // nodes 为空 → 不渲染 GraphCanvasView → GeometryReader 不触发
            // → graphSize=.zero → layoutGraph() 守卫失败 → nodes 永远为空
            GeometryReader { geometry in
                Color.clear
                    .onAppear { viewModel.graphSize = geometry.size }
                    .onChange(of: geometry.size) { _, newSize in viewModel.graphSize = newSize }
            }
            themeManager.pageBackground()
                .ignoresSafeArea()

            if idiom == .mac && viewModel.show3D {
                // macOS 桌面端原位无缝铺满整个图谱工作区展示 3D 视图，避免小黑条 sheet 割裂感
                Graph3DView(selectedNodeID: $viewModel.selectedNodeID, isFullScreen: $viewModel.show3D)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
            } else if viewModel.isLayouting {
                // 首次加载中：显示加载指示器，避免闪烁空状态视图
                VStack(spacing: DesignTokens.Spacing.standardPadding) {
                    ProgressView()
                        .controlSize(.large)
                    Text(L10n.Common.loading)
                        .font(.subheadline)
                        .foregroundStyle(.appSecondary)
                }
            } else if viewModel.nodes.isEmpty {
                AppEmptyState.withAction(
                    icon: DesignTokens.Icons.circleGrid3x3Fill,
                    title: L10n.Graph.emptyTitle,
                    description: L10n.Graph.emptyDesc,
                    actionLabel: L10n.Graph.startBuilding,
                    actionRole: .primary,
                    actionHandler: { selectedTab = .ingest }
                )
            } else {
                // 2. 主体布局：标题/过滤项 + 画布
                VStack(spacing: DesignTokens.Spacing.medium) {
                    // 顶部非描边区域：统计与过滤器
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                        graphStatsBar
                        
                        GraphFilterPillsView(
                            filterType: $viewModel.filterType,
                            tooltipManager: tooltipManager
                        )
                    }
                    .padding(.horizontal, DesignTokens.Spacing.standardPadding)
                    .padding(.top, DesignTokens.Spacing.medium)
                    .zIndex(10) // 确保在画布之上

                    // 核心绘图区：应用柔和边框与裁剪
                    ZStack {
                        GraphCanvasView(
                            nodes: $viewModel.nodes,
                            filteredEdges: currentFilteredEdges,
                            provider: appStore,
                            filterType: viewModel.filterType,
                            useClustering: viewModel.useClustering,
                            selectedNodeID: $viewModel.selectedNodeID,
                            isAnimating: $viewModel.isAnimating,
                            scale: $viewModel.scale,
                            lastScale: $viewModel.lastScale,
                            offset: $viewModel.offset,
                            lastOffset: $viewModel.lastOffset,
                            graphSize: $viewModel.graphSize,
                            heroNamespace: heroNamespace
                        ) { node in
                            handleNodeTap(node)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            dismissCard()
                        }
                        // MARK: - A11y 专项适配
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel(L10n.Graph.accessibility.canvasLabel)
                        .accessibilityHint(L10n.Graph.accessibility.canvasHint)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        // 缩放工具栏内嵌于画布卡片，避免悬浮在工作区外或与状态栏错位
                        if !viewModel.nodes.isEmpty {
                            zoomControls
                                .padding(.trailing, DesignSystem.Graph.toolbarPaddingTrailing)
                                .padding(.bottom, zoomControlsBottomPadding)
                                .animation(DesignTokens.Animations.Interaction.standardAnimation, value: viewModel.selectedNodeID)
                        }
                    }
                    .containerCardStyle()
                    .padding(.horizontal, DesignTokens.Spacing.standardPadding)
                    .padding(.bottom, DesignTokens.Spacing.standardPadding)
                }
            }
        }
        .onReceive(AppEventBus.shared.subscribe()) { event in
            switch event {
            case .pagesCleared, .graphRelayoutRequested:
                layoutGraph()
            default: break
            }
        }
        // macOS 3D 原位铺满时进入沉浸模式，隐藏右上角用户头像，避免遮挡 3D 控件
        .appTabToolbar(title: L10n.Graph.title, showUserProfileMenu: !(idiom == .mac && viewModel.show3D)) {
            if idiom == .mac && !viewModel.show3D {
                Button {
                    withAnimation(DesignTokens.Animations.Interaction.standardAnimation) {
                        viewModel.showInsights.toggle()
                    }
                } label: {
                    Image(systemName: DesignTokens.Icons.sidebarToggle)
                        .scaleEffect(x: -1, y: 1)
                }
                .appToolbarButtonStyle()
                .accessibilityIdentifier(FeatureConstants.GraphAccessibilityID.insightsToggle)
                .accessibilityLabel(L10n.Graph.insights)
                .help(L10n.Graph.insights)
            }
        }
        .appToolbarBackgroundHidden()
        .onChange(of: store.pages.map(\.id)) { _, _ in layoutGraph() }
        // Bug #68 修复：filterType 变化时刷新边过滤缓存，无需重新布局。
        .onChange(of: viewModel.filterType) { _, _ in refreshFilteredEdgesCache() }
        .onChange(of: viewModel.graphSize) { oldSize, newSize in
            guard newSize != .zero else { return }
            if oldSize == .zero || viewModel.nodes.isEmpty {
                layoutGraph()
            }
        }
        .task {
            if store.pages.isEmpty {
                await store.refresh()
            }
            if viewModel.nodes.isEmpty {
                layoutGraph()
            }
        }
        .appAdaptiveSheet(isPresented: Binding(
            get: { idiom != .mac && viewModel.showInsights },
            set: { viewModel.showInsights = $0 }
        ), preset: .large) {
            insightsPanel
        }
        .appFullScreenCover(isPresented: Binding(
            get: { idiom != .mac && viewModel.show3D },
            set: { viewModel.show3D = $0 }
        )) {
            NavigationStack {
                Graph3DView(selectedNodeID: $viewModel.selectedNodeID, isFullScreen: $viewModel.show3D)
            }
        }
        .overlay(alignment: .bottom) {
            // 4. 详情卡片（macOS 处于 3D 模式时由 Graph3DView 内部信息栏接管）
            if !(idiom == .mac && viewModel.show3D),
               let selectedID = viewModel.selectedNodeID,
               let page = store.pages.first(where: { $0.id == selectedID }) {
                GraphSelectedNodeCard(page: page)
                    .padding(.bottom, DesignTokens.Spacing.loosePadding)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        // 洞察侧栏需在缩放浮层之后挂载，避免浮层以含侧栏的整窗宽度定位而越出图谱工作区
        .modifier(MacGraphInspectorModifier(isMac: idiom == .mac, viewModel: viewModel, onSelectNode: { nodeID in
            if let node = viewModel.nodes.first(where: { $0.id == nodeID }) {
                handleNodeTap(node)
            }
        }))
    }

    /// 缩放工具栏距画布底部的内边距：
    /// macOS 与左下角节点详情卡保持同一条底边，iOS/watch 选中节点时上移避让详情卡。
    private var zoomControlsBottomPadding: CGFloat {
        if idiom == .mac {
            return DesignTokens.Spacing.loosePadding
        }
        return viewModel.selectedNodeID != nil
            ? DesignSystem.Graph.toolbarPaddingBottomExpanded
            : DesignSystem.Graph.toolbarPaddingBottomDefault
    }

    /// 2D 图谱缩放工具栏（统一浮层样式）
    private var zoomControls: some View {
        GraphZoomControls(
            scale: $viewModel.scale,
            lastScale: $viewModel.lastScale,
            offset: $viewModel.offset,
            lastOffset: $viewModel.lastOffset,
            show3D: $viewModel.show3D,
            onRelayout: layoutGraph,
            onFitToScreen: fitToScreen
        )
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.standardRadius))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Spacing.standardRadius)
                .stroke(Color.appBorder.opacity(DesignTokens.Colors.Opacity.disabledOpacity), lineWidth: DesignTokens.Spacing.borderWidth)
        )
    }

    /**
     * @description: 关闭当前选中的节点详情卡片并停止高亮动画
     * @return {*}
     */
    private func dismissCard() {
        withAnimation(DesignTokens.Animation.standard) {
            viewModel.selectedNodeID = nil
            viewModel.isAnimating = false
        }
    }

    /**
     * @description: 处理节点点击事件：原地高亮切换选中状态与关联边，不强行平移/缩放画布导致全图晃动
     * @param {GraphNode} node 被点击的节点对象
     * @return {*}
     */
    private func handleNodeTap(_ node: GraphNode) {
        withAnimation(DesignTokens.Animation.standard) {
            if viewModel.selectedNodeID == node.id {
                viewModel.selectedNodeID = nil
                viewModel.isAnimating = false
            } else {
                viewModel.selectedNodeID = node.id
                viewModel.isAnimating = false
            }
        }
        HapticFeedback.shared.trigger(.selection)
    }

    /**
     * @description: 渲染图谱顶部的统计信息栏与洞察分析入口
     * @return {View}
     */
    private var graphStatsBar: some View {
        Button(action: {
            HapticFeedback.shared.trigger(.selection)
            computeInsights()
            viewModel.showInsights = true
        }) {
            HStack(spacing: DesignTokens.SystemSpacing.small) {
                chipIcon(DesignTokens.Icons.sparkles, color: .appAccent)

                Text(L10n.Graph.nodesConnections(viewModel.getFilteredNodes().count, currentFilteredEdges.count))
                    .font(.system(size: DesignTokens.Typography.microFontSize, weight: .bold))
                    .foregroundStyle(.appSecondary)

                if isTruncatingEdges {
                    Text(L10n.Graph.edgeTruncationHint(maxEdgesPerNode))
                        .font(.system(size: DesignTokens.Typography.microFontSize, weight: .regular))
                        .foregroundStyle(.appSecondary.opacity(DesignTokens.Opacity.dim))
                }

                chipIcon(DesignTokens.Icons.forward, color: .appAccent.opacity(DesignTokens.Colors.Opacity.softOpacity))
            }
            .padding(.horizontal, DesignSystem.Chip.horizontalPadding)
            .padding(.vertical, DesignSystem.Chip.verticalPadding)
            .background(
                Capsule()
                    .fill(Color.appAccent.opacity(DesignTokens.SystemOpacity.ghost))
            )
            .overlay(
                Capsule()
                    .stroke(Color.appAccent.opacity(DesignTokens.SystemOpacity.glass), lineWidth: DesignTokens.Spacing.borderWidth)
            )
            .shadow(color: .black.opacity(DesignTokens.SystemOpacity.faint), radius: DesignTokens.SystemSpacing.tiny, x: 0, y: DesignTokens.Spacing.borderWidth)
        }
        .buttonStyle(.plain)
        .contentShape(Capsule())
        // MARK: - A11y 专项适配
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L10n.Graph.accessibility.statsBarLabel)
        .accessibilityValue(L10n.Graph.nodesConnections(viewModel.getFilteredNodes().count, viewModel.getFilteredEdges(for: viewModel.getFilteredNodes()).count))
        .accessibilityHint(L10n.Graph.accessibility.statsBarHint)
    }

    /// 统计栏芯片图标，消除 3 处重复的 Image+font+foregroundStyle 链
    @ViewBuilder
    private func chipIcon(_ name: String, color: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: DesignTokens.Typography.microFontSize, weight: .bold))
            .foregroundStyle(color)
    }

    /**
     * @description: 执行洞察分析计算
     * @return {*}
     */
    private func computeInsights() {
        let insights = GraphLayoutProcessor.detectInsights(
            nodes: viewModel.nodes,
            edges: viewModel.edges,
            pages: store.pages
        )
        viewModel.insightSurprising = insights.surprising
        viewModel.insightOrphans = insights.orphans
        viewModel.insightSparse = insights.sparse
        viewModel.insightBridges = insights.bridges
    }

    /**
     * @description: 执行核心布局算法：将 KnowledgePages 转换为 GraphNodes 与 Edges，并应用自适应缩放
     * @return {*}
     */
    private func layoutGraph() {
        guard viewModel.graphSize != .zero else { return }
        let pages = store.pages
        if pages.isEmpty {
            viewModel.nodes = []
            viewModel.edges = []
            viewModel.isLayouting = false
            return
        }

        viewModel.isLayouting = true
        // Bug #67 修复：取消未完成的旧布局任务，避免快速连续触发时后启动的旧任务
        // 先完成并覆盖最新数据。
        layoutTask?.cancel()
        layoutTask = Task {
            let canvasSize = viewModel.graphSize
            let pagesSnapshot = pages
            let result = await Task.detached {
                return GraphLayoutProcessor.layout(
                    pages: pagesSnapshot,
                    linkResolver: { t in pagesSnapshot.first(where: { $0.title == t }) },
                    canvasSize: canvasSize
                )
            }.value
            // 若任务被取消，丢弃结果。
            if Task.isCancelled { return }
            await MainActor.run {
                viewModel.nodes = result.nodes
                viewModel.edges = result.edges
                viewModel.isLayouting = false
                // Bug #68 修复：布局完成后刷新边过滤缓存。
                refreshFilteredEdgesCache()
                fitToScreen()
            }
        }
    }

    /**
     * @description: 计算最佳缩放比例与偏移量，使所有节点完整展示在屏幕视野内
     * @return {*}
     */
    private func fitToScreen() {
        // Bug #69 修复：补充 graphSize != .zero 守卫，避免除零产生 NaN/负数缩放。
        guard !viewModel.nodes.isEmpty, viewModel.graphSize != .zero else { return }
        let minX = viewModel.nodes.map(\.position.x).min() ?? 0
        let maxX = viewModel.nodes.map(\.position.x).max() ?? 0
        let minY = viewModel.nodes.map(\.position.y).min() ?? 0
        let maxY = viewModel.nodes.map(\.position.y).max() ?? 0
        let padding: CGFloat = DesignSystem.Graph.layoutPadding
        let scaleX = (viewModel.graphSize.width - padding * 2) / max(maxX - minX, DesignSystem.Graph.minLayoutDimension)
        let scaleY = (viewModel.graphSize.height - padding * 2) / max(maxY - minY, DesignSystem.Graph.minLayoutDimension)
        let targetScale = min(max(min(scaleX, scaleY), DesignSystem.Graph.minScale), DesignSystem.Graph.maxScale)
        let targetOffsetX = (viewModel.graphSize.width / 2 - (minX + maxX) / 2) * targetScale
        let targetOffsetY = (viewModel.graphSize.height / 2 - (minY + maxY) / 2) * targetScale
        withAnimation(.spring()) {
            viewModel.scale = targetScale
            viewModel.offset = CGSize(width: targetOffsetX, height: targetOffsetY)
            viewModel.lastScale = targetScale
            viewModel.lastOffset = viewModel.offset
        }
    }
    
    /**
     * @description: 渲染图谱洞察侧边面板
     * @return {View}
     */
    private var insightsPanel: some View {
        AppSheetContainer(title: L10n.Graph.insights, mode: .inspector()) {
            GraphInsightsPanel(
                surprising: viewModel.insightSurprising,
                orphans: viewModel.insightOrphans,
                sparse: viewModel.insightSparse,
                bridges: viewModel.insightBridges,
                nodes: viewModel.nodes,
                onSelectNode: { nodeID in
                    if let node = viewModel.nodes.first(where: { $0.id == nodeID }) {
                        handleNodeTap(node)
                    }
                    viewModel.showInsights = false
                }
            )
        }
    }
}

/// 仅在 macOS 桌面端挂载图谱洞察 `.inspector` 栏，避免在 iOS `TabView` 内干扰布局
private struct MacGraphInspectorModifier: ViewModifier {
    let isMac: Bool
    @Bindable var viewModel: GraphViewModel
    let onSelectNode: (UUID) -> Void

    func body(content: Content) -> some View {
        if isMac {
            content.inspector(isPresented: $viewModel.showInsights) {
                GraphInsightsPanel(
                    surprising: viewModel.insightSurprising,
                    orphans: viewModel.insightOrphans,
                    sparse: viewModel.insightSparse,
                    bridges: viewModel.insightBridges,
                    nodes: viewModel.nodes,
                    onSelectNode: onSelectNode
                )
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(FeatureConstants.GraphAccessibilityID.insightsPanel)
                .inspectorColumnWidth(
                    min: DesignTokens.Metrics.snapshotSidebarWidth,
                    ideal: DesignTokens.Spacing.Sidebar.popoverDefaultWidth,
                    max: DesignTokens.Spacing.Decorator.desktopSheetMinWidth
                )
            }
        } else {
            content
        }
    }
}
