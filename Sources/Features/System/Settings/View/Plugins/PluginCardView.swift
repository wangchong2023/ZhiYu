//
//  PluginCardView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/11/25.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层 / 插件市场组件
//  核心职责：提供插件来源标识枚举（PluginSource）与通用插件卡片视图（PluginCard），
//           支持本地/远程图标加载、版本号自适应展示与一键安装/卸载交互。
//

import SwiftUI
import Dependencies
import UFPCore
import UFPDesignSystem

/// 插件来源类型
enum PluginSource: String {
    case local
    case community
    /// 市场列表未加载时的未知来源状态，避免将社区插件误判为本地
    case unknown
}

/// 插件卡片通用视图组件
struct PluginCard: View {
    let name: String
    let version: String
    var summary: String?
    var author: String?
    var downloads: String?
    var rating: Double?
    var icon: String = "puzzlepiece.fill"
    var pluginID: String?
    var source: PluginSource?
    var isLocal: Bool = false
    var isSelected: Bool = false
    var marketPlugin: MarketPlugin?
    var marketService: PluginMarketService?

    private var isInstalled: Bool {
        guard let id = pluginID else { return false }
        return registry.plugins.contains {
            $0.manifest.id == id || $0.manifest.id.hasSuffix("." + id)
        }
    }

    @Dependency(\.pluginRegistry) var registry
    @Environment(\.interfaceIdiom) private var idiom
    @State private var localIcon: AppImage?

    /// 自适应计算插件的展示版本号，已安装则优先显示真实本地版本号
    private var displayVersion: String {
        if let id = pluginID, let localPlugin = findLocalPlugin(for: id) {
            return localPlugin.manifest.version
        }
        return version
    }

    private static let summaryLineLimit = 2
    private static let zeroDownloadsLiteral = "0"

    private var hasVisibleDownloads: Bool {
        guard let downloads, !downloads.isEmpty else { return false }
        return downloads != Self.zeroDownloadsLiteral
    }

    private var hasVisibleRating: Bool {
        guard let rating else { return false }
        return rating > .zero
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            // 1. 顶行：图标 + 名称/作者 + 获取/安装按钮
            HStack(spacing: DesignTokens.Spacing.medium) {
                pluginIconView

                VStack(alignment: .leading, spacing: DesignTokens.Spacing.atomic) {
                    Text(name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.appText)
                        .lineLimit(1)

                    if let author = author, !author.isEmpty {
                        Text(author)
                            .font(.caption)
                            .foregroundStyle(.appSecondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: DesignTokens.Spacing.small)

                actionButton
            }

            // 2. 中行：两行功能简介（App Store 卡片核心价值层）
            if let summary = summary, !summary.isEmpty {
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.appSecondary)
                    .lineLimit(Self.summaryLineLimit)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer(minLength: .zero)

            // 3. 底行：低饱和度来源胶囊 + 版本号 + 非零统计
            HStack(spacing: DesignTokens.Spacing.small) {
                if let src = source {
                    let isQuietMacTag = idiom == .mac
                    Text(sourceLabel(src))
                        .font(.system(size: DesignTokens.Typography.microFontSize, weight: .medium))
                        .padding(.horizontal, DesignTokens.SystemSpacing.small)
                        .padding(.vertical, DesignTokens.SystemSpacing.atomic)
                        .background(isQuietMacTag ? Color.appCard : sourceColor(src).opacity(DesignTokens.Opacity.subtle))
                        .foregroundStyle(isQuietMacTag ? Color.appSecondary : sourceColor(src))
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(isQuietMacTag ? Color.appBorder.opacity(DesignTokens.Opacity.dim) : Color.clear, lineWidth: DesignTokens.SystemStroke.hairline)
                        )
                        .fixedSize(horizontal: true, vertical: false)
                }

                Text("v\(displayVersion)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.appSecondary)
                    .fixedSize(horizontal: true, vertical: false)

                Spacer()

                if hasVisibleDownloads, let downloads = downloads {
                    Label(downloads, systemImage: DesignTokens.Icons.arrowDownCircle)
                        .font(.system(size: DesignTokens.Typography.microFontSize))
                        .foregroundStyle(.appSecondary)
                }

                if hasVisibleRating, let rating = rating {
                    Label(String(format: "%.1f", rating), systemImage: DesignTokens.Icons.star)
                        .font(.system(size: DesignTokens.Typography.microFontSize))
                        .foregroundStyle(Color.theme.yellow)
                }
            }
            .padding(.top, DesignTokens.Spacing.tiny)
            .overlay(alignment: .top) {
                Divider()
                    .opacity(DesignTokens.Opacity.dim)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(DesignTokens.Spacing.standardPadding)
        .background(RoundedRectangle(cornerRadius: DesignTokens.SystemRadius.section, style: .continuous).fill(.ultraThinMaterial))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.SystemRadius.section, style: .continuous)
                .stroke(
                    isSelected ? Color.appAccent : Color.theme.white.opacity(DesignTokens.SystemOpacity.glass),
                    lineWidth: isSelected ? DesignTokens.SystemStroke.selected : DesignTokens.SystemStroke.hairline
                )
        )
        .shadow(color: Color.theme.black.opacity(DesignTokens.SystemOpacity.faint), radius: DesignTokens.SystemShadow.radiusMedium, x: 0, y: DesignTokens.SystemShadow.offsetSmall)
        .task {
            if let id = pluginID {
                // 兼容支持物理包名 ID 与市场简短 ID 的匹配
                let targetID = resolveTargetID(for: id)

                if let url = registry.iconURL(for: targetID) {
                    // 使用后台异步线程在非 UI 线程中读取物理图片数据，避免直接读取 I/O 导致 UI 卡顿
                    Task.detached(priority: .background) {
                        if let data = try? Data(contentsOf: url), let image = AppImage(data: data) {
                            await MainActor.run {
                                self.localIcon = image
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var pluginIconView: some View {
        if let appImage = localIcon {
            Image(appImage: appImage)
                .renderingMode(.original)
                .resizable().scaledToFit()
                .frame(width: DesignSystem.Action.minTouchTarget, height: DesignSystem.Action.minTouchTarget)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.SystemRadius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DesignTokens.SystemRadius.card, style: .continuous).stroke(Color.appBorder.opacity(DesignTokens.SystemOpacity.glass), lineWidth: DesignTokens.SystemStroke.hairline))
        } else if let iconURL = URL(string: icon), iconURL.scheme?.hasPrefix(SystemConstants.URLScheme.httpLiteral) == true {
            PluginRemoteIconLoader(
                iconURL: iconURL,
                size: DesignSystem.Action.minTouchTarget,
                cornerRadius: DesignTokens.SystemRadius.card,
                strokeOpacity: DesignTokens.SystemOpacity.glass,
                strokeColor: Color.appBorder,
                emptyContent: {
                    Image(systemName: DesignTokens.Icons.puzzlepieceExtensionFill)
                        .font(.title3)
                        .foregroundStyle(.appSecondary.opacity(DesignTokens.Colors.Opacity.disabledOpacity))
                        .frame(width: DesignSystem.Action.minTouchTarget, height: DesignSystem.Action.minTouchTarget)
                        .background(Color.appCard.opacity(DesignTokens.Opacity.prominent))
                },
                fallback: { pluginCardFallbackIcon }
            )
        } else {
            pluginGradientIcon(icon)
                .pluginIconContainerStyle(cornerRadius: DesignTokens.SystemRadius.card, strokeOpacity: DesignTokens.SystemOpacity.glass)
        }
    }

    private func sourceLabel(_ src: PluginSource) -> String {
        switch src {
        case .local: return L10n.Plugin.Detail.categoryLocal
        case .community: return L10n.Plugin.Detail.categoryCommunity
        case .unknown: return L10n.Plugin.Detail.categoryUnknown
        }
    }

    private func sourceColor(_ src: PluginSource) -> Color {
        switch src {
        case .local: return Color.theme.green
        case .community: return Color.theme.orange
        case .unknown: return Color.theme.gray
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        if isInstalled {
            HStack(spacing: DesignTokens.SystemSpacing.tiny) {
                Image(systemName: DesignTokens.Icons.delete)
                    .font(.caption2)
                Text(L10n.Plugin.Action.uninstall)
                    .font(.caption.bold())
            }
            .actionPillStyle(background: Color.theme.red)
            .onTapGesture {
                guard let id = pluginID else { return }
                HapticFeedback.shared.trigger(.success)
                let targetID = resolveTargetID(for: id)
                registry.unloadPlugin(id: targetID)
            }
        } else if let marketPlugin = marketPlugin, let service = marketService {
            let isDownloading = service.downloadingPluginID == pluginID
            HStack(spacing: DesignTokens.SystemSpacing.tiny) {
                if isDownloading {
                    ProgressView()
                        .scaleEffect(DesignTokens.Animations.compactProgressScale)
                } else {
                    Image(systemName: DesignTokens.Icons.icloudArrowDown)
                        .font(.caption2)
                }
                Text(L10n.Plugin.Action.install)
                    .font(.caption.bold())
            }
            .actionPillStyle(background: Color.appAccent)
            .onTapGesture {
                guard !isDownloading else { return }
                HapticFeedback.shared.trigger(.selection)
                Task {
                    _ = await service.downloadPlugin(marketPlugin)
                }
            }
        }
    }

    /// 远程图标加载失败时的 fallback 拼图块默认图标（带渐变底）
    private var pluginCardFallbackIcon: some View {
        pluginGradientIcon(DesignTokens.Icons.puzzlepieceExtensionFill)
    }

    /// 构建带渐变背景的插件图标，消除 Image+LinearGradient 重复
    private func pluginGradientIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.title3)
            .foregroundStyle(.white)
            .frame(width: DesignSystem.Action.minTouchTarget, height: DesignSystem.Action.minTouchTarget)
            .background(LinearGradient(colors: [Color.appAccent, Color.appAccent.opacity(DesignTokens.SystemOpacity.active)], startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    /// 查找本地已安装插件实体，消除 displayVersion 与 resolveTargetID 的重复查询
    private func findLocalPlugin(for id: String) -> KnowledgePlugin? {
        registry.plugins.first(where: {
            $0.manifest.id == id || $0.manifest.id.hasSuffix("." + id)
        })
    }

    /// 解析插件真实 ID，兼容物理包名 ID 与市场简短 ID 的匹配
    private func resolveTargetID(for id: String) -> String {
        findLocalPlugin(for: id)?.manifest.id ?? id
    }
}

/// 插件卡片图标容器样式修饰符，消除重复的 frame+clipShape+overlay 链
private extension View {
    func pluginIconContainerStyle(cornerRadius: CGFloat, strokeOpacity: Double) -> some View {
        self
            .frame(width: DesignSystem.Action.minTouchTarget, height: DesignSystem.Action.minTouchTarget)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).stroke(Color.theme.white.opacity(strokeOpacity), lineWidth: DesignTokens.SystemStroke.hairline))
    }

    /// 操作按钮胶囊样式，消除重复的 padding+background+clipShape+foregroundStyle+contentShape 链
    func actionPillStyle(background: Color) -> some View {
        self
            .padding(.horizontal, DesignTokens.SystemSpacing.small)
            .padding(.vertical, DesignTokens.SystemSpacing.tiny)
            .background(background)
            .clipShape(Capsule())
            .foregroundStyle(.white)
            .contentShape(Capsule())
    }
}
