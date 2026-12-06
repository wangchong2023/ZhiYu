//
//  AppSheetContainer.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/12/04.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 共享标准层
//  核心职责：提供跨平台统一语义弹窗容器 AppSheetContainer 与 AppSheetMode。
//

import SwiftUI
import UFPDesignSystem

/// 弹窗语义模式（驱动跨平台按钮位置、样式与键盘快捷键，遵循 Apple HIG）
public enum AppSheetMode {
    /// 只读/浏览/诊断类：单退出按钮（默认「完成」，macOS 居底栏右侧并绑定 Esc，iOS 居导航栏右侧）
    case inspector(
        dismissTitle: String = L10n.Common.done,
        onDismiss: (() -> Void)? = nil
    )
    /// 表单提交类：取消（Esc）+ 主操作（Return + `.borderedProminent`）
    case form(
        cancelTitle: String = L10n.Common.cancel,
        primaryTitle: String,
        isPrimaryDisabled: Bool = false,
        cancelAccessibilityID: String? = nil,
        primaryAccessibilityID: String? = nil,
        onCancel: (() -> Void)? = nil,
        onPrimary: () -> Void
    )
}

/// 跨平台统一弹窗骨架：
/// - macOS：顶部标题栏 + 分割线 + 内容区 + 分割线 + 底部右对齐原生操作栏（复用外层单层主题背景，杜绝双层叠画）
/// - iOS/iPadOS：自动映射为标准 `NavigationStack` + inline 标题 + 系统 `.toolbar` 按钮
struct AppSheetContainer<Content: View, HeaderActions: View, Footer: View>: View {
    @Environment(ThemeManager.self) private var theme
    @Environment(\.interfaceIdiom) private var idiom
    @Environment(\.dismiss) private var dismiss

    let title: String
    private let mode: AppSheetMode?
    private let content: Content
    private let headerActions: HeaderActions
    private let footer: Footer

    init(
        title: String,
        @ViewBuilder content: () -> Content,
        @ViewBuilder headerActions: () -> HeaderActions,
        @ViewBuilder footer: () -> Footer
    ) {
        self.title = title
        self.mode = nil
        self.content = content()
        self.headerActions = headerActions()
        self.footer = footer()
    }

    fileprivate init(
        title: String,
        mode: AppSheetMode,
        content: Content,
        headerActions: HeaderActions,
        footer: Footer
    ) {
        self.title = title
        self.mode = mode
        self.content = content
        self.headerActions = headerActions
        self.footer = footer
    }

    var body: some View {
        Group {
            if let mode {
                if idiom == .mac {
                    macStandardBody(mode: mode)
                } else {
                    mobileStandardBody(mode: mode)
                }
            } else {
                legacyBody
            }
        }
        .tint(theme.accentColor)
        .preferredColorScheme(theme.colorSchemeMode.preferredColorScheme)
    }

    // MARK: - macOS 标准三段式骨架（单层背景由外层 DesktopSheetSizeModifier 统一渲染）

    private func macStandardBody(mode: AppSheetMode) -> some View {
        VStack(spacing: .zero) {
            HStack(spacing: DesignTokens.Spacing.small) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.appText)
                Spacer()
                headerActions
            }
            .padding(.horizontal, DesignTokens.Spacing.standardPadding)
            .padding(.vertical, DesignTokens.Spacing.medium)

            Divider()

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            macModeFooter(mode: mode)
        }
    }

    @ViewBuilder
    private func macModeFooter(mode: AppSheetMode) -> some View {
        HStack(spacing: DesignTokens.Spacing.small) {
            Spacer()
            switch mode {
            case .inspector(let dismissTitle, let onDismiss):
                Button(dismissTitle) {
                    if let onDismiss {
                        onDismiss()
                    } else {
                        dismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.cancelAction)

            case .form(let cancelTitle, let primaryTitle, let isPrimaryDisabled, let cancelAccessibilityID, let primaryAccessibilityID, let onCancel, let onPrimary):
                actionButton(
                    title: cancelTitle,
                    isDisabled: false,
                    accessibilityID: cancelAccessibilityID,
                    action: {
                        if let onCancel {
                            onCancel()
                        } else {
                            dismiss()
                        }
                    }
                )
                .buttonStyle(.bordered)
                .keyboardShortcut(.cancelAction)

                actionButton(
                    title: primaryTitle,
                    isDisabled: isPrimaryDisabled,
                    accessibilityID: primaryAccessibilityID,
                    action: onPrimary
                )
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, DesignTokens.Spacing.standardPadding)
        .padding(.vertical, DesignTokens.Spacing.medium)
    }

    // MARK: - iOS/iPadOS 标准 NavigationStack 骨架

    private func mobileStandardBody(mode: AppSheetMode) -> some View {
        NavigationStack {
            ZStack {
                theme.pageBackground().ignoresSafeArea()
                content
            }
            .navigationTitle(title)
            .appNavigationBarTitleDisplayMode(.inline)
            .toolbar {
                switch mode {
                case .inspector(let dismissTitle, let onDismiss):
                    ToolbarItem(placement: .primaryAction) {
                        headerActions
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(dismissTitle) {
                            if let onDismiss {
                                onDismiss()
                            } else {
                                dismiss()
                            }
                        }
                        .bold()
                    }

                case .form(let cancelTitle, let primaryTitle, let isPrimaryDisabled, let cancelAccessibilityID, let primaryAccessibilityID, let onCancel, let onPrimary):
                    ToolbarItem(placement: .cancellationAction) {
                        actionButton(
                            title: cancelTitle,
                            isDisabled: false,
                            accessibilityID: cancelAccessibilityID,
                            action: {
                                if let onCancel {
                                    onCancel()
                                } else {
                                    dismiss()
                                }
                            }
                        )
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        actionButton(
                            title: primaryTitle,
                            isDisabled: isPrimaryDisabled,
                            accessibilityID: primaryAccessibilityID,
                            action: onPrimary
                        )
                        .fontWeight(.semibold)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func actionButton(
        title: String,
        isDisabled: Bool,
        accessibilityID: String?,
        action: @escaping () -> Void
    ) -> some View {
        if let accessibilityID {
            Button(title, action: action)
                .disabled(isDisabled)
                .accessibilityIdentifier(accessibilityID)
        } else {
            Button(title, action: action)
                .disabled(isDisabled)
        }
    }

    // MARK: - 兼容存量自定义 Header/Footer 的过渡骨架

    private var legacyBody: some View {
        ZStack {
            if idiom != .mac {
                theme.pageBackground().ignoresSafeArea()
            }
            VStack(spacing: DesignTokens.Spacing.small) {
                HStack {
                    Text(title).font(.headline).foregroundStyle(.appText)
                    Spacer()
                    headerActions
                }
                .padding(DesignTokens.Spacing.standardPadding)
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
                footer
            }
        }
    }
}

extension AppSheetContainer where Footer == EmptyView {
    /// 语义化弹窗容器（带顶栏辅助操作）
    init(
        title: String,
        mode: AppSheetMode,
        @ViewBuilder content: () -> Content,
        @ViewBuilder headerActions: () -> HeaderActions
    ) {
        self.init(
            title: title,
            mode: mode,
            content: content(),
            headerActions: headerActions(),
            footer: EmptyView()
        )
    }
}

extension AppSheetContainer where HeaderActions == EmptyView, Footer == EmptyView {
    /// 语义化弹窗容器（标准无额外顶栏操作）
    init(
        title: String,
        mode: AppSheetMode,
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            title: title,
            mode: mode,
            content: content(),
            headerActions: EmptyView(),
            footer: EmptyView()
        )
    }
}
