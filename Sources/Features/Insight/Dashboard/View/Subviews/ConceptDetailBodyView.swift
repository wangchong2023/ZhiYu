//
//  ConceptDetailBodyView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/06/21.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：渲染“主题 (Concept)”类型页面的差异化排版，包含交互式局部脑图、知识大纲树及认知碰撞卡片。
//

import SwiftUI
import UFPCore
import UFPDesignSystem

/// [L3] 表现层：主题页面差异化详情视图
struct ConceptDetailBodyView: View {
    let page: KnowledgePage
    let onLinkTap: (String) -> Void
    
    @State private var frontmatter: ConceptFrontmatter?
    @State private var bodyText: String = ""
    @State private var expandedNodes: Set<String> = []
    
    // 布局微调常数，防止魔鬼数字与 frame/padding 写死
    private static let graphHeight: CGFloat = 160
    private static let outlineSpacing: CGFloat = 8
    private static let indentStep: CGFloat = 16
    private static let limitOutgoingCount = 5
    
    private static let nodeDotSize: CGFloat = 6
    private static let derivedDotSize: CGFloat = 4
    private static let tagIconSize: CGFloat = 8
    private static let insightBadgeSize: CGFloat = 9
    private static let connectionLineWidth: CGFloat = 1.5
    private static let centralNodeShadowRadius: CGFloat = 6.0
    private static let neighborNodeBorderWidth: CGFloat = 1.0
    private static let neighborNodeAngleScale: Double = 0.35
    private static let neighborNodeHorizontalScale: CGFloat = 0.34
    private static let neighborNodeMaxHorizontalRadius: CGFloat = 220
    private static let neighborNodeMaxLabelWidth: CGFloat = 160
    
    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.standardPadding) {
            // 1. 局部关系脑图 (Local Relation Graph)
            localRelationGraphSection
            
            // 2. 认知碰撞卡 (Surprising Insights)
            if let insights = frontmatter?.surprisingInsights, !insights.isEmpty {
                insightsSection(insights)
            }
            
            // 3. 知识脉络树 (Outlines Tree)
            outlinesTreeSection
            
            DetailBodyEpilogue(page: page, bodyText: bodyText, onLinkTap: onLinkTap)
        }
        .detailBodyOnAppear(
            content: page.content,
            frontmatterType: ConceptFrontmatter.self,
            bodyText: $bodyText,
            frontmatter: $frontmatter
        )
    }
    
    // MARK: - 1. 局部关系脑图 (Local Relation Graph)
    private var localRelationGraphSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            InsightSectionHeader(title: L10n.Graph.title, icon: "point.3.connected.trianglepath.dotted")
            
            ZStack {
                // 脑图背景卡片
                RoundedRectangle(cornerRadius: DesignTokens.Spacing.standardRadius)
                    .fill(Color.appCard.opacity(DesignTokens.Opacity.ghost))
                    .frame(height: Self.graphHeight)
                    .overlay(
                        RoundedRectangle(cornerRadius: DesignTokens.Spacing.standardRadius)
                            .stroke(Color.appBorder, lineWidth: DesignTokens.Spacing.borderWidth)
                    )
                
                let outgoing = Array(page.outgoingLinks.prefix(Self.limitOutgoingCount))
                
                if outgoing.isEmpty {
                    Text(L10n.Search.noResults)
                        .font(.caption)
                        .foregroundStyle(.appSecondary)
                } else {
                    // 精巧自适应 SwiftUI 交互式椭圆拓扑脑图（按画布宽高分离水平/垂直半径，避免横向胶囊与中心节点重叠）
                    GeometryReader { geo in
                        let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                        let radiusY = geo.size.height * Self.neighborNodeAngleScale
                        let radiusX = max(
                            radiusY,
                            min(geo.size.width * Self.neighborNodeHorizontalScale, Self.neighborNodeMaxHorizontalRadius)
                        )
                        
                        // 1. 绘制连接线
                        Path { path in
                            for index in 0..<outgoing.count {
                                let point = neighborNodePoint(
                                    index: index,
                                    total: outgoing.count,
                                    center: center,
                                    radiusX: radiusX,
                                    radiusY: radiusY
                                )
                                path.move(to: center)
                                path.addLine(to: point)
                            }
                        }
                        .stroke(
                            LinearGradient(
                                colors: [.appAccent, .appAccent.opacity(DesignTokens.Opacity.disabled)],
                                startPoint: .center,
                                endPoint: .trailing
                            ),
                            lineWidth: Self.connectionLineWidth
                        )
                        
                        // 2. 绘制周边关联词条节点 (按椭圆极坐标角度分布)
                        ForEach(Array(outgoing.enumerated()), id: \.offset) { index, link in
                            let nodePoint = neighborNodePoint(
                                index: index,
                                total: outgoing.count,
                                center: center,
                                radiusX: radiusX,
                                radiusY: radiusY
                            )

                            Button(action: {
                                onLinkTap(link)
                            }) {
                                HStack(spacing: DesignTokens.Spacing.tightPadding) {
                                    Image(systemName: DesignTokens.Icons.tagFill)
                                        .font(.system(size: Self.tagIconSize))
                                    Text(link)
                                        .font(.caption2.weight(.medium))
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: Self.neighborNodeMaxLabelWidth)
                                .foregroundStyle(.appText)
                                .padding(.horizontal, DesignTokens.Spacing.medium)
                                .padding(.vertical, DesignTokens.Spacing.tightPadding)
                                .background(Color.appCard)
                                .clipShape(Capsule())
                                .overlay(
                                    Capsule()
                                        .stroke(Color.appAccent.opacity(DesignTokens.Opacity.prominent), lineWidth: Self.neighborNodeBorderWidth)
                                )
                                .shadow(color: Color.appText.opacity(DesignTokens.Opacity.shadow), radius: 3)
                            }
                            .position(nodePoint)
                        }

                        // 3. 绘制中心主题节点 (自适应长宽胶囊，防截断)
                        Button {
                            // Center node action
                        } label: {
                            HStack(spacing: DesignTokens.Spacing.tightPadding) {
                                Circle()
                                    .fill(Color.appCard)
                                    .frame(width: DesignTokens.Spacing.iconTiny, height: DesignTokens.Spacing.iconTiny)
                                Text(page.title)
                                    .font(.caption.weight(.bold))
                                    .lineLimit(1)
                            }
                            .accentCapsuleStyle(
                                horizontalPadding: DesignTokens.Spacing.standardPadding,
                                verticalPadding: DesignTokens.Spacing.tightPadding,
                                gradientEndOpacity: DesignTokens.Opacity.prominent
                            )
                            .overlay(
                                Capsule()
                                    .stroke(Color.appAccent.opacity(DesignTokens.Opacity.medium), lineWidth: Self.neighborNodeBorderWidth)
                            )
                            .shadow(color: Color.appAccent.opacity(DesignTokens.Opacity.shadow), radius: Self.centralNodeShadowRadius)
                        }
                        .position(center)
                    }
                }
            }
            .frame(height: Self.graphHeight)
        }
    }
    
    // MARK: - 2. 认知碰撞卡 (Surprising Insights)
    private func insightsSection(_ insights: [ConceptFrontmatter.SurprisingInsight]) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            InsightSectionHeader(title: L10n.Dashboard.stats.citationAccuracy, icon: DesignTokens.Icons.sparkles, color: Color.theme.orange)
            
            ForEach(insights, id: \.insightTitle) { insight in
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.tiny) {
                    HStack {
                        Text(insight.insightTitle)
                            .font(.caption.bold())
                            .foregroundStyle(.appText)
                        Spacer()
                        Button(action: {
                            onLinkTap(insight.linkedConceptID)
                        }) {
                            Text(insight.linkedConceptID)
                                .font(.system(size: Self.insightBadgeSize, weight: .bold))
                                .foregroundStyle(Color.theme.orange)
                                .padding(.horizontal, DesignTokens.Spacing.tiny)
                                .padding(.vertical, DesignTokens.Spacing.atomic)
                                .background(Color.theme.orange.opacity(DesignTokens.Colors.subtleFillOpacity))
                                .clipShape(Capsule())
                        }
                    }
                    
                    Text(insight.reason)
                        .font(.caption2)
                        .foregroundStyle(.appSecondary)
                }
                .borderedCardStyle(
                    horizontalPadding: DesignTokens.Spacing.medium,
                    verticalPadding: DesignTokens.Spacing.medium,
                    backgroundOpacity: DesignTokens.Opacity.soft,
                    cornerRadius: DesignTokens.Spacing.standardRadius,
                    borderWidth: Self.neighborNodeBorderWidth,
                    borderColor: Color.theme.orange,
                    borderOpacity: DesignTokens.Opacity.disabled
                )
            }
        }
    }
    
    // MARK: - 3. 知识脉络树 (Outlines Tree)
    private var outlinesTreeSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            InsightSectionHeader(title: L10n.Editor.toc, icon: DesignTokens.Icons.listBulletIndent)
            
            if let outlines = frontmatter?.outlines, !outlines.isEmpty {
                // 如果 Frontmatter 解析出了层级大纲
                VStack(alignment: .leading, spacing: Self.outlineSpacing) {
                    ForEach(outlines) { node in
                        HStack(spacing: DesignTokens.Spacing.small) {
                            Spacer()
                                .frame(width: CGFloat(node.level - 1) * Self.indentStep)
                            
                            Image(systemName: node.level == 1 ? "circle.fill" : "circle")
                                .font(.system(size: Self.nodeDotSize))
                                .foregroundStyle(.appAccent)
                            
                            if let pageID = node.associatedPageID, !pageID.isEmpty {
                                Button(action: {
                                    onLinkTap(node.title)
                                }) {
                                    Text(node.title)
                                        .font(.caption.bold())
                                        .foregroundStyle(.appAccent)
                                        .underline()
                                }
                            } else {
                                Text(node.title)
                                    .font(.caption)
                                    .foregroundStyle(.appText)
                            }
                        }
                    }
                }
                .insightOutlineCardStyle()
            } else {
                // 降级兜底：扫描 Markdown 的 Header 来生成动态大纲
                let derivedOutlines = deriveOutlinesFromMarkdown()
                if derivedOutlines.isEmpty {
                    Text(L10n.Knowledge.Page.empty)
                        .font(.caption)
                        .foregroundStyle(.appSecondary)
                } else {
                    VStack(alignment: .leading, spacing: Self.outlineSpacing) {
                        ForEach(derivedOutlines) { item in
                            HStack(spacing: DesignTokens.Spacing.small) {
                                Spacer()
                                    .frame(width: CGFloat(item.level - 1) * Self.indentStep)
                                
                                Image(systemName: DesignTokens.Icons.squareFill)
                                    .font(.system(size: Self.derivedDotSize))
                                    .foregroundStyle(.appSecondary)
                                
                                Text(item.title)
                                    .font(.caption)
                                    .foregroundStyle(.appText)
                            }
                        }
                    }
                    .insightOutlineCardStyle()
                }
            }
        }
    }
    
    // 降级辅助：从 Markdown 提取 Header 列表
    private struct DerivedOutline: Identifiable {
        let id = UUID()
        let title: String
        let level: Int
    }
    
    private func deriveOutlinesFromMarkdown() -> [DerivedOutline] {
        let lines = bodyText.components(separatedBy: .newlines)
        var list: [DerivedOutline] = []
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix(SystemConstants.MarkdownSyntax.h3Prefix) {
                list.append(DerivedOutline(title: String(trimmed.dropFirst(4)), level: 3))
            } else if trimmed.hasPrefix(SystemConstants.MarkdownSyntax.h2Prefix) {
                list.append(DerivedOutline(title: String(trimmed.dropFirst(3)), level: 2))
            } else if trimmed.hasPrefix(SystemConstants.MarkdownSyntax.h1Prefix) {
                list.append(DerivedOutline(title: String(trimmed.dropFirst(2)), level: 1))
            }
        }
        return list
    }

    /// 计算周边节点的椭圆极坐标位置（水平/垂直独立半径，避免横向胶囊重叠）
    private func neighborNodePoint(
        index: Int,
        total: Int,
        center: CGPoint,
        radiusX: CGFloat,
        radiusY: CGFloat
    ) -> CGPoint {
        let angle = Double(index) * (2 * Double.pi / Double(total)) - (Double.pi / 2)
        let x = center.x + CGFloat(cos(angle)) * radiusX
        let y = center.y + CGFloat(sin(angle)) * radiusY
        return CGPoint(x: x, y: y)
    }
}
