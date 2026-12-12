//
//  AISettingsLauncher.swift
//  ZhiYu
//
//  系统层级：[Shared] 共享标准层
//  核心职责：统一 AI 设置入口的跨平台呈现策略（macOS 原生辅助窗口 / iOS 全屏 Sheet）。
//
import SwiftUI

/// 辅助窗口标识常量，避免窗口 ID 分散为裸字符串。
enum AuxiliaryWindowID {
    static let aiSettings = "ai-settings"
}

/// 呈现 AI 设置页。
/// macOS 的主覆盖层不挂载 `isShowingAISettingsSheet` 对应的 sheet，
/// 必须打开原生辅助窗口；iOS/watchOS 继续使用 Router 驱动的全屏 Sheet。
@MainActor
func presentAISettings(router: Router, idiom: InterfaceIdiom, openWindow: OpenWindowAction) {
    if idiom == .mac {
        openWindow(id: AuxiliaryWindowID.aiSettings)
    } else {
        router.presentGlobalOverlay(.aiSettings)
    }
}
