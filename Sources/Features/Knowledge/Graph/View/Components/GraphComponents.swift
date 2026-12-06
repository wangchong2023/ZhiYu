//
//  GraphComponents.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：知识图谱：3D 可视化、社区发现、力导向布局。
//
import SwiftUI
import UFPDesignSystem

// MARK: - 图谱组件常量（组件特定尺寸，无对应命名 token）
private enum GraphViewConstants {
    /// 图谱节点徽章 Y 轴偏移 (36pt)
    static let badgeOffset: CGFloat = 36
    /// 选中节点尺寸
    static let selectedNodeSize: CGFloat = 32
    /// 节点最小尺寸
    static let minNodeSize: CGFloat = 18
    /// 节点最大尺寸
    static let maxNodeSize: CGFloat = 30
    /// 节点基准尺寸
    static let baseNodeSize: CGFloat = 20
}

// MARK: - Graph Node View
/// 图谱中的单个节点渲染组件。
/// 具备三级渲染能力：
/// 1. 选中高亮态：展示发光光晕与呼吸脉冲。
/// 2. 常规态：展示类型图标与标准尺寸。
/// 3. LOD 低细节态：远景下自动精简为纯色圆点，确保千级节点下的流畅度。
/// 知识图谱节点视图组件
/// 负责单个节点的视觉呈现、LOD (细节分级) 渲染、发光动画及交互反馈。
struct GraphNodeView: View {
    let node: GraphNode
    let isSelected: Bool
    let isAnimating: Bool
    let linkCount: Int
    let clusters: [GraphClusteringService.Cluster]
    let useClustering: Bool
    let onSelect: () -> Void
    var heroNamespace: Namespace.ID
    @State private var isHovered = false
    @Environment(\.interfaceIdiom) private var idiom
    
    // 视口裁剪参数
    let viewportRect: CGRect? // 当前可见区域
    let scale: CGFloat
    
    private var isVisible: Bool {
        guard let rect = viewportRect else { return true }
        // 简单的包围盒检测
        let margin: CGFloat = DesignTokens.Spacing.huge
        return rect.insetBy(dx: -margin, dy: -margin).contains(node.position)
    }

    private var nodeSize: CGFloat {
        if isSelected {
            return GraphViewConstants.selectedNodeSize
        }
        let dynamicSize = GraphViewConstants.baseNodeSize + CGFloat(linkCount) * FeatureConstants.GraphComponentsScale.linkCountSizeFactor
        return max(GraphViewConstants.minNodeSize, min(GraphViewConstants.maxNodeSize, dynamicSize))
    }

    var body: some View {
        Group {
            if isVisible {
                let nodeBaseColor: Color = {
                    if useClustering, let cluster = clusters.first(where: { $0.pageIDs.contains(node.id) }) {
                        return Color.fromModelColorName(cluster.colorName)
                    }
                    return Color.fromModelColorName(node.pageType.colorName)
                }()
                let isLowDetail = scale < AppConfig.UI.graphLODZoomThreshold
                
                ZStack {
                    if isLowDetail {
                        // LOD: 远景模式 - 仅显示纯色圆点，极致性能
                        Circle()
                            .fill(nodeBaseColor)
                            .frame(width: DesignTokens.Spacing.iconSmall, height: DesignTokens.Spacing.iconSmall)
                    } else {
                        nodeContent
                    }
                }
                .onTapGesture { 
                    HapticFeedback.shared.trigger(.link)
                    onSelect() 
                }
            }
        }
    }
    
    @ViewBuilder
    private var nodeContextMenu: some View {
        Button(action: { onSelect() }) {
            Label(L10n.Graph.viewDetail, systemImage: DesignTokens.Icons.weeklyInsight)
        }
        Button(action: {
            let link = "[[\(node.title)]]"
            AppPasteboard.string = link
        }) {
            Label(L10n.Graph.copyPageLink, systemImage: DesignTokens.Icons.link)
        }
        Divider()
        if idiom == .mac {
            Button(action: { }) {
                Label(L10n.Graph.openInNewWindow, systemImage: DesignTokens.Icons.macwindowBadgePlus)
            }
        }
    }
    
    private var nodeContent: some View {
        let nodeBaseColor = useClustering ? (clusters.first(where: { $0.pageIDs.contains(node.id) }).map { Color.fromModelColorName($0.colorName) } ?? Color.fromModelColorName(node.pageType.colorName)) : Color.fromModelColorName(node.pageType.colorName)

        // 节点本体固定为 nodeSize × nodeSize，发光与脉冲均置于 background/overlay 内，
        // 避免 repeatForever 动画改变布局尺寸或向上传染至画布引发全图节点持续晃动。
        return ZStack {
            // 1. 节点本体 (Node Body)
            Circle()
                .fill(
                    LinearGradient(
                        colors: [nodeBaseColor.opacity(DesignTokens.Opacity.pressed), nodeBaseColor],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .matchedGeometryEffectIfAvailable(id: node.id, in: heroNamespace, isSource: true)
                .frame(width: nodeSize, height: nodeSize)
                .background {
                    if isSelected {
                        // 静态双层高光光晕：清晰标识选中节点，避免 repeatForever 触发整图持续重绘与晃动
                        ZStack {
                            Circle()
                                .fill(nodeBaseColor.opacity(DesignTokens.Colors.Opacity.glassOpacity))
                                .frame(
                                    width: nodeSize * FeatureConstants.GraphComponentsScale.auraSizeMultiplier,
                                    height: nodeSize * FeatureConstants.GraphComponentsScale.auraSizeMultiplier
                                )
                                .blur(radius: DesignTokens.Spacing.cardRadius)

                            Circle()
                                .stroke(nodeBaseColor.opacity(DesignTokens.Opacity.soft), lineWidth: DesignTokens.SystemStroke.divider)
                                .frame(
                                    width: nodeSize * FeatureConstants.GraphComponentsScale.auraMaxScale,
                                    height: nodeSize * FeatureConstants.GraphComponentsScale.auraMaxScale
                                )
                        }
                        .allowsHitTesting(false)
                    }
                }
                .onHoverIfAvailable { hovering in
                    withAnimation(.spring()) {
                        isHovered = hovering
                    }
                    if hovering {
                        HapticFeedback.shared.trigger(.selection)
                    }
                }
                .overlay {
                    hoverTooltip
                }
                .contextMenu { nodeContextMenu }
                .overlay(
                    Circle()
                        .stroke(.appGloss.opacity(DesignTokens.SystemOpacity.glassStrong), lineWidth: DesignTokens.Spacing.borderWidth)
                )
                .shadow(color: nodeBaseColor.opacity(isSelected ? DesignTokens.SystemOpacity.textSecondary : DesignTokens.SystemOpacity.disabled), radius: isSelected ? DesignTokens.Spacing.standardPadding : DesignTokens.SystemSpacing.small)
                .scaleEffect(isSelected ? FeatureConstants.GraphComponentsScale.auraMaxScale : 1.0)

            // 2. 类型图标
            Image(systemName: node.pageType.icon)
                .font(.system(size: isSelected ? DesignTokens.Typography.subheadlineFontSize : DesignTokens.Typography.microFontSize, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: nodeSize, height: nodeSize)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(node.title), \(node.pageType.displayName)")
        .accessibilityValue(L10n.Graph.linksCountFormat(linkCount))
        .accessibilityHint(L10n.Graph.accessibility.nodeHint)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : [.isButton])
        .accessibilityAction { onSelect() }
    }
    
    @ViewBuilder
    private var hoverTooltip: some View {
        if isHovered {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.atomic) {
                Text(node.title)
                    .font(.caption.bold())
                    .lineLimit(1)
                Text(node.pageType.displayName)
                    .font(.system(size: DesignTokens.SystemFontSize.micro))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: DesignTokens.Spacing.Sidebar.popoverDefaultWidth, alignment: .leading)
            .padding(.horizontal, DesignTokens.Spacing.small)
            .padding(.vertical, DesignTokens.Spacing.tiny)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.smallRadius))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Spacing.smallRadius)
                    .stroke(Color.appBorder.opacity(DesignTokens.SystemOpacity.overlay), lineWidth: DesignTokens.SystemStroke.hairline)
            )
            .fixedSize()
            .allowsHitTesting(false)
            .offset(y: -GraphViewConstants.badgeOffset)
            .transition(.scale.combined(with: .opacity))
        }
    }
}

// MARK: - Graph Node Label
/// 节点标题标签组件
/// 负责在节点下方渲染动态标题，具备自动 LOD（细节层次）切换能力。
/// 知识图谱节点标签组件
/// 负责在节点下方显示页面标题，并根据缩放比例（LOD）动态调整可见度与字号
struct GraphNodeLabel: View {
    /// 目标节点数据
    let node: GraphNode
    /// 选中状态，用于加粗字体与变色
    let isSelected: Bool
    /// 基础节点尺寸，用于计算垂直偏移
    let nodeSize: CGFloat
    
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// 动态字号计算：针对不同屏幕尺寸进行微调
    /// 大屏幕（iPad）下字号从 11pt 提升到 9pt，手机端保持 8pt，确保视觉比例和谐
    private var fontSize: CGFloat {
        let regularFontSize: CGFloat = 10
        let compactFontSize: CGFloat = 8
        return horizontalSizeClass == .regular ? regularFontSize : compactFontSize
    }

    var body: some View {
        Text(node.title)
            .font(.system(size: fontSize, weight: isSelected ? .semibold : .medium))
            .foregroundStyle(isSelected ? .appText : .appSecondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: isSelected ? nil : GraphConstants.LabelCollision.maxLabelWidth)
            .position(x: node.position.x, y: node.position.y + nodeSize / 2 + DesignTokens.Spacing.mediumRadius)
            .accessibilityHidden(true) // 节点图标已包含信息，标签设为隐藏以防冗余
    }
}

// MARK: - Graph Zoom Controls
/// 缩放控制栏。
/// 图谱缩放与交互控制组件
/// 负责提供缩放、居中、刷新布局、适应屏幕及 3D 视图切换的一站式控制功能
struct GraphZoomControls: View {
    @Binding var scale: CGFloat
    @Binding var lastScale: CGFloat
    @Binding var offset: CGSize
    @Binding var lastOffset: CGSize
    @Binding var show3D: Bool
    let onRelayout: () -> Void
    let onFitToScreen: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            zoomButton(
                icon: DesignTokens.Icons.minusMagnifyingglass,
                accessibilityID: FeatureConstants.GraphAccessibilityID.zoomOut,
                accessibilityLabel: L10n.Graph.accessibility.zoomOutLabel,
                accessibilityHint: L10n.Graph.accessibility.zoomOutHint
            ) {
                withAnimation { scale = max(0.5, scale - 0.2) }
                lastScale = scale
            }

            zoomButton(
                icon: DesignTokens.Icons.plusMagnifyingglass,
                accessibilityID: FeatureConstants.GraphAccessibilityID.zoomIn,
                accessibilityLabel: L10n.Graph.accessibility.zoomInLabel,
                accessibilityHint: L10n.Graph.accessibility.zoomInHint
            ) {
                withAnimation { scale = min(3.0, scale + 0.2) }
                lastScale = scale
            }

            zoomDivider()

            zoomButton(
                icon: DesignTokens.Icons.scope,
                accessibilityID: FeatureConstants.GraphAccessibilityID.reset,
                accessibilityLabel: L10n.Graph.accessibility.resetLabel,
                accessibilityHint: L10n.Graph.accessibility.resetHint
            ) {
                withAnimation {
                    scale = 1.0
                    lastScale = 1.0
                    offset = .zero
                    lastOffset = .zero
                }
            }

            zoomDivider()

            zoomButton(
                icon: DesignTokens.Icons.viewfinder,
                accessibilityID: FeatureConstants.GraphAccessibilityID.fitToScreen,
                accessibilityLabel: L10n.Graph.accessibility.fitToScreenLabel,
                accessibilityHint: L10n.Graph.accessibility.fitToScreenHint
            ) {
                withAnimation(.appSlow) { onFitToScreen() }
            }

            zoomDivider()

            zoomButton(
                icon: DesignTokens.Icons.refresh,
                accessibilityID: FeatureConstants.GraphAccessibilityID.relayout,
                accessibilityLabel: L10n.Graph.accessibility.relayoutLabel,
                accessibilityHint: L10n.Graph.accessibility.relayoutHint
            ) {
                withAnimation(.appSlow) { onRelayout() }
            }

            zoomDivider()

            zoomButton(
                icon: DesignTokens.Icons.view3d,
                accessibilityID: FeatureConstants.GraphAccessibilityID.graph3d,
                accessibilityLabel: L10n.Graph.accessibility.threeDLabel,
                accessibilityHint: L10n.Graph.accessibility.threeDHint
            ) {
                show3D = true
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.standardRadius))
        .shadow(color: .black.opacity(DesignTokens.Opacity.ghost), radius: 5, y: 2)
    }

    /// 缩放控件分隔线，消除 4 处重复的 Divider().frame().background() 链
    @ViewBuilder
    private func zoomDivider() -> some View {
        Divider().frame(width: DesignTokens.Spacing.borderWidth, height: DesignTokens.Spacing.iconLarge).background(Color.appBorder)
    }

    /// 缩放控制按钮，消除 6 处重复的 Image+frame+background 链
    @ViewBuilder
    private func zoomButton(
        icon: String,
        accessibilityID: String,
        accessibilityLabel: String,
        accessibilityHint: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.body)
                .foregroundStyle(.appSecondary)
                .frame(width: DesignSystem.Action.minTouchTarget, height: DesignSystem.Action.minTouchTarget)
                .background(Color.appCard)
        }
        .accessibilityIdentifier(accessibilityID)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint(accessibilityHint)
    }
}
