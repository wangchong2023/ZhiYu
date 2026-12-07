//
//  LiveActivityIntents.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/12/07.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Platforms] Widget Extension
//  核心职责：提供灵动岛展开态交互控制 AppIntent（取消正在运行的 AI 后台任务）。
//

import Foundation
import AppIntents

#if os(iOS) && !targetEnvironment(macCatalyst)
/// 灵动岛展开态「取消任务」交互意图
struct CancelAIProcessingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = .init("cancel", table: "Common")
    static let isDiscoverable: Bool = false

    @Parameter(title: LocalizedStringResource("cancel", table: "Common"))
    var taskID: String

    init() {
        self.taskID = ""
    }

    init(taskID: String) {
        self.taskID = taskID
    }

    func perform() async throws -> some IntentResult {
        guard !taskID.isEmpty else { return .result() }
        let defaults = UserDefaults(suiteName: WidgetSharedConstants.LiveActivity.appGroupSuite)
        defaults?.set(taskID, forKey: WidgetSharedConstants.LiveActivity.cancelTaskIDKey)

        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let name = CFNotificationName(WidgetSharedConstants.LiveActivity.cancelDarwinNotification as CFString)
        CFNotificationCenterPostNotification(center, name, nil, nil, true)
        return .result()
    }
}
#endif
