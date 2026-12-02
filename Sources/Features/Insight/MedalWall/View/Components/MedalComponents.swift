//
//  MedalComponents.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：成就勋章墙：解锁条件追踪与视觉展示。
//
import SwiftUI
import UFPDesignSystem

/// 奖章卡片视图
struct MedalCard: View {
    let medal: MedalService.Medal
    let isEarned: Bool
    
    var body: some View {
        VStack(spacing: DesignTokens.Spacing.medium) {
            ZStack {
                let baseColor = Color(hex: medal.colorHex)
                let fillColor = isEarned ? baseColor.opacity(DesignTokens.SystemOpacity.glass) : Color.appBorder.opacity(DesignTokens.SystemOpacity.disabled) // 0.1
                
                Circle()
                    .fill(fillColor)
                    .frame(width: DesignSystem.Gallery.itemSize, height: DesignSystem.Gallery.itemSize)
                
                Image(systemName: medal.icon)
                    .font(.system(size: DesignSystem.Gallery.iconSize, weight: .bold))
                    .foregroundStyle(isEarned ? baseColor : .appSecondary.opacity(DesignTokens.SystemOpacity.soft)) // 0.5
                
                if !isEarned {
                    Image(systemName: DesignTokens.Icons.lock)
                        .font(.caption2)
                        .padding(DesignTokens.Spacing.tiny)
                        .background(Circle().fill(.ultraThinMaterial))
                        .offset(x: DesignSystem.Gallery.badgeOffset, y: DesignSystem.Gallery.badgeOffset)
                }
            }
            
            VStack(spacing: DesignTokens.Spacing.tiny) {
                Text(L10n.Insight.tr(medal.titleKey))
                    .font(.system(size: DesignTokens.Typography.subheadlineFontSize, weight: .bold))
                    .foregroundStyle(isEarned ? .appText : .appSecondary)
                
                Text(L10n.Insight.tr(medal.descKey))
                    .font(.system(size: DesignTokens.Typography.microFontSize))
                    .foregroundStyle(.appSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
        }
        .padding(DesignTokens.Spacing.standardPadding)
        .frame(maxWidth: .infinity)
        .background(Color.appCard)
        .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Gallery.itemRadius))
        .overlay {
            let overlayColor = isEarned ? Color(hex: medal.colorHex).opacity(DesignTokens.SystemOpacity.glassStrong) : Color.appBorder.opacity(DesignTokens.SystemOpacity.disabled)
            RoundedRectangle(cornerRadius: DesignSystem.Gallery.itemRadius)
                .stroke(overlayColor, lineWidth: DesignTokens.Spacing.borderWidth)
        }
        .shadow(color: isEarned ? Color(hex: medal.colorHex).opacity(DesignTokens.SystemOpacity.disabled) : .clear, radius: DesignTokens.SystemRadius.small, y: DesignTokens.SystemStroke.heavy)
        .grayscale(isEarned ? 0 : 1)
        .opacity(isEarned ? DesignTokens.Colors.Opacity.fullOpacity : DesignTokens.SystemOpacity.strong) // 0.9
    }
}

/// 奖章奖励弹窗
struct MedalRewardPopup: View {
    let medal: MedalService.Medal
    let onDismiss: () -> Void
    @State private var isAnimating = false
    
    var body: some View {
        ZStack {
            Color.theme.black.opacity(DesignTokens.SystemOpacity.disabled) // 0.4
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)
            
            VStack(spacing: DesignTokens.Spacing.medium) {
                // 顶部闪烁装饰
                ZStack {
                    let baseColor = Color(hex: medal.colorHex)
                    Circle()
                        .fill(baseColor.opacity(DesignTokens.Colors.Opacity.dimmedOpacity))
                        .frame(width: DesignSystem.Gallery.mainIconSize, height: DesignSystem.Gallery.mainIconSize)
                        .blur(radius: DesignSystem.Gallery.blurRadius)
                        .scaleEffect(isAnimating ? FeatureConstants.MedalAnimationScale.glowMax : FeatureConstants.MedalAnimationScale.glowMin)
                    
                    Image(systemName: medal.icon)
                        .font(.system(size: DesignSystem.Gallery.mainIconSize, weight: .black))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [baseColor, baseColor.opacity(DesignTokens.Opacity.dim)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .shadow(color: baseColor.opacity(DesignTokens.SystemOpacity.soft), radius: DesignTokens.Spacing.loosePadding, y: DesignTokens.Spacing.standardPadding) // 0.5, 20, 10
                        .scaleEffect(isAnimating ? FeatureConstants.MedalAnimationScale.iconMax : FeatureConstants.MedalAnimationScale.iconMin)
                }
                .padding(.top, DesignTokens.Spacing.standardPadding)
                
                VStack(spacing: DesignTokens.Spacing.medium) {
                    Text(L10n.Insight.Medal.congrats)
                        .font(.subheadline.bold())
                        .foregroundStyle(.appAccent)
                        .kerning(DesignTokens.SystemSpacing.atomic)
                    
                    Text(L10n.Insight.tr(medal.titleKey))
                        .font(.title.bold())
                        .foregroundStyle(.appText)
                    
                    Text(L10n.Insight.tr(medal.descKey))
                        .font(.body)
                        .foregroundStyle(.appSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, DesignTokens.Metrics.heroValueSize)
                }
                
                Button(action: onDismiss) {
                    let baseColor = Color(hex: medal.colorHex)
                    Text(L10n.Common.awesome)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: DesignSystem.Gallery.callToActionWidth, height: DesignSystem.Gallery.callToActionHeight)
                        .background {
                            Capsule()
                                .fill(LinearGradient(colors: [baseColor, baseColor.opacity(DesignTokens.Colors.Opacity.secondaryOpacity)], startPoint: .leading, endPoint: .trailing))
                        }
                        .shadow(color: baseColor.opacity(DesignTokens.Colors.Opacity.disabledOpacity), radius: DesignTokens.SystemRadius.small, y: DesignTokens.SystemSpacing.small) // 0.3, 10, 6
                }
                .buttonStyle(.plain)
                .padding(.bottom, DesignTokens.Spacing.standardPadding)
                .scaleEffect(isAnimating ? 1 : FeatureConstants.MedalAnimationScale.iconMin)
            }
            .frame(maxWidth: DesignTokens.Spacing.Gallery.rewardPopupWidth)
            .background(
                RoundedRectangle(cornerRadius: DesignSystem.Gallery.containerRadius)
                    .fill(Color.appCard)
                    .overlay(
                        RoundedRectangle(cornerRadius: DesignSystem.Gallery.containerRadius)
                            .stroke(LinearGradient(colors: [.appGloss.opacity(DesignTokens.Colors.Opacity.dimmedOpacity), .clear], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: DesignTokens.Spacing.borderWidth)
                    )
            )
            .padding(DesignSystem.Gallery.containerPadding)
            .scaleEffect(isAnimating ? 1 : FeatureConstants.MedalAnimationScale.cardMin)
            .opacity(isAnimating ? 1 : 0)
        }
        .onAppear {
            withAnimation(.appProminent) {
                isAnimating = true
            }
        }
    }
}

/// 勋章墙完整展示界面：展示解锁总进度并按类别分组网格呈现全部勋章
struct MedalWallView: View {
    @EnvironmentObject private var medalService: MedalService
    @Environment(ThemeManager.self) private var themeManager

    private static let categoryOrder: [MedalService.Medal.Category] = [
        .explore, .accumulation, .connection
    ]

    /// 计算已解锁进度比例（带除零与 [0, 1] 边界保护）
    internal static func progressRatio(earned: Int, total: Int) -> Double {
        guard total > 0 else { return 0 }
        let clampedEarned = min(total, max(0, earned))
        return Double(clampedEarned) / Double(total)
    }

    /// 获取勋章分类对应的本地化标题
    internal static func categoryTitle(for category: MedalService.Medal.Category) -> String {
        switch category {
        case .explore: return L10n.Insight.Medal.Category.explore
        case .accumulation: return L10n.Insight.Medal.Category.accumulation
        case .connection: return L10n.Insight.Medal.Category.connection
        }
    }

    private var gridColumns: [GridItem] {
        [
            GridItem(
                .adaptive(minimum: DesignTokens.Metrics.statCardMinWidth),
                spacing: DesignSystem.Grid.standardSpacing
            )
        ]
    }

    var body: some View {
        ZStack {
            themeManager.pageBackground()
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.large) {
                    progressHeaderCard

                    ForEach(Self.categoryOrder, id: \.self) { category in
                        let medals = medalService.allMedals.filter { $0.category == category }
                        if !medals.isEmpty {
                            categorySection(title: Self.categoryTitle(for: category), medals: medals)
                        }
                    }
                }
                .padding(DesignTokens.Spacing.standardPadding)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle(L10n.Insight.Medal.Wall.title)
        .appNavigationBarTitleDisplayMode(.inline)
    }

    private var progressHeaderCard: some View {
        let total = medalService.allMedals.count
        let earned = medalService.earnedMedalIDs.count
        let progress = Self.progressRatio(earned: earned, total: total)

        return VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            HStack {
                Label(L10n.Insight.Medal.totalEarned, systemImage: DesignTokens.Icons.sparkles)
                    .font(.system(size: DesignTokens.Typography.headlineFontSize, weight: .bold))
                    .foregroundStyle(.appText)

                Spacer()

                Text("\(earned)/\(total)")
                    .font(.system(size: DesignTokens.Typography.titleFontSize, weight: .bold, design: .rounded))
                    .foregroundStyle(.appAccent)
            }

            ProgressView(value: progress)
                .tint(.appAccent)

            Text(L10n.Insight.Medal.progress)
                .font(.system(size: DesignTokens.Typography.captionFontSize))
                .foregroundStyle(.appSecondary)
        }
        .padding(DesignTokens.Spacing.standardPadding)
        .background(Color.appCard)
        .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Gallery.itemRadius))
        .overlay {
            RoundedRectangle(cornerRadius: DesignSystem.Gallery.itemRadius)
                .stroke(Color.appBorder.opacity(DesignTokens.SystemOpacity.disabled), lineWidth: DesignTokens.Spacing.borderWidth)
        }
    }

    private func categorySection(title: String, medals: [MedalService.Medal]) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            Text(title)
                .font(.system(size: DesignTokens.Typography.headlineFontSize, weight: .bold))
                .foregroundStyle(.appText)
                .padding(.leading, DesignTokens.Spacing.tiny)

            LazyVGrid(columns: gridColumns, spacing: DesignSystem.Grid.standardSpacing) {
                ForEach(medals) { medal in
                    MedalCard(
                        medal: medal,
                        isEarned: medalService.earnedMedalIDs.contains(medal.id)
                    )
                }
            }
        }
    }
}

/// 勋章墙可复用入口卡片（用于洞察面板与个人中心一键进入勋章墙）
struct MedalWallEntryCard: View {
    @EnvironmentObject private var medalService: MedalService

    var body: some View {
        let total = medalService.allMedals.count
        let earned = medalService.earnedMedalIDs.count
        let progress = MedalWallView.progressRatio(earned: earned, total: total)

        HStack(spacing: DesignTokens.Spacing.medium) {
            ZStack {
                Circle()
                    .fill(Color.appAccent.opacity(DesignTokens.Colors.Opacity.glassOpacity))
                    .frame(width: DesignTokens.Metrics.iconBoxSize, height: DesignTokens.Metrics.iconBoxSize)

                Image(systemName: DesignTokens.Icons.sparkles)
                    .font(.system(size: DesignTokens.Typography.headlineFontSize, weight: .bold))
                    .foregroundStyle(.appAccent)
            }

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.tiny) {
                HStack {
                    Text(L10n.Insight.Medal.Wall.title)
                        .font(.system(size: DesignTokens.Typography.subheadlineFontSize, weight: .bold))
                        .foregroundStyle(.appText)

                    Spacer()

                    Text("\(earned)/\(total)")
                        .font(.system(size: DesignTokens.Typography.captionFontSize, weight: .bold, design: .rounded))
                        .foregroundStyle(.appAccent)
                }

                ProgressView(value: progress)
                    .tint(.appAccent)
            }

            Image(systemName: DesignTokens.Icons.chevronRight)
                .font(.system(size: DesignTokens.Typography.captionFontSize, weight: .semibold))
                .foregroundStyle(.appSecondary)
        }
        .padding(DesignTokens.Spacing.standardPadding)
        .background(Color.appCard)
        .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Gallery.itemRadius))
        .overlay {
            RoundedRectangle(cornerRadius: DesignSystem.Gallery.itemRadius)
                .stroke(Color.appBorder.opacity(DesignTokens.SystemOpacity.disabled), lineWidth: DesignTokens.Spacing.borderWidth)
        }
    }
}

/// 个人信息页内嵌勋章墙区块（与「资产大盘」同风格 `AppCard`，无需二级跳转，全平台一致）
struct ProfileMedalWallSection: View {
    @EnvironmentObject private var medalService: MedalService

    private var gridColumns: [GridItem] {
        [
            GridItem(
                .adaptive(minimum: DesignTokens.Metrics.statCardMinWidth),
                spacing: DesignTokens.Spacing.medium
            )
        ]
    }

    var body: some View {
        let total = medalService.allMedals.count
        let earned = medalService.earnedMedalIDs.count
        let progress = MedalWallView.progressRatio(earned: earned, total: total)

        AppCard {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                HStack(spacing: DesignTokens.SystemSpacing.element) {
                    Image(systemName: DesignTokens.Icons.sparkles)
                        .foregroundStyle(Color.theme.accent)
                    Text(L10n.Insight.Medal.Wall.title)
                        .font(.headline.bold())
                        .foregroundStyle(.primary)

                    Spacer()

                    Text("\(earned)/\(total)")
                        .font(.system(size: DesignTokens.Typography.subheadlineFontSize, weight: .bold, design: .rounded))
                        .foregroundStyle(.appAccent)
                }

                ProgressView(value: progress)
                    .tint(.appAccent)

                LazyVGrid(columns: gridColumns, spacing: DesignTokens.Spacing.medium) {
                    ForEach(medalService.allMedals) { medal in
                        MedalCard(
                            medal: medal,
                            isEarned: medalService.earnedMedalIDs.contains(medal.id)
                        )
                    }
                }
            }
            .padding(DesignTokens.Spacing.medium)
        }
    }
}
