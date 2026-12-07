//
//  TaskCenterTests.swift
//  ZhiYuTests
//
//  Created by CodeFree on 2026/08/10.
//
//  系统层级：[L3] 测试层
//  核心职责：验证 TaskCenter 任务生命周期、状态流转、子日志、已读标记逻辑。
//

import Testing
import XCTest
import UFPCore
import ZhiYuDomain
@testable import ZhiYuUnitTestHost

@MainActor
final class TaskCenterTests: XCTestCase {
    private var center: TaskCenter!

    override func setUp() async throws {
        try await super.setUp()
        setupFullMockEnvironment()
        center = TaskCenter()
        center.reset()
    }

    override func tearDown() async throws {
        center.reset()
        center = nil
        DatabaseManager.shared.reset()
        ServiceContainer.shared.reset()
        try await super.tearDown()
    }

    // MARK: - 初始状态

    func testInitialTasksEmpty() {
        XCTAssertTrue(center.tasks.isEmpty)
    }

    func testInitialLatestStatusEmpty() {
        XCTAssertTrue(center.latestStatus.isEmpty)
    }

    func testInitialUnreadCountZero() {
        XCTAssertEqual(center.unreadCount, 0)
    }

    // MARK: - TaskType

    func testTaskTypeIconNonEmpty() {
        for type in TaskType.allCases {
            XCTAssertFalse(type.icon.isEmpty)
        }
    }

    func testTaskTypeDefaultColorNonEmpty() {
        for type in TaskType.allCases {
            XCTAssertFalse(type.defaultColor.isEmpty)
        }
    }

    func testTaskTypeLocalizedNameNonEmpty() {
        for type in TaskType.allCases {
            XCTAssertFalse(type.localizedName.isEmpty)
        }
    }

    // MARK: - addTask

    func testAddTaskInsertsAtFront() {
        let id1 = center.addTask(name: "任务1", target: "目标1")
        let id2 = center.addTask(name: "任务2", target: "目标2")

        XCTAssertEqual(center.tasks.count, 2)
        XCTAssertEqual(center.tasks.first?.id, id2)
        XCTAssertEqual(center.tasks.last?.id, id1)
    }

    func testAddTaskReturnsUniqueID() {
        let id1 = center.addTask(name: "任务1", target: "目标1")
        let id2 = center.addTask(name: "任务2", target: "目标2")

        XCTAssertNotEqual(id1, id2)
    }

    func testAddTaskSetsPendingStatus() {
        let id = center.addTask(name: "任务", target: "目标")

        XCTAssertEqual(center.tasks.first?.status, .pending)
        XCTAssertEqual(center.tasks.first?.id, id)
    }

    func testAddTaskUpdatesLatestStatus() {
        _ = center.addTask(name: "任务", target: "目标")

        XCTAssertFalse(center.latestStatus.isEmpty)
    }

    // MARK: - updateTask

    func testUpdateTaskToRunning() {
        let id = center.addTask(name: "任务", target: "目标")

        center.updateTask(id, status: .running(progress: 0.5, stage: .extraction))

        XCTAssertEqual(center.tasks.first?.status, .running(progress: 0.5, stage: .extraction))
    }

    func testUpdateTaskToCompleted() {
        let id = center.addTask(name: "任务", target: "目标")

        center.updateTask(id, status: .completed)

        XCTAssertEqual(center.tasks.first?.status, .completed)
    }

    func testUpdateTaskToFailed() {
        let id = center.addTask(name: "任务", target: "目标")

        center.updateTask(id, status: .failed(error: "测试错误"))

        XCTAssertEqual(center.tasks.first?.status, .failed(error: "测试错误"))
    }

    func testUpdateTaskWithAssociatedPageID() {
        let id = center.addTask(name: "任务", target: "目标")
        let pageID = UUID()

        center.updateTask(id, status: .completed, associatedPageID: pageID)

        XCTAssertEqual(center.tasks.first?.associatedPageID, pageID)
    }

    func testUpdateTaskNonExistentIDNoOp() {
        center.updateTask(UUID(), status: .completed)

        XCTAssertTrue(center.tasks.isEmpty)
    }

    // MARK: - completeTask / failTask

    func testCompleteTask() {
        let id = center.addTask(name: "任务", target: "目标")

        center.completeTask(id: id)

        XCTAssertEqual(center.tasks.first?.status, .completed)
    }

    func testFailTask() {
        let id = center.addTask(name: "任务", target: "目标")

        center.failTask(id: id, error: "失败")

        XCTAssertEqual(center.tasks.first?.status, .failed(error: "失败"))
    }

    // MARK: - addSubLog

    func testAddSubLogAppendsLog() {
        let id = center.addTask(name: "任务", target: "目标")

        center.addSubLog(id: id, log: "日志1")
        center.addSubLog(id: id, log: "日志2")

        XCTAssertEqual(center.tasks.first?.subLogs.count, 2)
        XCTAssertEqual(center.tasks.first?.subLogs, ["日志1", "日志2"])
    }

    func testAddSubLogUpdatesLatestStatus() {
        let id = center.addTask(name: "任务", target: "目标")

        center.addSubLog(id: id, log: "子状态")

        XCTAssertTrue(center.latestStatus.contains("子状态"))
    }

    func testAddSubLogNonExistentIDNoOp() {
        center.addSubLog(id: UUID(), log: "日志")

        XCTAssertTrue(center.tasks.isEmpty)
    }

    func testAddSubLogTrimsAtMaxCount() {
        let id = center.addTask(name: "任务", target: "目标")

        for i in 0..<60 {
            center.addSubLog(id: id, log: "日志\(i)")
        }

        XCTAssertEqual(center.tasks.first?.subLogs.count, 50)
    }

    // MARK: - addIngestSubLog

    func testAddIngestSubLogAppendsToIngestTask() {
        let id = center.addTask(type: .ingest, name: "导入", target: "文件")

        center.addIngestSubLog("导入中")

        XCTAssertEqual(center.tasks.first?.subLogs.count, 1)
        XCTAssertEqual(center.tasks.first?.subLogs.first, "导入中")
        _ = id
    }

    func testAddIngestSubLogNoIngestTaskNoOp() {
        _ = center.addTask(type: .ai, name: "AI", target: "目标")

        center.addIngestSubLog("导入中")

        XCTAssertEqual(center.tasks.first?.subLogs.count, 0)
    }

    // MARK: - markAsRead / markAllAsRead

    func testMarkAsRead() {
        let id = center.addTask(name: "任务", target: "目标")
        center.completeTask(id: id)

        center.markAsRead(id)

        // markAsRead 用 DispatchQueue.main.async，需等待
        let exp = expectation(description: "markAsRead")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            XCTAssertTrue(self.center.tasks.first?.isRead ?? false)
            exp.fulfill()
        }
        waitForExpectations(timeout: 1)
    }

    func testMarkAllAsRead() {
        let id1 = center.addTask(name: "任务1", target: "目标1")
        let id2 = center.addTask(name: "任务2", target: "目标2")
        center.completeTask(id: id1)
        center.failTask(id: id2, error: "err")

        center.markAllAsRead()

        XCTAssertTrue(center.tasks.allSatisfy { $0.isRead })
    }

    // MARK: - removeTask

    func testRemoveTask() {
        let id = center.addTask(name: "任务", target: "目标")

        center.removeTask(id)

        let exp = expectation(description: "removeTask")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            XCTAssertTrue(self.center.tasks.isEmpty)
            exp.fulfill()
        }
        waitForExpectations(timeout: 1)
    }

    // MARK: - unreadCount

    func testUnreadCountCountsCompletedAndFailed() {
        let id1 = center.addTask(name: "任务1", target: "目标1")
        let id2 = center.addTask(name: "任务2", target: "目标2")
        center.completeTask(id: id1)
        center.failTask(id: id2, error: "err")

        XCTAssertEqual(center.unreadCount, 2)
    }

    func testUnreadCountExcludesPendingAndRunning() {
        let id1 = center.addTask(name: "任务1", target: "目标1")
        let id2 = center.addTask(name: "任务2", target: "目标2")
        _ = id1
        center.updateTask(id2, status: .running(progress: 0.5, stage: .extraction))

        XCTAssertEqual(center.unreadCount, 0)
    }

    func testUnreadCountExcludesRead() {
        let id1 = center.addTask(name: "任务1", target: "目标1")
        center.completeTask(id: id1)
        center.markAllAsRead()

        XCTAssertEqual(center.unreadCount, 0)
    }

    // MARK: - metrics

    func testMetricsForType() {
        let id1 = center.addTask(type: .ingest, name: "导入1", target: "文件1")
        let id2 = center.addTask(type: .ingest, name: "导入2", target: "文件2")
        let id3 = center.addTask(type: .ai, name: "AI", target: "目标")
        center.completeTask(id: id1)
        center.failTask(id: id2, error: "err")
        _ = id3

        let metrics = center.metrics(for: .ingest)

        XCTAssertEqual(metrics.total, 2)
        XCTAssertEqual(metrics.completed, 1)
        XCTAssertEqual(metrics.failed, 1)
        XCTAssertEqual(metrics.running, 0)
    }

    func testMetricsForTypeNoTasks() {
        let metrics = center.metrics(for: .ai)

        XCTAssertEqual(metrics.total, 0)
        XCTAssertEqual(metrics.completed, 0)
        XCTAssertEqual(metrics.running, 0)
        XCTAssertEqual(metrics.failed, 0)
    }

    // MARK: - updateLatestStatus

    func testUpdateLatestStatusUpdatesText() {
        center.updateLatestStatus("新状态")

        XCTAssertEqual(center.latestStatus, "新状态")
    }

    // MARK: - reset

    func testResetClearsTasks() {
        _ = center.addTask(name: "任务", target: "目标")

        center.reset()

        XCTAssertTrue(center.tasks.isEmpty)
    }

    func testResetClearsLatestStatus() {
        center.latestStatus = "状态"

        center.reset()

        XCTAssertTrue(center.latestStatus.isEmpty)
    }

    // MARK: - 任务上限

    func testCompletedTaskTrimsAt20() {
        for i in 0..<25 {
            let id = center.addTask(name: "任务\(i)", target: "目标")
            center.completeTask(id: id)
        }

        XCTAssertLessThanOrEqual(center.tasks.count, 20)
    }

    // MARK: - runTrackedTask

    func testRunTrackedTaskSuccessAddsCompletedTask() async throws {
        let result = try await center.runTrackedTask(type: .ai, name: "综合", target: "页面") {
            "合成结果"
        }

        XCTAssertEqual(result, "合成结果")
        XCTAssertEqual(center.tasks.count, 1)
        XCTAssertEqual(center.tasks[0].status, .completed)
        XCTAssertEqual(center.tasks[0].name, "综合")
    }

    func testRunTrackedTaskSuccessPassesThroughGenericValue() async throws {
        let result: Int = try await center.runTrackedTask(type: .synthesis, name: "计数", target: "目标") {
            42
        }

        XCTAssertEqual(result, 42)
        XCTAssertEqual(center.tasks[0].status, .completed)
    }

    func testRunTrackedTaskFailureMarksFailedAndThrows() async {
        do {
            _ = try await center.runTrackedTask(type: .ai, name: "失败", target: "目标") {
                throw NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "操作失败"])
            }
            XCTFail("应抛出错误")
        } catch {
            XCTAssertEqual(center.tasks.count, 1)
            if case let .failed(error) = center.tasks[0].status {
                XCTAssertEqual(error, "操作失败")
            } else {
                XCTFail("任务应为 failed 状态")
            }
        }
    }

    // MARK: - 缺陷 #267 回归：addIngestSubLog 跳过已完结任务与 failed 终态容量裁剪

    func testAddIngestSubLogIgnoresCompletedOrFailedHistoryTasks() {
        let completedID = center.addTask(type: .ingest, name: "历史导入", target: "old.md")
        center.completeTask(id: completedID)

        center.addIngestSubLog("迟到的异步日志")

        let historyTask = center.tasks.first(where: { $0.id == completedID })
        XCTAssertTrue(historyTask?.subLogs.isEmpty ?? false, "已完结的历史 Ingest 任务不得被迟到日志污染")
    }

    func testFailedTerminalStatusTriggersExcessTaskTrimming() {
        let limit = FeatureConstants.TaskCenter.maxRetainedTasks
        var ids: [UUID] = []
        for idx in 0..<(limit + 5) {
            let task = GlobalTask(type: .ai, name: "运行任务\(idx)", target: "t", status: .running(progress: 0.5, stage: .extraction))
            center.tasks.append(task)
            ids.append(task.id)
        }
        // 运行中任务受保护，超过上限
        XCTAssertGreaterThan(center.tasks.count, limit)

        // 批量转为 .failed 终态后，必须触发裁剪回到上限以内
        for taskID in ids {
            center.failTask(id: taskID, error: "timeout")
        }
        XCTAssertLessThanOrEqual(center.tasks.count, limit, "批量失败终态必须触发 trimExcessTasks 防止任务列表无限堆积")
    }

    // MARK: - 灵动岛取消通知与生命周期阶段同步

    func testLiveActivityCancelNotificationCancelsMatchingTaskAndForwardsFailedPhase() async {
        let spy = SpyLiveActivityService()
        let observedCenter = TaskCenter(activityService: spy, resolveDefaultActivity: false)
        let taskID = observedCenter.addTask(type: .ai, name: "灵动岛测试任务", target: "目标页")
        observedCenter.updateTask(taskID, status: .running(progress: 0.4, stage: .extraction))

        NotificationCenter.default.post(name: .liveActivityCancelRequested, object: taskID)
        try? await Task.sleep(nanoseconds: 100_000_000)

        guard let updated = observedCenter.tasks.first(where: { $0.id == taskID }) else {
            XCTFail("任务应保留在任务列表中"); return
        }
        if case let .failed(error) = updated.status {
            XCTAssertEqual(error, L10n.Common.cancel)
        } else {
            XCTFail("收到灵动岛取消通知后任务应转为 failed 状态")
        }
        XCTAssertEqual(spy.endedActivities.last?.id, taskID)
        XCTAssertEqual(spy.endedActivities.last?.phase, .failed)
        XCTAssertEqual(spy.endedActivities.last?.finalMessage, L10n.Common.cancel)
        observedCenter.reset()
    }

    func testLiveActivityCancelNotificationIgnoresInvalidOrUnknownPayload() async {
        let spy = SpyLiveActivityService()
        let observedCenter = TaskCenter(activityService: spy, resolveDefaultActivity: false)
        let taskID = observedCenter.addTask(type: .ai, name: "运行任务", target: "目标")
        observedCenter.updateTask(taskID, status: .running(progress: 0.3, stage: .extraction))

        NotificationCenter.default.post(name: .liveActivityCancelRequested, object: "not-a-uuid")
        NotificationCenter.default.post(name: .liveActivityCancelRequested, object: UUID())
        try? await Task.sleep(nanoseconds: 100_000_000)

        if case .running = observedCenter.tasks.first?.status {
            XCTAssertTrue(spy.endedActivities.isEmpty, "无效或未知 taskID 的取消通知不得结束当前任务")
        } else {
            XCTFail("运行中的任务状态不应被无关取消通知改变")
        }
        observedCenter.reset()
    }

    func testCompleteAndFailTaskForwardCorrespondingActivityPhase() async {
        let spy = SpyLiveActivityService()
        let observedCenter = TaskCenter(activityService: spy, resolveDefaultActivity: false)

        let completeID = observedCenter.addTask(type: .ai, name: "完成任务", target: "页A")
        observedCenter.completeTask(id: completeID)
        let failID = observedCenter.addTask(type: .ingest, name: "失败任务", target: "页B")
        observedCenter.failTask(id: failID, error: "解析超时")

        try? await Task.sleep(nanoseconds: 100_000_000)

        let completedCall = spy.endedActivities.first(where: { $0.id == completeID })
        XCTAssertEqual(completedCall?.phase, .completed)
        XCTAssertFalse(completedCall?.finalMessage?.isEmpty ?? true)

        let failedCall = spy.endedActivities.first(where: { $0.id == failID })
        XCTAssertEqual(failedCall?.phase, .failed)
        XCTAssertEqual(failedCall?.finalMessage, "解析超时")
        observedCenter.reset()
    }
}

@MainActor
private final class SpyLiveActivityService: LiveActivityProtocol, @unchecked Sendable {
    struct EndedCall: Equatable {
        let id: UUID
        let phase: ActivityPhase?
        let finalMessage: String?
    }

    private(set) var endedActivities: [EndedCall] = []

    func startActivity(id: UUID, name: String, target: String) {}
    func startActivity(
        id: UUID,
        name: String,
        target: String,
        kind: ActivityKind,
        sourceCount: Int,
        currentFileName: String,
        estimatedSecondsRemaining: Int
    ) {}
    func updateProgress(id: UUID, progress: Double, message: String) async {}
    func updateProgress(
        id: UUID,
        progress: Double,
        message: String,
        sourceCount: Int,
        currentFileName: String,
        estimatedSecondsRemaining: Int
    ) async {}
    func endActivity(id: UUID) async {
        endedActivities.append(EndedCall(id: id, phase: nil, finalMessage: nil))
    }
    func endActivity(id: UUID, phase: ActivityPhase, finalMessage: String?) async {
        endedActivities.append(EndedCall(id: id, phase: phase, finalMessage: finalMessage))
    }
}
