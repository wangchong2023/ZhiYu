//
//  MacWindowConfigurator.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/11/30.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 应用层
//  核心职责：统一约束 macOS 窗口最小尺寸，并允许通过主题背景空白区域拖动窗口。
//

import SwiftUI
import AppKit

/// 将 NSWindow 级窗口能力（最小尺寸、可拖动）同步到 SwiftUI 场景。
struct MacWindowConfigurator: NSViewRepresentable {
    let minSize: CGSize

    func makeNSView(context: Context) -> ConfiguratorView {
        let view = ConfiguratorView(frame: .zero)
        view.minSize = minSize
        return view
    }

    func updateNSView(_ nsView: ConfiguratorView, context: Context) {
        nsView.minSize = minSize
        nsView.apply(to: nsView.window)
    }

    final class ConfiguratorView: NSView {
        var minSize: CGSize = .zero

        /// 配置视图只负责取得窗口引用，空白区域的鼠标事件交由窗口处理。
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply(to: window)
        }

        func apply(to window: NSWindow?) {
            guard let window else { return }
            window.minSize = minSize
            window.isMovable = true
            // 主题窗体大面积使用自绘渐变背景，允许从背景空白处直接拖动窗口，
            // 避免标题栏命中被工具栏/自绘内容遮挡时无法移动。
            window.isMovableByWindowBackground = true
        }
    }
}
