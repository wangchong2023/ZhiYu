//
//  Graph3DOverlayComponents.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/11/25.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层 / 3D 图谱浮层控件
//  核心职责：承载 3D 知识宇宙的交互 HUD 控件（语义筛选胶囊、粒子/标签开关、相机控制条与关联检查浮栏），
//           保持纯 SwiftUI 表达并与底层 WebGL 平台容器完全解耦。
//

import SwiftUI
import UFPDesignSystem

// MARK: - 3D 图谱浮层常量（无对应 DesignToken 的组件私有参数）

enum Graph3DUIConstants {
    static let controlPadding: CGFloat = DesignTokens.SystemSpacing.contentMedium
    static let filterOffsetX: CGFloat = -50
    static let filterOffsetY: CGFloat = -20
    static let filterShadowRadius: CGFloat = DesignTokens.SystemSpacing.element
    static let filterShadowX: CGFloat = -4
    static let filterShadowY: CGFloat = DesignTokens.SystemSpacing.tiny
    static let filterPopupScale: CGFloat = CGFloat(DesignTokens.SystemOpacity.textSecondary)
    static let maxNeighborChips = 4
}

/// 3D 图谱交互动效配置
enum Graph3DSceneConfig {
    static let filterSpringResponse: CGFloat = 0.35
}

// MARK: - Graph3D Controls Overlay

/// 3D 图谱右侧悬浮控制胶囊，提供全屏、粒子流、2D 标签、自动旋转、相机对焦与类型筛选控制
struct Graph3DControlsOverlay: View {
    @Binding var autoRotate: Bool
    @Binding var filterType: PageType?
    @Binding var isFullScreen: Bool
    @Binding var hideControls: Bool
    var showParticles: Binding<Bool> = .constant(true)
    var showLabels: Binding<Bool> = .constant(true)

    let onAutoRotateToggle: () -> Void
    let onResetCamera: () -> Void
    let onZoomIn: () -> Void
    let onZoomOut: () -> Void
    var onParticlesToggle: (() -> Void)?
    var onLabelsToggle: (() -> Void)?

    @State private var showFilterPopup = false
    @State private var isToolbarCollapsed = false

    var body: some View {
        let iconColor: Color = .white

        VStack(spacing: DesignTokens.Spacing.small) {
            // 全屏切换
            controlButton(
                icon: isFullScreen ? DesignTokens.Icons.fullscreenExit : DesignTokens.Icons.fullscreenEnter,
                iconColor: iconColor,
                accessibilityID: FeatureConstants.GraphAccessibilityID.graph3dFullscreen,
                helpText: L10n.Graph.ThreeD.title
            ) {
                withAnimation(.spring()) {
                    isFullScreen.toggle()
                    showFilterPopup = false
                    if !isFullScreen { hideControls = false }
                }
            }

            // 收起 / 展开工具栏按钮组
            controlButton(
                icon: isToolbarCollapsed ? DesignTokens.Icons.chevronDown : DesignTokens.Icons.chevronUp,
                iconColor: iconColor,
                accessibilityID: FeatureConstants.GraphAccessibilityID.graph3dToggleToolbar,
                helpText: isToolbarCollapsed ? L10n.Graph.ThreeD.showControls : nil
            ) {
                withAnimation(.spring(response: Graph3DSceneConfig.filterSpringResponse)) {
                    isToolbarCollapsed.toggle()
                    if isToolbarCollapsed {
                        showFilterPopup = false
                    }
                }
            }

            if !isToolbarCollapsed {
                expandedControls(iconColor: iconColor)
                    .transition(.opacity.combined(with: .scale(scale: Graph3DUIConstants.filterPopupScale, anchor: .top)))
            }
        }
        .onChange(of: isFullScreen) { _, newValue in
            showFilterPopup = false
            if !newValue { hideControls = false }
        }
    }

    @ViewBuilder
    private func expandedControls(iconColor: Color) -> some View {
        VStack(spacing: DesignTokens.Spacing.small) {
            renderAndEffectControls(iconColor: iconColor)
            cameraControls(iconColor: iconColor)
        }
    }

    @ViewBuilder
    private func renderAndEffectControls(iconColor: Color) -> some View {
        // 隐藏控件 - 仅在全屏模式下提供
        if isFullScreen {
            controlButton(
                icon: DesignTokens.Icons.eyeSlashOutline,
                iconColor: iconColor,
                accessibilityID: FeatureConstants.GraphAccessibilityID.graph3dHideControls
            ) {
                withAnimation(.spring()) {
                    hideControls = true
                }
            }
        }

        // 自动旋转
        controlButton(
            icon: autoRotate ? DesignTokens.Icons.refreshCircleFill : DesignTokens.Icons.refreshCircle,
            iconColor: autoRotate ? Color.appAccent : iconColor,
            accessibilityID: FeatureConstants.GraphAccessibilityID.graph3dAutoRotate
        ) {
            onAutoRotateToggle()
        }

        // 定向流动粒子开关
        controlButton(
            icon: DesignTokens.Icons.sparkles,
            iconColor: showParticles.wrappedValue ? Color.appAccent : iconColor,
            accessibilityID: FeatureConstants.GraphAccessibilityID.graph3dParticles,
            helpText: L10n.Graph.ThreeD.toggleParticles
        ) {
            if let onParticlesToggle {
                onParticlesToggle()
            } else {
                showParticles.wrappedValue.toggle()
            }
        }

        // 2D 悬浮标签开关
        controlButton(
            icon: showLabels.wrappedValue ? DesignTokens.Icons.tagFill : DesignTokens.Icons.tag,
            iconColor: showLabels.wrappedValue ? Color.appAccent : iconColor,
            accessibilityID: FeatureConstants.GraphAccessibilityID.graph3dLabels,
            helpText: L10n.Graph.ThreeD.toggleLabels
        ) {
            if let onLabelsToggle {
                onLabelsToggle()
            } else {
                showLabels.wrappedValue.toggle()
            }
        }
    }

    @ViewBuilder
    private func cameraControls(iconColor: Color) -> some View {

            // 重置视角
            controlButton(
                icon: DesignTokens.Icons.scope,
                iconColor: iconColor,
                accessibilityID: FeatureConstants.GraphAccessibilityID.graph3dResetCamera,
                helpText: L10n.Graph.accessibility.resetLabel
            ) {
                onResetCamera()
            }

            // 放大
            controlButton(
                icon: DesignTokens.Icons.plusMagnifyingglass,
                iconColor: iconColor,
                accessibilityID: FeatureConstants.GraphAccessibilityID.graph3dZoomIn,
                helpText: L10n.Graph.accessibility.zoomInLabel
            ) {
                onZoomIn()
            }

            // 缩小
            controlButton(
                icon: DesignTokens.Icons.minusMagnifyingglass,
                iconColor: iconColor,
                accessibilityID: FeatureConstants.GraphAccessibilityID.graph3dZoomOut,
                helpText: L10n.Graph.accessibility.zoomOutLabel
            ) {
                onZoomOut()
            }

        // 语义过滤弹出菜单 - 非全屏下额外保留快捷筛选入口
        if !isFullScreen {
            filterMenuButton(iconColor: iconColor)
        }
    }

    @ViewBuilder
    private func filterMenuButton(iconColor: Color) -> some View {
        Button {
            withAnimation(.spring(response: Graph3DSceneConfig.filterSpringResponse)) {
                showFilterPopup.toggle()
            }
        } label: {
            Image(systemName: DesignTokens.Icons.filterCircle)
                .font(.title3)
                .foregroundStyle(filterType == nil ? iconColor : Color.appAccent)
                .padding(Graph3DUIConstants.controlPadding)
                .background(.ultraThinMaterial)
                .clipShape(Circle())
                .shadow(
                    color: .black.opacity(filterType == nil ? 0 : DesignTokens.Colors.Opacity.dimmedOpacity),
                    radius: DesignTokens.Spacing.tiny
                )
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottomTrailing) {
            if showFilterPopup {
                filterPopupPanel
            }
        }
        .accessibilityIdentifier(FeatureConstants.GraphAccessibilityID.graph3dFilter)
    }

    private var filterPopupPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.Graph.filter)
                .font(.caption.weight(.bold))
                .foregroundStyle(.appSecondary)
                .padding(.horizontal, DesignTokens.Spacing.medium)
                .padding(.top, DesignTokens.SystemSpacing.tight)
                .padding(.bottom, DesignTokens.Spacing.tightPadding)

            Divider().background(Color.appBorder.opacity(DesignTokens.Opacity.shadow))

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    filterPillRow(
                        icon: DesignTokens.Icons.gridOutline,
                        title: L10n.Graph.all,
                        isSelected: filterType == nil
                    ) {
                        filterType = nil
                        showFilterPopup = false
                    }

                    ForEach(PageType.allVisibleCases) { type in
                        filterPillRow(
                            icon: type.icon,
                            title: type.displayName,
                            isSelected: filterType == type
                        ) {
                            filterType = type
                            showFilterPopup = false
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxHeight: DesignTokens.Spacing.Grid.emptyStateHeight)
        }
        .frame(width: DesignTokens.Metrics.graphControlWidth)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Spacing.largeRadius)
                .fill(.regularMaterial)
                .shadow(
                    color: .black.opacity(DesignTokens.Opacity.glass),
                    radius: Graph3DUIConstants.filterShadowRadius,
                    x: Graph3DUIConstants.filterShadowX,
                    y: Graph3DUIConstants.filterShadowY
                )
        )
        .offset(x: Graph3DUIConstants.filterOffsetX, y: Graph3DUIConstants.filterOffsetY)
        .transition(.asymmetric(
            insertion: .scale(scale: Graph3DUIConstants.filterPopupScale).combined(with: .opacity),
            removal: .opacity
        ))
    }

    @ViewBuilder
    private func controlButton(
        icon: String,
        iconColor: Color,
        accessibilityID: String,
        helpText: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        let button = Button(action: action) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(iconColor)
                .padding(Graph3DUIConstants.controlPadding)
                .background(.ultraThinMaterial)
                .clipShape(Circle())
                .overlay(
                    Circle().stroke(
                        Color.theme.white.opacity(DesignTokens.Opacity.glass),
                        lineWidth: DesignTokens.Spacing.borderWidth
                    )
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(accessibilityID)

        if let helpText {
            button.help(helpText)
        } else {
            button
        }
    }

    @ViewBuilder
    private func filterPillRow(
        icon: String,
        title: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: icon)
                    .font(.caption)
                Text(title)
                    .font(.footnote)
                Spacer()
                if isSelected {
                    Image(systemName: DesignTokens.Icons.check)
                        .font(.caption2.weight(.bold))
                }
            }
            .padding(.horizontal, DesignTokens.Spacing.medium)
            .padding(.vertical, DesignTokens.SystemSpacing.tight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? Color.appAccent : .appText)
    }
}

// MARK: - Graph3D Semantic Filter Strip

/// 左上角语义过滤胶囊栏（支持全屏与桌面内联模式快速过滤节点类别）
struct Graph3DSemanticFilterStrip: View {
    @Binding var filterType: PageType?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DesignTokens.Spacing.tiny) {
                semanticChip(
                    title: L10n.Graph.all,
                    tint: .appAccent,
                    isSelected: filterType == nil
                ) {
                    withAnimation(.appStandard) {
                        filterType = nil
                    }
                }

                ForEach(PageType.allVisibleCases) { type in
                    semanticChip(
                        title: type.displayName,
                        tint: Color.fromModelColorName(type.colorName),
                        isSelected: filterType == type
                    ) {
                        withAnimation(.appStandard) {
                            filterType = (filterType == type) ? nil : type
                        }
                    }
                }
            }
            .padding(.vertical, DesignTokens.Spacing.atomic)
        }
    }

    private func semanticChip(
        title: String,
        tint: Color,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: DesignTokens.Spacing.tiny) {
                Circle()
                    .fill(tint)
                    .frame(width: DesignTokens.SystemSpacing.small, height: DesignTokens.SystemSpacing.small)
                Text(title)
                    .font(.caption.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, DesignTokens.Spacing.medium)
            .padding(.vertical, DesignTokens.Spacing.tiny)
            .background(
                Capsule()
                    .fill(isSelected ? tint.opacity(DesignTokens.Opacity.disabled) : Color.theme.black.opacity(DesignTokens.Opacity.soft))
                    .background(.ultraThinMaterial, in: Capsule())
            )
            .overlay(
                Capsule().stroke(
                    isSelected ? tint : Color.theme.white.opacity(DesignTokens.Opacity.glass),
                    lineWidth: DesignTokens.Spacing.borderWidth
                )
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Graph3D Node Info Bar

/// 3D 节点聚焦详情浮栏：展示语义类型、连接度、一阶邻接跳转胶囊与详情页入口
struct Graph3DNodeInfoBar: View {
    let page: KnowledgePage
    let onViewPage: () -> Void
    var degree: Int = 0
    var neighbors: [KnowledgePage] = []
    var onSelectNeighbor: ((UUID) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            HStack(spacing: DesignTokens.Spacing.medium) {
                Circle()
                    .fill(Color.fromModelColorName(page.pageType.colorName))
                    .frame(width: DesignSystem.Timeline.indicatorSize, height: DesignSystem.Timeline.indicatorSize)
                    .overlay {
                        Image(systemName: page.displayIcon)
                            .font(.caption)
                            .foregroundStyle(.white)
                    }

                VStack(alignment: .leading, spacing: DesignTokens.Spacing.atomic) {
                    Text(page.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.appText)
                        .lineLimit(1)

                    HStack(spacing: DesignTokens.Spacing.tiny) {
                        Text(page.pageType.displayName)
                            .font(.caption)
                            .foregroundStyle(.appSecondary)
                        if degree > 0 {
                            Text(L10n.Graph.ThreeD.connectionsCountFormat(degree))
                                .font(.caption)
                                .foregroundStyle(.appAccent)
                        }
                    }
                }

                Spacer()

                Button(action: onViewPage) {
                    Text(L10n.Graph.viewDetail)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.appAccent)
                        .padding(.horizontal, DesignTokens.Spacing.medium)
                        .padding(.vertical, DesignTokens.Spacing.tightPadding)
                        .background(Color.appAccent.opacity(DesignTokens.Opacity.glass))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(FeatureConstants.GraphAccessibilityID.graph3dViewPage)
            }

            if !neighbors.isEmpty, let onSelectNeighbor {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DesignTokens.Spacing.tiny) {
                        Text(L10n.Graph.ThreeD.relatedNodesTitle)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.appSecondary)

                        ForEach(neighbors.prefix(Graph3DUIConstants.maxNeighborChips)) { neighbor in
                            Button {
                                onSelectNeighbor(neighbor.id)
                            } label: {
                                HStack(spacing: DesignTokens.Spacing.atomic) {
                                    Circle()
                                        .fill(Color.fromModelColorName(neighbor.pageType.colorName))
                                        .frame(width: DesignTokens.SystemSpacing.small, height: DesignTokens.SystemSpacing.small)
                                    Text(neighbor.title)
                                        .font(.caption2)
                                        .foregroundStyle(.appText)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, DesignTokens.Spacing.tightPadding)
                                .padding(.vertical, DesignTokens.Spacing.atomic)
                                .background(Color.appBorder.opacity(DesignTokens.Opacity.glass))
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding()
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.largeRadius))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Spacing.largeRadius)
                .stroke(Color.appBorder.opacity(DesignTokens.Colors.Opacity.dimmedOpacity), lineWidth: DesignTokens.Spacing.borderWidth)
        )
        .padding(.horizontal)
        .padding(.bottom, DesignTokens.Spacing.small)
    }
}
