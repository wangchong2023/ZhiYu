//
//  SubscriptionPlanView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/06/11.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：订阅套餐页面容器，组合套餐卡片、功能对比网格与购买流程子视图。
//

import SwiftUI
import StoreKit
import Dependencies
import UFPDesignSystem

/// 订阅周期
enum BillingCycle {
    case monthly
    case yearly
}

/// 套餐权益条目
struct PlanFeature {
    let icon: String
    let title: String
    let value: String
}

/// 套餐展示价格模型：优先使用 StoreKit 2 `Product.displayPrice` 动态定价，未获取到时自动回退本地 L10n 兜底
struct SubscriptionPricingDisplay: Equatable {
    private enum Constants {
        static let monthsPerYear: Decimal = 12
    }

    let monthlyPriceText: String
    let yearlyPriceText: String
    let yearlyMonthlyEquivalentText: String
    let upgradeMonthlyButtonText: String
    let upgradeYearlyButtonText: String

    static var fallback: SubscriptionPricingDisplay {
        SubscriptionPricingDisplay(
            monthlyPriceText: L10n.Auth.priceMonthlyPro,
            yearlyPriceText: L10n.Auth.priceYearlyPro,
            yearlyMonthlyEquivalentText: L10n.Auth.priceMonthlyProEquivalent,
            upgradeMonthlyButtonText: L10n.Auth.upgradeToProMonthly,
            upgradeYearlyButtonText: L10n.Auth.upgradeToProYearly
        )
    }

    static func from(products: [Product]) -> SubscriptionPricingDisplay {
        guard !products.isEmpty else { return .fallback }
        let monthly = products.first { $0.id == AppConstants.Subscription.monthlyProductId }
        let yearly = products.first { $0.id == AppConstants.Subscription.yearlyProductId }

        let monthlyText = monthly.map { "\($0.displayPrice) / \(L10n.Auth.monthly)" } ?? L10n.Auth.priceMonthlyPro
        let yearlyText = yearly.map { "\($0.displayPrice) / \(L10n.Auth.yearly)" } ?? L10n.Auth.priceYearlyPro
        let equivalentText: String = {
            guard let yearly else { return L10n.Auth.priceMonthlyProEquivalent }
            let perMonth = yearly.price / Constants.monthsPerYear
            return "\(perMonth.formatted(yearly.priceFormatStyle)) / \(L10n.Auth.monthly)"
        }()
        let upgradeMonthly = monthly.map { "\(L10n.Auth.upgradeToPro) - \($0.displayPrice)" } ?? L10n.Auth.upgradeToProMonthly
        let upgradeYearly = yearly.map { "\(L10n.Auth.upgradeToPro) - \($0.displayPrice)" } ?? L10n.Auth.upgradeToProYearly

        return SubscriptionPricingDisplay(
            monthlyPriceText: monthlyText,
            yearlyPriceText: yearlyText,
            yearlyMonthlyEquivalentText: equivalentText,
            upgradeMonthlyButtonText: upgradeMonthly,
            upgradeYearlyButtonText: upgradeYearly
        )
    }
}

@MainActor
public struct SubscriptionPlanView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.interfaceIdiom) private var idiom
    @Environment(AuthService.self) private var authService
    @Environment(ThemeManager.self) var themeManager
    @Dependency(\.pluginRegistry) var registry

    private enum Constants {
        static let barHeight: CGFloat = 6
        static let popoverWidth: CGFloat = 280
        /// 无限额度阈值 (超过此值视为无限)
        static let unlimitedMaxValue: Int = 999999
    }

    // MARK: - 状态变量
    @State private var isPurchasing = false
    @State private var isUpgradeSuccess = false
    @State private var selectedCycle: BillingCycle = .yearly
    @State private var errorMessage: String?
    @State private var isQuotaExpanded = false
    @State private var pricing: SubscriptionPricingDisplay = .fallback
    @State private var loadedProducts: [Product] = []

    // MARK: - 权益对比数据

    private var freeFeatures: [PlanFeature] {
        [
            PlanFeature(icon: "books.vertical", title: L10n.Auth.Feature.vaults, value: L10n.Auth.Feature.vaultsFreeValue),
            PlanFeature(icon: "doc.text", title: L10n.Auth.Feature.pages, value: L10n.Auth.Feature.pagesFreeValue),
            PlanFeature(icon: "puzzlepiece", title: L10n.Auth.Feature.plugins, value: L10n.Auth.Feature.pluginsFreeValue),
            PlanFeature(icon: "sparkle", title: L10n.Auth.Feature.aiSynth, value: L10n.Auth.Feature.aiSynthFreeValue),
            PlanFeature(icon: "lock.shield", title: L10n.Auth.Feature.privacySecurity, value: L10n.Auth.Feature.privacySecurityFreeValue)
        ]
    }

    private var proFeatures: [PlanFeature] {
        [
            PlanFeature(icon: "books.vertical.fill", title: L10n.Auth.Feature.vaults, value: L10n.Auth.Feature.vaultsProValue),
            PlanFeature(icon: "doc.text.fill", title: L10n.Auth.Feature.pages, value: L10n.Auth.Feature.pagesProValue),
            PlanFeature(icon: "puzzlepiece.fill", title: L10n.Auth.Feature.plugins, value: L10n.Auth.Feature.pluginsProValue),
            PlanFeature(icon: "sparkles", title: L10n.Auth.Feature.aiSynth, value: L10n.Auth.Feature.aiSynthProValue),
            PlanFeature(icon: "lock.shield.fill", title: L10n.Auth.Feature.privacySecurity, value: L10n.Auth.Feature.privacySecurityProValue)
        ]
    }

    public init() {}

    public var body: some View {
        ZStack {
            themeManager.pageBackground()
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: DesignTokens.Spacing.large) {
                    if !(authService.currentUser?.isPro ?? false) && !isUpgradeSuccess {
                        // 标题
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.atomic) {
                            Text(L10n.Auth.upgradeToPro)
                                .font(.headline.bold())
                                .foregroundStyle(.appText)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        // 套餐卡片对比（含周期切换器）
                        SubscriptionPlanCard(
                            selectedCycle: selectedCycle,
                            pricing: pricing,
                            onCycleChange: { selectedCycle = $0 }
                        )

                        // 权益对比网格
                        SubscriptionFeatureGrid(
                            freeFeatures: freeFeatures,
                            proFeatures: proFeatures
                        )

                        // 错误信息展示
                        if let error = errorMessage {
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(Color.theme.red)
                                .padding(.horizontal, DesignTokens.Spacing.medium)
                        }

                        // 购买流程
                        SubscriptionPurchaseFlow(
                            isPurchasing: $isPurchasing,
                            isUpgradeSuccess: $isUpgradeSuccess,
                            errorMessage: $errorMessage,
                            selectedCycle: selectedCycle,
                            pricing: pricing,
                            loadedProducts: loadedProducts
                        )
                    } else {
                        successView
                    }
                }
                .padding(DesignTokens.Spacing.medium)
                .appDesktopReadableWidth(DesignTokens.Metrics.macReadableContentWidth)
            }

            // 全屏购买 Loading 覆盖
            if isPurchasing {
                AppLoadingOverlay(isLoading: isPurchasing, message: L10n.Auth.purchasing)
            }
        }
        .task {
            if let products = try? await Product.products(for: AppConstants.Subscription.allProductIds), !products.isEmpty {
                loadedProducts = products
                pricing = SubscriptionPricingDisplay.from(products: products)
            }
        }
        .navigationTitle(L10n.Auth.subscription)
        .appNavigationBarTitleDisplayMode(.inline)
        .toolbar {
            appToolbarLeading {
                Button(action: { isQuotaExpanded.toggle() }) {
                    Image(systemName: DesignTokens.Icons.chartBarDoc)
                        .font(.body.bold())
                }
                .appToolbarButtonStyle()
                .popover(isPresented: $isQuotaExpanded) {
                    quotaPopoverContent
                        .presentationCompactAdaptation(.popover)
                }
            }
            if idiom != .mac {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Common.done) { dismiss() }
                }
            }
        }
    }

    // MARK: - 配额监控弹窗 (Popover)

    private var quotaPopoverContent: some View {
        VStack(spacing: DesignTokens.Spacing.medium) {
            Text(L10n.Common.usage)
                .font(.headline.bold())
                .foregroundStyle(.appText)
            
            VStack(spacing: DesignTokens.Spacing.medium) {
                let vaultsCount = VaultService.shared.vaults.count
                let vaultsMax = authService.currentUser?.maxVaults ?? FeatureConstants.SubscriptionQuota.defaultMaxVaults
                glassQuotaCard(title: L10n.Auth.vaultUsage, icon: "books.vertical", current: vaultsCount, max: vaultsMax)

                let pagesCount = VaultService.shared.vaults.reduce(0) { $0 + $1.pageCount }
                let pagesMax = authService.currentUser?.maxPages ?? FeatureConstants.SubscriptionQuota.defaultMaxPages
                glassQuotaCard(title: L10n.Auth.pagesUsage, icon: "doc.text", current: pagesCount, max: pagesMax)

                let pluginsCount = registry.plugins.count
                let pluginsMax = authService.currentUser?.maxPlugins ?? FeatureConstants.SubscriptionQuota.defaultMaxPlugins
                glassQuotaCard(title: L10n.Auth.pluginsUsage, icon: "puzzlepiece", current: pluginsCount, max: pluginsMax)
            }
            .padding(DesignTokens.Spacing.medium)
            .background(Color.appCard.opacity(DesignTokens.SystemOpacity.glassStrong))
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.large))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.large)
                    .stroke(Color.appBorder.opacity(DesignTokens.Opacity.light), lineWidth: DesignTokens.SystemStroke.divider)
            )
        }
        .padding()
        .frame(width: Constants.popoverWidth)
    }

    private func glassQuotaCard(title: String, icon: String, current: Int, max: Int) -> some View {
        // Bug #61 修复：max==0 时除零产生 inf，导致进度条显示满格且 isDanger 误判。
        // max==0 语义为"无配额"或"未初始化"，进度条应显示为 0。
        let safeRatio: Double = (max > 0) ? min(Double(current) / Double(max), 1.0) : 0.0
        let ratio = CGFloat(safeRatio)
        let isDanger = ratio > FeatureConstants.SubscriptionQuota.dangerRatioThreshold

        return VStack(spacing: DesignTokens.Spacing.small) {
            HStack {
                HStack(spacing: DesignTokens.Spacing.tiny) {
                    Image(systemName: icon)
                        .font(.caption2)
                    Text(title)
                        .font(.caption.bold())
                }
                .foregroundStyle(.appSecondary)

                Spacer()

                Text("\(current) / \(max < Constants.unlimitedMaxValue ? "\(max)" : FeatureConstants.SubscriptionQuota.unlimitedSymbol)")
                    .font(.system(.subheadline, design: .rounded).bold())
                    .foregroundStyle(.appText)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.appBorder.opacity(DesignTokens.Opacity.light))
                        .frame(height: Constants.barHeight)

                    let barWidth = max > 0 ? geo.size.width * ratio : 0

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: isDanger ? [Color.theme.red, Color.theme.orange] : [Color.theme.blue, Color.theme.cyan],
                                startPoint: .leading, endPoint: .trailing
                            )
                        )
                        .frame(width: barWidth, height: Constants.barHeight)
                }
            }
            .frame(height: Constants.barHeight)
        }
    }

    // MARK: - 成功卡片

    private var successView: some View {
        AppCard {
            VStack(spacing: DesignTokens.Spacing.medium) {
                Image(systemName: DesignTokens.Icons.crown)
                    .font(.system(size: DesignTokens.SystemFontSize.mega)) // Dynamic Type
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.theme.yellow, Color.theme.orange],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .padding(.top, DesignTokens.Spacing.medium)

                Text(L10n.Auth.upgradeSuccessTitle)
                    .font(.headline)
                    .foregroundStyle(.appText)

                Text(L10n.Auth.upgradeSuccessMessage)
                    .font(.caption)
                    .foregroundStyle(.appSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, DesignTokens.Spacing.medium)
                    .padding(.bottom, DesignTokens.Spacing.medium)
            }
            .frame(maxWidth: .infinity)
        }
    }
}
