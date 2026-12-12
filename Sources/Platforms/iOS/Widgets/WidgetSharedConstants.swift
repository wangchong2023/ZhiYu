//
//  WidgetSharedConstants.swift
//  ZhiYu
//
//  Created by CodeFree on 2026/08/30.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Platforms] Widget Extension
//  核心职责：Widget Extension 与测试共享的常量集，消除魔鬼字符串/数字。
//           放在 Widgets 目录下，确保 ZhiYuWidgets target 和 ZhiYuTests 都能访问。
//

import Foundation
import SwiftUI

/// Widget Extension 与测试共享的常量集
enum WidgetSharedConstants {

    // MARK: - DeepLink URL
    /// Widget 深度链接 URL 常量
    enum DeepLink {
        static let voice: String = "zhiyu://voice"
        static let ocr: String = "zhiyu://ocr"
        static let search: String = "zhiyu://search"
        static let chat: String = "zhiyu://chat"
        static let create: String = "zhiyu://create"
        static let taskCenter: String = "zhiyu://task-center"
    }

    // MARK: - Live Activity 共享常量
    /// 灵动岛与主 App 跨进程协作常量
    enum LiveActivity {
        static let appGroupSuite: String = "group.top.izhiyu.app"
        static let cancelTaskIDKey: String = "live_activity_cancel_task_id"
        static let cancelDarwinNotification: String = "com.zhiyu.liveActivity.cancelTask"
        static let estimatedTaskDuration: TimeInterval = 3600
        static let percentScale: Double = 100
        static let minProgress: Double = 0
        static let maxProgress: Double = 1
        static let progressBarScale: CGFloat = 1.5
    }

    // MARK: - 颜色令牌 (Color Tokens)
    /// Widget Extension 专用颜色令牌（独立 target 无法访问主 App 的 Color.theme）
    enum Color {
        static let purple: SwiftUI.Color = .purple
        static let blue: SwiftUI.Color = .blue
        static let orange: SwiftUI.Color = .orange
        static let teal: SwiftUI.Color = .teal
        static let green: SwiftUI.Color = .green
        static let red: SwiftUI.Color = .red
        static let yellow: SwiftUI.Color = .yellow
        static let gray: SwiftUI.Color = .gray
        static let cyan: SwiftUI.Color = .cyan
        static let indigo: SwiftUI.Color = .indigo
        static let mint: SwiftUI.Color = .mint
        static let pink: SwiftUI.Color = .pink
        static let brown: SwiftUI.Color = .brown
    }

    // MARK: - SF Symbol 图标令牌 (Icon Tokens)
    /// Widget Extension 专用 SF Symbol 名称常量（独立 target 无法访问主 App 的 DesignSystem.Icons）
    enum Icon {
        static let brainProfile = "brain.head.profile"
        static let boltHorizontalFill = "bolt.horizontal.fill"
        static let sparkles = "sparkles"
        static let micFill = "mic.fill"
        static let docTextViewfinder = "doc.text.viewfinder"
        static let plusCircleFill = "plus.circle.fill"
        static let magnifyingglass = "magnifyingglass"
        static let doc = "doc.text"
        static let ocr = "doc.text.viewfinder"
        static let mic = "mic.fill"
        static let check = "checkmark.circle.fill"
        static let exclamation = "exclamationmark.triangle.fill"
        static let bolt = "bolt.fill"
    }
}
