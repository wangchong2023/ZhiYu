//
//  AboutView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 应用层
//  核心职责：构建 About 界面的 UI 视图层组件。
//
import SwiftUI
import UFPDesignSystem

/// 关于页面
struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    /// 独立页面展示时显示右上角「完成」按钮；嵌入 SettingsView 时隐藏
    var showsDismissButton: Bool = true
    /// 嵌入父容器时复用父级统一背景，避免重复叠加渐变与模糊层
    var usesEmbeddedBackground: Bool = false
    
    var body: some View {
        ScrollView {
            VStack(spacing: DesignTokens.Spacing.huge) {
                // App Icon & Name
                VStack(spacing: DesignTokens.Spacing.medium) {
                    ZStack {
                        RoundedRectangle(cornerRadius: DesignTokens.Spacing.giant)
                            .fill(LinearGradient(colors: [.appAccent, .appConcept], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: DesignTokens.Spacing.About.logoSize, height: DesignTokens.Spacing.About.logoSize)
                            .shadow(color: .appAccent.opacity(DesignTokens.Opacity.shadow), radius: 15, y: 8)
                        
                        // 修正：使用 DesignTokens.Icons.library 作为标志图标，以确保与 Splash 启动页的品牌标志完全一致
                        Image(systemName: DesignTokens.Icons.library)
                            .font(.system(size: DesignTokens.Spacing.About.logoSize / 2))
                            .foregroundStyle(.white)
                    }
                    
                    VStack(spacing: DesignTokens.Spacing.tiny) {
                        Text(L10n.Common.appName)
                            .font(.title2.bold())
                    }
                }
                .padding(.top, DesignTokens.ComponentSpacing.ultra)
                
                // 去粗糙化：移除在此处误引用的 L10n.Vault.subtitle (即“选择一个笔记本开始探索”提示语)
                
                // Info List
                VStack(spacing: DesignTokens.SystemSpacing.divider) {
                    infoRow(title: L10n.Settings.About.developer, value: L10n.Settings.About.developerName)
                    Divider().padding(.leading, DesignTokens.Spacing.standardPadding)
                    
                    // 将“官方网站”只读文本更换为 Link，支持点击调用系统默认浏览器进行跳转
                    HStack {
                        Text(L10n.Settings.About.website)
                            .foregroundStyle(.primary)
                        Spacer()
                        if let url = URL(string: APIPaths.officialWebsite) {
                            Link(APIPaths.officialWebsite, destination: url)
                                .font(.body)
                                .foregroundColor(Color.theme.blue) // 采用高亮蓝色以暗示可交互的超链接属性
                        } else {
                            Text(APIPaths.officialWebsite)
                                .foregroundStyle(.appSecondary)
                        }
                    }
                    .padding(DesignTokens.Spacing.standardPadding)
                    
                    Divider().padding(.leading, DesignTokens.Spacing.standardPadding)
                    infoRow(title: L10n.Settings.About.version, value: versionDisplayString)
                    Divider().padding(.leading, DesignTokens.Spacing.standardPadding)
                    infoRow(title: L10n.Settings.About.build, value: buildDetailString)
                    if !buildTimestampString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Divider().padding(.leading, DesignTokens.Spacing.standardPadding)
                        infoRow(title: L10n.Settings.About.buildTime, value: buildTimestampString)
                    }
                }
                .background(Color.appCard.opacity(DesignTokens.Opacity.soft))
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius))
                .padding(.horizontal, DesignTokens.Spacing.standardPadding)
                
                Spacer()
                
                // Copyright
                Text(L10n.Settings.About.copyright)
                    .font(.caption2)
                    .foregroundStyle(.appSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, DesignTokens.ComponentSpacing.ultra)
            }
        }
        .background {
            if !usesEmbeddedBackground {
                PageBackgroundView(accentColor: .appAccent)
                    .ignoresSafeArea()
            }
        }
        .navigationTitle(L10n.Settings.Section.about)
        .appNavigationBarTitleDisplayMode(.inline)
        .appToolbarBackgroundHidden()
        .navigationBarBackButtonHidden(false)
        .toolbar {
            if showsDismissButton {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Common.done) {
                        dismiss()
                    }
                }
            }
        }
    }
    
    /// 版本号（SemVer），从 Info.plist 的 CFBundleShortVersionString 读取
    private var versionDisplayString: String {
        VersionInfoFormatter.semVerString(from: Bundle.main.infoDictionary)
    }

    /// 构建详情：构建号 + 短哈希
    private var buildDetailString: String {
        VersionInfoFormatter.buildDetailString(from: Bundle.main.infoDictionary)
    }

    /// 构建时间，从 Info.plist 的 BUILD_TIMESTAMP 读取
    private var buildTimestampString: String {
        VersionInfoFormatter.buildTimestampString(from: Bundle.main.infoDictionary)
    }

    private func infoRow(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.primary)
            Spacer()
            Text(value)
                .foregroundStyle(.appSecondary)
        }
        .padding(DesignTokens.Spacing.standardPadding)
    }
}
