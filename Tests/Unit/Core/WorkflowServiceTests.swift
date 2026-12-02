//
//  WorkflowServiceTests.swift
//  ZhiYu
//
//  系统层级：[L0] 测试层
//  核心职责：验证 WorkflowService Markdown 解析与同步逻辑（通过观察 ToastManager 副作用）。
//

import XCTest
import UFPCore
import Dependencies
import UFPDesignSystem
@testable import ZhiYuUnitTestHost

@MainActor
final class WorkflowServiceTests: XCTestCase {

    nonisolated(unsafe) var mockReminderService: MockReminderService!
    nonisolated(unsafe) var service: WorkflowService!
    @Dependency(\.toastService) var toastManager

    override func setUp() async throws {
        try await super.setUp()
        mockReminderService = MockReminderService()
        mockReminderService.requestAccessResult = true
        service = WorkflowService(reminderService: mockReminderService)
        // 注册 HapticFeedbackProtocol mock，避免 HapticFeedback.shared DI 崩溃
        ServiceContainer.shared.register(
            MockHapticFeedback() as any HapticFeedbackProtocol,
            for: (any HapticFeedbackProtocol).self
        )
        // 重置 Toast 状态
        await MainActor.run { toastManager.currentToast = nil }
    }

    override func tearDown() {
        service = nil
        mockReminderService = nil
        super.tearDown()
    }

    // MARK: - Markdown 任务标记解析

    /// 含未完成任务标记（- [ ]）的 Markdown 应被识别为任务
    func testSyncToRemindersWithUncompletedTasksCallsCreateReminder() async {
        let markdown = """
        # 测试页面
        - [ ] 待办事项 1
        - [ ] 待办事项 2
        """
        try? await service.syncToReminders(text: markdown, title: "测试页面")

        XCTAssertEqual(
            mockReminderService.createReminderCallCount,
            2,
            "应识别 2 个未完成任务并调用 createReminder 2 次"
        )
    }

    /// 含已完成任务标记（- [x]）的 Markdown 不应被同步（finding #8 已修复）
    func testSyncToRemindersWithCompletedTasksNotSynced() async {
        let markdown = """
        # 测试页面
        - [x] 已完成事项
        """
        try? await service.syncToReminders(text: markdown, title: "测试页面")

        XCTAssertEqual(
            mockReminderService.createReminderCallCount,
            0,
            "已完成任务（- [x]）不应被同步（finding #8 已修复）"
        )
    }

    /// 含 `- ` 前缀的无序列表应被识别为任务
    func testSyncToRemindersWithUnorderedListCallsCreateReminder() async {
        let markdown = """
        - 任务 1
        - 任务 2
        """
        try? await service.syncToReminders(text: markdown, title: "测试")

        XCTAssertEqual(mockReminderService.createReminderCallCount, 2)
    }

    /// 含 `* ` 前缀的无序列表应被识别为任务
    func testSyncToRemindersWithAsteriskUnorderedListCallsCreateReminder() async {
        let markdown = """
        * 任务 1
        * 任务 2
        """
        try? await service.syncToReminders(text: markdown, title: "测试")

        XCTAssertEqual(mockReminderService.createReminderCallCount, 2)
    }

    /// 含 `1. ` 前缀的有序列表应被识别为任务
    func testSyncToRemindersWithOrderedListCallsCreateReminder() async {
        let markdown = """
        1. 任务 1
        2. 任务 2
        """
        try? await service.syncToReminders(text: markdown, title: "测试")

        XCTAssertEqual(mockReminderService.createReminderCallCount, 2)
    }

    /// 无任务标记的 Markdown 不应调用 createReminder
    func testSyncToRemindersNoTaskMarkerNotCalled() async {
        let markdown = """
        # 普通页面
        这是一段普通文本。
        """
        try? await service.syncToReminders(text: markdown, title: "测试")

        XCTAssertEqual(mockReminderService.createReminderCallCount, 0)
    }

    /// 空字符串不应调用 createReminder
    func testSyncToRemindersEmptyStringNotCalled() async {
        try? await service.syncToReminders(text: "", title: "测试")
        XCTAssertEqual(mockReminderService.createReminderCallCount, 0)
    }

    // MARK: - Markdown 样式标记剔除

    /// 任务文本中的加粗标记应被剔除
    func testSyncToRemindersBoldMarkerStripped() async {
        let markdown = "- **重要任务**"
        try? await service.syncToReminders(text: markdown, title: "测试")

        XCTAssertEqual(mockReminderService.lastCreatedTitle, "重要任务")
    }

    /// 任务文本中的斜体标记应被剔除
    func testSyncToRemindersItalicMarkerStripped() async {
        let markdown = "- _强调任务_"
        try? await service.syncToReminders(text: markdown, title: "测试")

        XCTAssertEqual(mockReminderService.lastCreatedTitle, "强调任务")
    }

    /// 任务文本中的删除线标记应被剔除
    func testSyncToRemindersStrikethroughMarkerStripped() async {
        let markdown = "- ~~废弃任务~~"
        try? await service.syncToReminders(text: markdown, title: "测试")

        XCTAssertEqual(mockReminderService.lastCreatedTitle, "废弃任务")
    }

    /// 任务文本中的行内代码标记应被剔除
    func testSyncToRemindersInlineCodeMarkerStripped() async {
        let markdown = "- `代码任务`"
        try? await service.syncToReminders(text: markdown, title: "测试")

        XCTAssertEqual(mockReminderService.lastCreatedTitle, "代码任务")
    }

    // MARK: - 副作用：Toast 反馈

    /// 同步成功后应显示成功 Toast
    func testSyncToRemindersSuccessShowsSuccessToast() async {
        let markdown = "- [ ] 测试任务"
        try? await service.syncToReminders(text: markdown, title: "测试")

        XCTAssertNotNil(
            toastManager.currentToast,
            "同步后应显示 Toast"
        )
    }

    /// 权限拒绝时应显示错误 Toast 并抛出 accessDenied
    func testSyncToRemindersPermissionDeniedShowsErrorToast() async {
        mockReminderService.requestAccessResult = false
        let markdown = "- [ ] 测试任务"

        do {
            try await service.syncToReminders(text: markdown, title: "测试")
            XCTFail("应抛出 accessDenied")
        } catch {
            // 预期抛错
        }

        XCTAssertNotNil(
            toastManager.currentToast,
            "权限拒绝时应显示错误 Toast"
        )
        XCTAssertEqual(
            mockReminderService.createReminderCallCount,
            0,
            "权限拒绝时不应调用 createReminder"
        )
    }

    /// 无任务时应显示 info Toast（noTasksFoundMessage）
    func testSyncToRemindersNoTasksShowsInfoToast() async {
        let markdown = "普通文本，无任务"
        try? await service.syncToReminders(text: markdown, title: "测试")

        XCTAssertNotNil(
            toastManager.currentToast,
            "无任务时应显示 info Toast"
        )
    }

    /// createReminder 抛错时应显示错误 Toast 并重新抛出
    func testSyncToRemindersCreateReminderFailureShowsErrorToast() async {
        mockReminderService.createReminderShouldThrow = true
        let markdown = "- [ ] 测试任务"

        do {
            try await service.syncToReminders(text: markdown, title: "测试")
            XCTFail("应抛出错误")
        } catch {
            // 预期抛错
        }

        XCTAssertNotNil(
            toastManager.currentToast,
            "失败时应显示错误 Toast"
        )
    }

    // MARK: - 任务解析边界与取消回归 (#317)

    /// 分隔线、加粗标题、日期行和已完成任务不应被误识别为待办事项
    func testExtractActionItems_excludesDividersBoldHeadingsDatesAndCompletedTasks() {
        let markdown = """
        ---
        ***
        **加粗标题**
        2026.12.01 会议纪要
        * [x] 已完成星号任务
        - [X] 已完成短横线任务
        - [ ] 未完成短横线任务
        * [ ] 未完成星号任务
        - 普通无序列表项
        * 星号无序列表项
        1. **加粗**有序列表项
        """

        let items = WorkflowService.extractActionItems(from: markdown)

        XCTAssertEqual(
            items,
            [
                "未完成短横线任务",
                "未完成星号任务",
                "普通无序列表项",
                "星号无序列表项",
                "加粗有序列表项"
            ]
        )
    }

    /// 协作取消时应抛出 CancellationError 且不调用 createReminder，也不展示错误 Toast
    func testSyncToReminders_cancelledTaskThrowsCancellationWithoutErrorToast() async {
        let workflowService = service
        let task = Task { @MainActor in
            try await workflowService?.syncToReminders(text: "- [ ] 任务一", title: "取消测试")
        }
        task.cancel()

        do {
            try await task.value
            XCTFail("已取消的任务应抛出 CancellationError")
        } catch is CancellationError {
            // 预期抛出 CancellationError
        } catch {
            XCTFail("不应将取消包装为其他错误: \(error)")
        }

        XCTAssertEqual(mockReminderService.createReminderCallCount, 0, "取消后不应创建提醒事项")
        XCTAssertNil(toastManager.currentToast, "取消时应静默关闭 Toast 而非展示错误提示")
    }

    // MARK: - 单例一致性
}
