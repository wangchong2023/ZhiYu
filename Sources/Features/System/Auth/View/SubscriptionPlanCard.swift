//
//  SubscriptionPlanCard.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/06/11.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：订阅套餐卡片组件，展示 Free/Pro 套餐对比与计费周期选择器。
//

import SwiftUI
import UFPDesignSystem

/// 订阅套餐卡片对比组件（Free vs Pro）
@MainActor
struct SubscriptionPlanCard: View {
    let selectedCycle: BillingCycle
    var pricing: SubscriptionPricingDisplay = .fallback
    let onCycleChange: (BillingCycle) -> Void

    /// Pro 套餐统一的紫蓝渐变，消除多处 LinearGradient 重复
    private static let proGradient = LinearGradient(colors: [Color.theme.purple, Color.theme.blue], startPoint: .topLeading, endPoint: .bottomTrailing)

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.medium) {
            cycleTabSelector
            tierCardsSection
        }
    }

    // MARK: - 周期选择器

    private var cycleTabSelector: some View {
        HStack(spacing: DesignTokens.Spacing.medium) {
            cycleButton(
                cycle: .monthly,
                title: L10n.Auth.monthly,
                price: pricing.monthlyPriceText,
                badge: nil
            )
            cycleButton(
                cycle: .yearly,
                title: L10n.Auth.yearly,
                price: pricing.yearlyPriceText,
                badge: L10n.Auth.save20Percent
            )
        }
    }

    /// 通用周期按钮，消除月付/年付按钮的 Button+VStack+cycleButtonContent+cycleButtonStyle 重复
    @ViewBuilder
    private func cycleButton(
        cycle: BillingCycle,
        title: String,
        price: String,
        badge: String?
    ) -> some View {
        Button(action: {
            HapticFeedback.shared.trigger(.selection)
            onCycleChange(cycle)
        }) {
            VStack(spacing: DesignTokens.SystemSpacing.atomic) {
                if let badge {
                    HStack(spacing: DesignTokens.SystemSpacing.tiny) {
                        Text(title)
                            .font(.subheadline.bold())
                        Text(badge)
                            .font(.system(size: DesignTokens.SystemFontSize.nano, weight: .bold)) // Dynamic Type
                            .foregroundStyle(.white)
                            .padding(.horizontal, DesignTokens.SystemSpacing.tiny)
                            .padding(.vertical, DesignTokens.SystemSpacing.divider)
                            .background(Color.theme.blue)
                            .clipShape(Capsule())
                    }
                } else {
                    Text(title)
                        .font(.subheadline.bold())
                }
                Text(price)
                    .font(.system(size: DesignTokens.SystemFontSize.micro)) // Dynamic Type
            }
            .cycleButtonContent(isSelected: selectedCycle == cycle)
        }
        .cycleButtonStyle(isSelected: selectedCycle == cycle, gradient: Self.proGradient)
    }

    // MARK: - 套餐卡片对比

    private var tierCardsSection: some View {
        HStack(spacing: DesignTokens.Spacing.medium) {
            // Free Card
            VStack(alignment: .leading, spacing: DesignTokens.SystemSpacing.element) {
                HStack {
                    Image(systemName: DesignTokens.Icons.lightbulb)
                        .font(.title3)
                        .foregroundStyle(.appSecondary)
                        .frame(width: DesignSystem.Timeline.iconCircleSize, height: DesignSystem.Timeline.iconCircleSize)
                        .background(Color.appBorder.opacity(DesignTokens.Opacity.subtle))
                        .clipShape(Circle())

                    Spacer()

                    Text(FeatureConstants.DefaultValue.freePlanName)
                        .font(.system(size: DesignTokens.SystemFontSize.nano, weight: .bold)) // Dynamic Type
                        .foregroundStyle(.appSecondary)
                        .padding(.horizontal, DesignTokens.SystemSpacing.small)
                        .padding(.vertical, DesignTokens.SystemSpacing.atomic)
                        .overlay(
                            Capsule().stroke(Color.appBorder, lineWidth: DesignTokens.SystemStroke.divider)
                        )
                }
                Text(L10n.Auth.priceMonthlyFree)
                    .font(.title3.bold())
                    .foregroundStyle(.appText)

                Text(L10n.Auth.freePlanDesc)
                    .planDescStyle()
            }
            .planCardContainerBase()
            .background(Color.appCard.opacity(DesignTokens.SystemOpacity.glassStrong))
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.largeRadius))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Spacing.largeRadius)
                    .stroke(Color.appBorder.opacity(DesignTokens.Opacity.prominent), lineWidth: DesignTokens.SystemStroke.emphasis)
            )

            // Pro Card
            VStack(alignment: .leading, spacing: DesignTokens.SystemSpacing.element) {
                HStack {
                    Image(systemName: DesignTokens.Icons.boltFill)
                        .font(.title3)
                        .foregroundStyle(.white)
                        .frame(width: DesignSystem.Timeline.iconCircleSize, height: DesignSystem.Timeline.iconCircleSize)
                        .background(Self.proGradient)
                        .clipShape(Circle())

                    Spacer()

                    Text(L10n.Auth.proPlan)
                        .font(.system(size: DesignTokens.SystemFontSize.nano, weight: .bold)) // Dynamic Type
                        .foregroundStyle(.white)
                        .padding(.horizontal, DesignTokens.SystemSpacing.small)
                        .padding(.vertical, DesignTokens.SystemSpacing.atomic)
                        .background(LinearGradient(colors: [Color.theme.purple, Color.theme.blue], startPoint: .leading, endPoint: .trailing))
                        .clipShape(Capsule())
                }
                let proPriceStr: String = selectedCycle == .monthly ? pricing.monthlyPriceText : pricing.yearlyMonthlyEquivalentText

                Text(proPriceStr)
                    .font(.title3.bold())
                    .foregroundStyle(.appAccent)

                Text(L10n.Auth.proPlanDesc)
                    .planDescStyle()
            }
            .planCardContainerBase()
            .background(Color.appCard.opacity(DesignTokens.SystemOpacity.disabled))
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.largeRadius))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Spacing.largeRadius)
                    .stroke(
                        Self.proGradient,
                        lineWidth: DesignTokens.SystemStroke.heavy
                    )
            )
            .shadow(color: .purple.opacity(DesignTokens.Opacity.shadow), radius: DesignTokens.SystemShadow.radiusMedium, x: 0, y: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - 订阅套餐卡片修饰符
private extension View {
    /// 周期按钮内容容器样式，消除月付/年付按钮的 frame+padding+foregroundStyle 重复
    func cycleButtonContent(isSelected: Bool) -> some View {
        self
            .frame(maxWidth: .infinity)
            .padding(.vertical, DesignTokens.SystemSpacing.element)
            .foregroundStyle(isSelected ? .appAccent : .appSecondary)
    }

    /// 周期按钮样式，消除月付/年付按钮的重复修饰符链
    func cycleButtonStyle(isSelected: Bool, gradient: LinearGradient) -> some View {
        self
            .buttonStyle(.plain)
            .background(Color.appCard.opacity(DesignTokens.SystemOpacity.glassStrong))
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.SystemRadius.card))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.SystemRadius.card)
                    .stroke(
                        isSelected
                            ? AnyShapeStyle(gradient)
                            : AnyShapeStyle(Color.appBorder.opacity(DesignTokens.Opacity.light)),
                        lineWidth: isSelected ? 2 : 1
                    )
            )
    }

    /// 套餐描述文本样式，消除 Free/Pro Card 的重复
    func planDescStyle() -> some View {
        self
            .font(.system(size: DesignTokens.SystemFontSize.micro))
            .foregroundStyle(.appSecondary)
            .lineLimit(2)
    }

    /// 套餐卡片容器基础布局，消除 Free/Pro Card 的 padding+frame 重复
    func planCardContainerBase() -> some View {
        self
            .padding(DesignTokens.Spacing.medium)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
