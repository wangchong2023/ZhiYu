//
//  AppThemedForm.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/12/07.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 共享标准层
//  核心职责：主题化表单与分段容器（自动注入透明滚动背景、卡片行底色与统一标题前景色，避免深色模式灰底退化）。
//

import SwiftUI
import UFPDesignSystem

/// 主题化表单容器：统一收敛 `.appGroupedFormStyle()`、`.scrollContentBackground(.hidden)` 与 `.tint(Color.appAccent)`，
/// 配合 `AppFormSection` 使用，从 API 层面防止漏配深色主题背景。
public struct AppThemedForm<Content: View>: View {
    private let content: () -> Content

    /// 初始化主题化表单容器
    /// - Parameter content: 表单内容构建闭包
    public init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    public var body: some View {
        Form {
            content()
        }
        .tint(Color.appAccent)
        .appGroupedFormStyle()
        .scrollContentBackground(.hidden)
    }
}

/// 主题化表单分段容器：自动应用 `.appListRowBackground()` 与统一的 `.appSecondary` 页眉/页脚前景色。
public struct AppFormSection<Content: View, Header: View, Footer: View>: View {
    private let content: () -> Content
    private let header: (() -> Header)?
    private let footer: (() -> Footer)?

    /// 初始化带自定义页眉与页脚的主题化分段
    public init(
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder header: @escaping () -> Header,
        @ViewBuilder footer: @escaping () -> Footer
    ) {
        self.content = content
        self.header = header
        self.footer = footer
    }

    public var body: some View {
        Section {
            content()
        } header: {
            if let header {
                header().foregroundStyle(.appSecondary)
            }
        } footer: {
            if let footer {
                footer().foregroundStyle(.appSecondary)
            }
        }
        .appListRowBackground()
    }
}

public extension AppFormSection where Header == EmptyView, Footer == EmptyView {
    /// 初始化无页眉页脚的主题化分段
    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
        self.header = nil
        self.footer = nil
    }
}

public extension AppFormSection where Header == Text, Footer == EmptyView {
    /// 初始化带字符串标题的主题化分段
    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.content = content
        self.header = { Text(title) }
        self.footer = nil
    }
}

public extension AppFormSection where Footer == EmptyView {
    /// 初始化仅带自定义页眉的主题化分段
    init(
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder header: @escaping () -> Header
    ) {
        self.content = content
        self.header = header
        self.footer = nil
    }
}
