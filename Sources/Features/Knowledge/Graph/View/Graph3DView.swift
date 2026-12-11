//
//  Graph3DView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：3D 知识宇宙顶层视图，组合离线 3D 渲染组件、深海星云背景、
//           左上角语义过滤胶囊、实时 FPS 监控及聚焦详情浮栏。
//

import SwiftUI
import Dependencies
import UFPDesignSystem

// MARK: - 3D 图谱视图私有常量

private enum Graph3DViewConstants {
    /// 3D 图谱描述文本最大宽度 (240pt)
    static let descriptionMaxWidth: CGFloat = 240
    /// 深海宇宙星云径向光晕结束半径 (900pt)
    static let nebulaEndRadius: CGFloat = 900
    /// 真实 FPS 采样初始基线
    static let initialFPS: Double = GraphConstants.ThreeD.baseFPS
    /// 首帧渲染兜底超时（秒），防止宿主页异常时加载占位永久停留
    static let firstFrameFallbackSeconds: Double = 6
}

// MARK: - 3D 图谱容器

/// 3D 知识图谱视图
@MainActor
struct Graph3DView: View {
    @Dependency(\.toastService) private var toastManager
    @Environment(KnowledgeStore.self) var store
    @Environment(Router.self) var router
    @Environment(\.interfaceIdiom) private var idiom

    @Binding var selectedNodeID: UUID?
    @Binding var isFullScreen: Bool

    @State private var filterType: PageType?
    @State private var autoRotate = false
    @State private var showParticles = true
    @State private var showLabels = true
    @State private var hideControls = false
    @State private var cameraAction: Graph3DCameraAction?
    @State private var fps: Double = Graph3DViewConstants.initialFPS
    @State private var buildResult = Graph3DBuildResult(payload: .empty, validatedSelectedID: nil, neighborIDs: [])
    @State private var isFirstFrameRendered = false

    private var pageLookup: [UUID: KnowledgePage] {
        Dictionary(store.pages.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private var focusedPage: KnowledgePage? {
        guard let activeID = buildResult.validatedSelectedID ?? selectedNodeID else { return nil }
        return pageLookup[activeID]
    }

    private var focusedDegree: Int {
        guard let activeID = focusedPage?.id else { return 0 }
        return buildResult.payload.nodes.first(where: { $0.id == activeID })?.degree ?? 0
    }

    private var neighborPages: [KnowledgePage] {
        buildResult.neighborIDs.compactMap { pageLookup[$0] }
    }

    private var renderOptions: Graph3DRenderOptions {
        Graph3DRenderOptions(
            autoRotate: autoRotate,
            showParticles: showParticles,
            showLabels: showLabels
        )
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            cosmicBackdrop
                .ignoresSafeArea()

            AppGraph3DView(
                payload: buildResult.payload,
                options: renderOptions,
                selectedNodeID: selectedNodeID,
                cameraAction: cameraAction,
                onNodeTap: { tappedID in
                    withAnimation(.appStandard) {
                        selectedNodeID = tappedID
                    }
                },
                onFPSUpdate: { latestFPS in
                    fps = Double(latestFPS)
                },
                onRendered: {
                    withAnimation(.appStandard) {
                        isFirstFrameRendered = true
                    }
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea(edges: isFullScreen ? .all : [])

            if !isFirstFrameRendered && !buildResult.payload.nodes.isEmpty {
                graphLoadingOverlay
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }

            if !hideControls {
                headerHUD
                    .padding(.top, topHeaderPadding)
                    .padding(.leading, DesignTokens.Spacing.widePadding)
                    .padding(.trailing, DesignTokens.Metrics.graphControlWidth)
                    .transition(.opacity)
            }

            fpsIndicator
        }
        .overlay(alignment: .topTrailing) {
            if !hideControls {
                controlsOverlay
                    .padding(.top, (isFullScreen && idiom != .mac) ? DesignTokens.ComponentSpacing.ultra : DesignTokens.Spacing.standardPadding)
                    .padding(.trailing, DesignTokens.Spacing.standardPadding)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                restoreControlsButton
                    .padding(.top, (isFullScreen && idiom != .mac) ? DesignTokens.ComponentSpacing.ultra : DesignTokens.Spacing.standardPadding)
                    .padding(.trailing, DesignTokens.Spacing.standardPadding)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            if let page = focusedPage {
                nodeInfoBar(page: page)
                    .padding(.bottom, isFullScreen ? DesignTokens.Spacing.widePadding : DesignTokens.Spacing.tightPadding)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(PageBackgroundView(accentColor: .appAccent).ignoresSafeArea())
        .ignoresSafeArea(edges: (isFullScreen && idiom != .mac) ? .all : [])
        .adaptiveFullScreenImmersive(isFullScreen)
        .preferredColorScheme(.dark)
        .hideBackButtonIfIOS(isFullScreen)
        .hideNavigationBarIfIOS(isFullScreen)
        .task {
            // 宿主页异常时由兜底超时收起占位，避免遮挡 HUD 与控件
            try? await Task.sleep(for: .seconds(Graph3DViewConstants.firstFrameFallbackSeconds))
            guard !Task.isCancelled else { return }
            withAnimation(.appStandard) {
                isFirstFrameRendered = true
            }
        }
        .onAppear {
            if store.pages.count > GraphConstants.ThreeD.nodeCountDegradeThreshold {
                isFullScreen = false
                toastManager.show(type: .info, message: L10n.Graph.nodesLimitDegradeHint)
                return
            }
            selectedNodeID = nil
            rebuildPayload()
        }
        .onChange(of: store.pages) { _, _ in
            rebuildPayload()
        }
        .onChange(of: filterType) { _, _ in
            rebuildPayload()
        }
        .onChange(of: selectedNodeID) { _, _ in
            rebuildPayload()
        }
        .onChange(of: isFullScreen) { _, newValue in
            if !newValue {
                hideControls = false
            }
        }
    }

    // MARK: - 首帧加载占位

    /// 3D 宿主页冷启动期间的原生占位，避免进入后长时间只见空背景
    private var graphLoadingOverlay: some View {
        VStack(spacing: DesignTokens.Spacing.medium) {
            ProgressView()
                .controlSize(.large)
            Text(L10n.Common.loading)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(DesignTokens.Opacity.subtle))
        }
        .padding(DesignTokens.Spacing.loosePadding)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius, style: .continuous))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 深海星云背景

    private var cosmicBackdrop: some View {
        ZStack {
            LinearGradient(
                colors: [
                    DesignTokens.Colors.Splash.bgStep2,
                    DesignTokens.Colors.Splash.bgStep1,
                    Color.theme.black
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [
                    DesignTokens.Colors.Splash.bgStep3.opacity(DesignTokens.Colors.surfaceOpacity),
                    Color.appAccent.opacity(DesignTokens.Opacity.glass),
                    .clear
                ],
                center: .top,
                startRadius: .zero,
                endRadius: Graph3DViewConstants.nebulaEndRadius
            )
        }
    }

    private var topHeaderPadding: CGFloat {
        (isFullScreen && idiom != .mac)
            ? DesignTokens.ComponentSpacing.ultra
            : DesignTokens.Spacing.standardPadding
    }

    // MARK: - 左上角标题与语义过滤胶囊

    private var headerHUD: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            HStack(spacing: DesignTokens.Spacing.small) {
                Text(L10n.Graph.ThreeD.title)
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)

                Text(L10n.Graph.ThreeD.nodesCountFormat(buildResult.payload.nodes.count))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white.opacity(DesignTokens.Colors.surfaceOpacity))
                    .padding(.horizontal, DesignTokens.Spacing.small)
                    .padding(.vertical, DesignTokens.Spacing.atomic)
                    .background(Color.theme.white.opacity(DesignTokens.Opacity.glass))
                    .clipShape(Capsule())
            }

            if isFullScreen {
                Text(L10n.Graph.ThreeD.description)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(DesignTokens.Opacity.subtle))
                    .frame(maxWidth: Graph3DViewConstants.descriptionMaxWidth, alignment: .leading)
            }

            Graph3DSemanticFilterStrip(filterType: $filterType)
        }
    }

    // MARK: - 实时帧率指示器

    private var fpsIndicator: some View {
        VStack {
            Spacer()
            HStack {
                HStack(spacing: DesignTokens.Spacing.tiny) {
                    Circle()
                        .fill(fpsStatusColor)
                        .frame(width: DesignTokens.SystemSpacing.small, height: DesignTokens.SystemSpacing.small)
                    Text(L10n.Graph.ThreeD.fpsFormat(Int(fps)))
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(DesignTokens.Colors.surfaceOpacity))
                }
                .padding(.horizontal, DesignTokens.Spacing.tightPadding)
                .padding(.vertical, DesignTokens.Spacing.tiny)
                .background(.ultraThinMaterial)
                .clipShape(Capsule())
                .opacity(DesignTokens.Colors.Opacity.translucentOpacity)
                Spacer()
            }
            .padding(.leading, DesignTokens.Spacing.standardPadding)
            .padding(.bottom, isFullScreen ? DesignTokens.ComponentSpacing.ultra : DesignTokens.Spacing.standardPadding)
        }
        .allowsHitTesting(false)
    }

    private var fpsStatusColor: Color {
        if fps > GraphConstants.ThreeD.fpsGoodThreshold {
            return Color.theme.green
        }
        if fps > GraphConstants.ThreeD.fpsWarnThreshold {
            return Color.theme.orange
        }
        return Color.theme.red
    }

    // MARK: - 右侧控制面板与详情浮栏

    private var controlsOverlay: some View {
        Graph3DControlsOverlay(
            autoRotate: $autoRotate,
            filterType: $filterType,
            isFullScreen: $isFullScreen,
            hideControls: $hideControls,
            showParticles: $showParticles,
            showLabels: $showLabels,
            onAutoRotateToggle: { autoRotate.toggle() },
            onResetCamera: { cameraAction = Graph3DCameraAction(command: .reset) },
            onZoomIn: { cameraAction = Graph3DCameraAction(command: .zoomIn) },
            onZoomOut: { cameraAction = Graph3DCameraAction(command: .zoomOut) },
            onParticlesToggle: {
                showParticles.toggle()
                toastManager.show(
                    type: .info,
                    message: showParticles ? L10n.Graph.ThreeD.particlesOn : L10n.Graph.ThreeD.particlesOff
                )
            },
            onLabelsToggle: { showLabels.toggle() }
        )
    }

    private var restoreControlsButton: some View {
        Button {
            withAnimation(.spring()) {
                hideControls = false
            }
        } label: {
            Image(systemName: DesignTokens.Icons.eye)
                .font(.title3)
                .foregroundStyle(.white)
                .padding(Graph3DUIConstants.controlPadding)
                .background(.ultraThinMaterial)
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(FeatureConstants.GraphAccessibilityID.graph3dShowControls)
        .help(L10n.Graph.ThreeD.showControls)
    }

    private func nodeInfoBar(page: KnowledgePage) -> some View {
        Graph3DNodeInfoBar(
            page: page,
            onViewPage: {
                isFullScreen = false
                router.navigateToPage(id: page.id)
            },
            degree: focusedDegree,
            neighbors: neighborPages,
            onSelectNeighbor: { neighborID in
                withAnimation(.appStandard) {
                    selectedNodeID = neighborID
                }
            }
        )
    }

    // MARK: - 状态与数据构图

    private func rebuildPayload() {
        let next = Graph3DDataBuilder.build(
            pages: store.pages,
            filterType: filterType,
            selectedNodeID: selectedNodeID
        )
        buildResult = next
        if selectedNodeID != next.validatedSelectedID {
            selectedNodeID = next.validatedSelectedID
        }
    }
}
