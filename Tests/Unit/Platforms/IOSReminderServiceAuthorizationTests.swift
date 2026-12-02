//
//  IOSReminderServiceAuthorizationTests.swift
//  ZhiYuTests
//
//  系统层级：[Platforms] 平台测试
//  核心职责：验证 iOSReminderService 权限校验、无可用日历时抛错及正常保存分支。
//

import XCTest
import Foundation
@testable import ZhiYuUnitTestHost

#if !os(watchOS)
import EventKit

@MainActor
final class IOSReminderServiceAuthorizationTests: XCTestCase {

    /// 验证权限未被授予时创建提醒抛出错误
    func testCreateReminder_unauthorizedAccess_throwsError() async throws {
        let service = iOSReminderService(
            requestAccess: { false },
            defaultCalendar: { nil },
            calendars: { _ in [] },
            save: { _, _ in }
        )

        do {
            try await service.createReminder(title: "Test", notes: "Notes")
            XCTFail("未授权时应抛错")
        } catch {
            let nsError = error as NSError
            XCTAssertEqual(nsError.code, PlatformConstants.Reminder.notFoundErrorCode, "未授权应抛错误")
        }
    }

    /// 验证无日历可用时抛错且包含正确 domain
    func testCreateReminder_noCalendarAvailable_throwsError() async {
        let service = iOSReminderService(
            requestAccess: { true },
            defaultCalendar: { nil },
            calendars: { _ in [] },
            save: { _, _ in }
        )

        do {
            try await service.createReminder(title: "Test", notes: "Notes")
            XCTFail("应抛出无日历可用错误")
        } catch {
            let nsError = error as NSError
            XCTAssertEqual(nsError.code, PlatformConstants.Reminder.notFoundErrorCode)
            XCTAssertEqual(nsError.domain, "ZhiYu.ReminderService")
        }
    }

    /// 验证存在默认日历时保存闭包被调用
    func testCreateReminder_withDefaultCalendar_invokesSave() async throws {
        let saveCalled = MutableBox(false)
        let service = iOSReminderService(
            requestAccess: { true },
            defaultCalendar: { EKCalendar(for: .reminder, eventStore: EKEventStore()) },
            calendars: { _ in [] },
            save: { _, _ in saveCalled.value = true }
        )

        try await service.createReminder(title: "Test", notes: "Notes")
        XCTAssertTrue(saveCalled.value, "save 应被调用")
    }

    // MARK: - 缺陷 #372 回归：标题/备注空白裁剪与取消任务不再写入系统提醒

    func testCreateReminder_trimsTitleAndNotesAndHonorsCancellation() async throws {
        let capturedTitle = MutableBox("")
        let capturedNotes = MutableBox("")
        let service = iOSReminderService(
            requestAccess: { true },
            defaultCalendar: { EKCalendar(for: .reminder, eventStore: EKEventStore()) },
            calendars: { _ in [] },
            save: { reminder, _ in
                capturedTitle.value = reminder.title ?? ""
                capturedNotes.value = reminder.notes ?? ""
            }
        )

        try await service.createReminder(title: "  复习图谱  \n", notes: "  重点章节  ")
        XCTAssertEqual(capturedTitle.value, "复习图谱")
        XCTAssertEqual(capturedNotes.value, "重点章节")

        let saveCalledAfterCancel = MutableBox(false)
        let cancelService = iOSReminderService(
            requestAccess: { true },
            defaultCalendar: { EKCalendar(for: .reminder, eventStore: EKEventStore()) },
            calendars: { _ in [] },
            save: { _, _ in saveCalledAfterCancel.value = true }
        )

        let task = Task {
            try await cancelService.createReminder(title: "Canceled", notes: "")
        }
        task.cancel()
        do {
            try await task.value
            XCTFail("已取消任务应抛出 CancellationError")
        } catch is CancellationError {
            XCTAssertFalse(saveCalledAfterCancel.value, "任务取消后严禁继续保存系统提醒")
        }
    }
}
#endif
