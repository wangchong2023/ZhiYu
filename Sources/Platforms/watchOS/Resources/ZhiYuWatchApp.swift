//
//  ZhiYuWatchApp.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 平台适配层
//  核心职责：watchOS 平台实现：语音听写、健康数据同步、紧凑 UI。
//
import SwiftUI
import UFPCore

/// Apple Watch 应用程序入口
@main
struct AppWatchApp: App {
    /// 构造函数，在 watchOS App 启动时进行基础模块注册，保障系统 @Inject 的安全解析边界
    init() {
        WatchModuleRegistrar.register(in: ServiceContainer.shared) // inject_exempt: App 入口 DI 初始化
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                // 抬腕 3 秒高频动作优先：一键速记 → 每日闪念 → 语音简报 → 知识统计
                // 每个 Tab 独立 NavigationStack，避免单一栈包裹 TabView 时工具栏标题跨页串扰
                NavigationStack { WatchDictationView() }
                NavigationStack { WatchFlashView() }
                NavigationStack { WatchBriefingView() }
                NavigationStack { WatchKnowledgeStatsView() }
            }
            .tabViewStyle(.verticalPage)
        }
    }
}
