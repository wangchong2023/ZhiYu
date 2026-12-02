//
//  MacSingleInstanceGuard.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/11/30.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 应用层
//  核心职责：macOS 单实例运行兜底，直接以可执行文件方式重复启动时激活已有实例并退出。
//

import AppKit

@MainActor
enum MacSingleInstanceGuard {
    private static var hasChecked = false

    /// 每个进程仅检查一次；发现同 Bundle ID 的其它实例时激活它并退出当前进程。
    /// 常规 LaunchServices 启动由 Info.plist 的 LSMultipleInstancesProhibited 前置拦截，
    /// 此处覆盖直接执行二进制等绕过 LaunchServices 的场景。
    static func enforceOnce() {
        guard !hasChecked else { return }
        hasChecked = true
        guard let bundleID = Bundle.main.bundleIdentifier else { return }

        let currentPID = ProcessInfo.processInfo.processIdentifier
        let existing = NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleID)
            .first { $0.processIdentifier != currentPID }

        guard let existing else { return }
        existing.activate()
        exit(EXIT_SUCCESS)
    }
}
