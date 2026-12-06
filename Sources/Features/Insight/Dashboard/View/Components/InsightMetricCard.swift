//
//  InsightMetricCard.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/09/14.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：Insight 模块通用指标卡片，统一 MetricBox / StatBox / InsightStat / metricCard 四处重复的
//  "圆形图标 + 数值 + 标签" 卡片布局。
//

import SwiftUI
import UFPDesignSystem

/// 旧类型名兼容（去重后统一为 InsightMetricCard）
typealias MetricBox = InsightMetricCard
typealias InsightStat = InsightMetricCard

/// [L3] 表现层：Insight 模块通用指标卡片
///
/// 统一封装圆形图标背景、数值排版、标签文案与卡片容器样式，
/// 通过 `layout` 参数适配紧凑型（Dashboard）与展开型（Lint）两种排版。
struct InsightMetricCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color
    var unit: String?
    var trend: String?

    /// 卡片排版模式
    enum Layout {
        /// Dashboard 模式：图标在左上，数值在下方，带 trend 胶囊
        case dashboard
        /// Lint 模式：图标在左上，数值在下方，无 trend
        case lint
        /// Vault 模式：标签在上，数值在下，紧凑垂直布局
        case vault
        /// Weekly 模式：图标在左，数值+标签在右，横向布局
        case weekly
    }

    let layout: Layout

    init(
        title: String,
        value: String,
        icon: String,
        color: Color,
        unit: String? = nil,
        trend: String? = nil,
        layout: Layout = .lint
    ) {
        self.title = title
        self.value = value
        self.icon = icon
        self.color = color
        self.unit = unit
        self.trend = trend
        self.layout = layout
    }

    var body: some View {
        switch layout {
        case .dashboard:
            dashboardLayout
        case .lint:
            lintLayout
        case .vault:
            vaultLayout
        case .weekly:
            weeklyLayout
        }
    }

    // MARK: - Dashboard 布局

    private var dashboardLayout: some View {
        VStack(alignment: .leading, spacing: DesignTokens.SystemSpacing.contentMedium) {
            HStack {
                iconCircle(size: DesignSystem.Timeline.indicatorSize, iconFontSize: DesignTokens.Typography.subheadlineFontSize)
                Spacer()
                if let trend {
                    trendCapsule(trend)
                }
            }

            metricTitleAndValue(valueFont: .system(size: DesignTokens.Metrics.heroValueSize, weight: .bold, design: .rounded), showUnit: true)
        }
        .padding(DesignTokens.Spacing.standardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial.opacity(DesignTokens.Opacity.prominent))
        .background(
            ZStack {
                Color.appCard.opacity(DesignTokens.Opacity.disabled)
                LinearGradient(
                    colors: [color.opacity(DesignTokens.Opacity.subtle), .clear],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Metrics.dashboardRadius))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Metrics.dashboardRadius)
                .stroke(
                    LinearGradient(
                        colors: [.appBorder.opacity(DesignTokens.Opacity.dim), .appBorder.opacity(DesignTokens.Opacity.subtle)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: DesignTokens.Spacing.borderWidth
                )
        )
        .appStandardShadow()
    }

    // MARK: - Lint 布局

    private var lintLayout: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            HStack {
                iconCircle(size: DesignTokens.ComponentSpacing.huge, iconFontSize: DesignTokens.Typography.subheadlineFontSize)
                Spacer()
            }

            metricTitleAndValue(valueFont: .system(size: DesignTokens.Typography.displayFontSize, weight: .bold, design: .rounded), showUnit: false)
        }
        .padding(DesignTokens.Spacing.standardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appContainer(background: Color.appCard, cornerRadius: DesignTokens.Metrics.dashboardRadius, padding: false)
        .shadow(color: .primary.opacity(DesignTokens.Opacity.faint), radius: DesignTokens.SystemSpacing.medium, x: 0, y: DesignTokens.SystemSpacing.small)
    }

    // MARK: - Vault 布局

    private var vaultLayout: some View {
        VStack(spacing: DesignTokens.Spacing.tiny) {
            Text(title)
                .font(.system(size: DesignTokens.Typography.caption2FontSize, weight: .bold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: DesignTokens.Typography.HeadingLevel.h2.size, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, DesignTokens.Spacing.medium)
        .appContainer(background: Color.appCard.opacity(DesignTokens.Colors.Opacity.surfaceOpacity), padding: false)
    }

    // MARK: - Weekly 布局

    private var weeklyLayout: some View {
        HStack(spacing: DesignTokens.Spacing.medium) {
            Image(systemName: icon)
                .font(.system(size: DesignTokens.Metrics.iconBoxSize / 2, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: DesignTokens.ComponentSpacing.buttonHeight, height: DesignTokens.ComponentSpacing.buttonHeight)
                .background(
                    Circle()
                        .fill(color.opacity(DesignTokens.SystemOpacity.glass))
                        .overlay(Circle().stroke(color.opacity(DesignTokens.Colors.Opacity.disabledOpacity), lineWidth: DesignTokens.Spacing.borderWidth))
                )

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.tiny) {
                Text(value)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.appText)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.appSecondary)
            }
        }
    }

    // MARK: - 共享子组件

    /// 标题 + 数值（+可选单位）的共享布局
    @ViewBuilder
    private func metricTitleAndValue(valueFont: Font, showUnit: Bool) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.atomic) {
            Text(title)
                .font(.system(size: DesignTokens.Typography.captionFontSize, weight: .medium))
                .foregroundColor(.appSecondary)
                .lineLimit(1)

            if showUnit {
                HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.tiny) {
                    Text(value)
                        .font(valueFont)
                        .monospacedDigit()
                        .foregroundColor(.appText)
                        .lineLimit(1)

                    if let unit {
                        Text(unit)
                            .font(.caption2)
                            .foregroundColor(.appSecondary)
                            .lineLimit(1)
                    }
                }
            } else {
                Text(value)
                    .font(valueFont)
                    .monospacedDigit()
                    .foregroundColor(.appText)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private func iconCircle(size: CGFloat, iconFontSize: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(color.opacity(DesignTokens.Colors.Opacity.glassOpacity))
                .frame(width: size, height: size)
            Image(systemName: icon)
                .font(.system(size: iconFontSize, weight: .bold))
                .foregroundColor(color)
        }
    }

    @ViewBuilder
    private func trendCapsule(_ trend: String) -> some View {
        HStack(spacing: DesignTokens.Spacing.atomic) {
            Image(systemName: DesignTokens.Icons.arrowUpRightSimple)
            Text(trend)
        }
        .font(.system(size: DesignTokens.Typography.caption2FontSize, weight: .bold, design: .rounded))
        .insightGlassCapsule(color: Color.theme.green)
    }
}
