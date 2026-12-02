//
//  iOSReminderService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 平台适配层
//  核心职责：实现 iOSReminder 模块的核心业务逻辑服务。
//
//  D-32 修复：引入闭包注入模式，使 EventKit 调用可被测试替换，
//  避免模拟器触发真实权限弹窗阻塞单元测试。
//

#if !os(watchOS)
import Foundation
@preconcurrency import EventKit

/// 线程安全包装器，用于在 @Sendable 闭包中持有非 Sendable 的 EKEventStore
private final class UnsafeBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

/// iOS/macOS 提醒事项服务实现
final class iOSReminderService: ReminderServiceProtocol, @unchecked Sendable {
    /// 统一构造"无可用提醒日历"错误，消除 createReminder 中两处重复的
    /// `NSError(domain:code:userInfo:)` 构造模式。
    private static func makeNoCalendarError() -> NSError {
        NSError(
            domain: PlatformConstants.Reminder.errorDomain,
            code: PlatformConstants.Reminder.notFoundErrorCode,
            userInfo: [NSLocalizedDescriptionKey: L10n.Reminder.noListAvailableMessage]
        )
    }

    private let eventStore: EKEventStore

    // MARK: - 可注入的 EventKit 调用闭包（测试替换点）

    /// 请求提醒事项访问权限的闭包（默认调用真实 EventKit）
    private let requestAccessHandler: @Sendable () async throws -> Bool

    /// 获取默认提醒日历的闭包（默认调用真实 EventKit）
    private let defaultCalendarHandler: @Sendable () -> EKCalendar?

    /// 获取所有提醒日历的闭包（默认调用真实 EventKit）
    private let calendarsHandler: @Sendable (EKEntityType) -> [EKCalendar]

    /// 保存提醒事项的闭包（默认调用真实 EventKit）
    private let saveHandler: @Sendable (EKReminder, Bool) throws -> Void

    // MARK: - 初始化

    /// 生产环境初始化（使用真实 EKEventStore）
    init() {
        let store = EKEventStore()
        self.eventStore = store
        let unsafeStore = UnsafeBox(store)
        self.requestAccessHandler = {
            if #available(iOS 17.0, macOS 14.0, *) {
                return try await unsafeStore.value.requestFullAccessToReminders()
            } else {
                return try await unsafeStore.value.requestAccess(to: .reminder)
            }
        }
        self.defaultCalendarHandler = { unsafeStore.value.defaultCalendarForNewReminders() }
        self.calendarsHandler = { unsafeStore.value.calendars(for: $0) }
        self.saveHandler = { reminder, commit in
            try unsafeStore.value.save(reminder, commit: commit)
        }
    }

    /// 测试环境初始化（注入自定义闭包，避免触发真实 EventKit 权限弹窗）
    init(
        requestAccess: @escaping @Sendable () async throws -> Bool,
        defaultCalendar: @escaping @Sendable () -> EKCalendar?,
        calendars: @escaping @Sendable (EKEntityType) -> [EKCalendar],
        save: @escaping @Sendable (EKReminder, Bool) throws -> Void
    ) {
        self.eventStore = EKEventStore()
        self.requestAccessHandler = requestAccess
        self.defaultCalendarHandler = defaultCalendar
        self.calendarsHandler = calendars
        self.saveHandler = save
    }

    // MARK: - ReminderServiceProtocol 实现

    /// 请求Access
    /// - Returns: 是否成功
    func requestAccess() async -> Bool {
        do {
            return try await requestAccessHandler()
        } catch {
            return false
        }
    }

    /// 创建Reminder
    /// - Parameter title: title
    /// - Parameter notes: notes
    func createReminder(title: String, notes: String) async throws {
        // Bug #49 修复：创建前检查权限，未授权时抛错
        let granted = try await requestAccessHandler()
        try Task.checkCancellation()
        guard granted else {
            throw Self.makeNoCalendarError()
        }

        let reminder = EKReminder(eventStore: eventStore)
        reminder.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        reminder.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)

        // 优先选择可写默认日历，否则从所有提醒日历中优先挑选可写日历，避免选中只读订阅列表导致保存失败
        let defaultCal = defaultCalendarHandler()
        let allCalendars = calendarsHandler(.reminder)
        if let defaultCal, defaultCal.allowsContentModifications {
            reminder.calendar = defaultCal
        } else if let writableCalendar = allCalendars.first(where: { $0.allowsContentModifications }) {
            reminder.calendar = writableCalendar
        } else if let fallbackCalendar = defaultCal ?? allCalendars.first {
            reminder.calendar = fallbackCalendar
        } else {
            // Bug #50 修复：魔鬼数字 404 抽取为常量
            throw Self.makeNoCalendarError()
        }

        try saveHandler(reminder, true)
    }
}
#endif
