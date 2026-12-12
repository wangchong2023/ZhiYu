//
//  TaskCenter.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层
//  核心职责：任务中心：后台 AI 任务调度与进度追踪。
//
import Foundation
import ZhiYuDomain
import UFPCore
import Combine
import Dependencies

/// 全局任务管理中心
@MainActor
@Observable
public final class TaskCenter {
    /// 单个任务保留的最大子日志条数（超出后从头部丢弃）
    private static let maxSubLogCount: Int = 50

    public var tasks: [GlobalTask] = []
    public var latestStatus: String = ""
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()
    
    /// 注入实时活动能力，支持跨平台解耦
    @ObservationIgnored private var activityService: (any LiveActivityProtocol)?

    public init(activityService: (any LiveActivityProtocol)? = nil, resolveDefaultActivity: Bool = true) {
        if let activityService {
            self.activityService = activityService
        } else if resolveDefaultActivity {
            @Dependency(\.liveActivity) var resolvedActivity: (any LiveActivityProtocol)?
            self.activityService = resolvedActivity
        } else {
            self.activityService = nil
        }
        setupSubscriptions()
        TestStateResetRegistry.shared.register(self)
    }

    private func setupSubscriptions() {
        AppEventBus.shared.subscribeClearAllData { [weak self] in
            self?.reset()
        }.store(in: &cancellables)

        NotificationCenter.default.publisher(for: .vaultWillSwitch)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.reset()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .liveActivityCancelRequested)
            .receive(on: RunLoop.main)
            .sink { [weak self] notification in
                if let taskID = notification.object as? UUID {
                    self?.updateTask(taskID, status: .failed(error: L10n.Common.cancel))
                }
            }
            .store(in: &cancellables)
    }

    /// 更新LatestStatus
    /// - Parameter text: text
    public func updateLatestStatus(_ text: String) {
        self.latestStatus = text
        // 实时同步到当前"最活跃"的灵动岛（如果平台支持）
        if let firstRunningTask = tasks.first(where: { if case .running = $0.status { return true }; return false }) {
            Task {
                if case .running(let progress, _) = firstRunningTask.status {
                    await activityService?.updateProgress(id: firstRunningTask.id, progress: progress, message: text)
                } else {
                    await activityService?.updateProgress(id: firstRunningTask.id, progress: 0.5, message: text)
                }
            }
        }
    }

    public struct TaskMetrics {
        public let total: Int
        public let completed: Int
        public let running: Int
        public let failed: Int
    }

    /// metrics
    /// - Returns: 返回值
    public func metrics(for type: TaskType) -> TaskMetrics {
        let relevant = tasks.filter { $0.type == type }
        let completed = relevant.filter { $0.status == .completed }.count
        let running = relevant.filter {
            if case .running = $0.status { return true }; return false
        }.count
        let failed = relevant.filter {
            if case .failed = $0.status { return true }; return false
        }.count

        return TaskMetrics(total: relevant.count, completed: completed, running: running, failed: failed)
    }

    public var unreadCount: Int {
        tasks.filter { task in
            if task.isRead { return false }
            switch task.status {
            case .completed, .failed: return true
            default: return false
            }
        }.count
    }

    /// 添加Task
    /// - Parameter type: type
    /// - Parameter name: name
    /// - Parameter target: target
    /// - Returns: 唯一标识
    public func addTask(type: TaskType = .ai, name: String, target: String) -> UUID {
        let task = GlobalTask(type: type, name: name, target: target, status: .pending)
        self.tasks.insert(task, at: 0)
        // Bug #141 修复：addTask 时也做长度清理，避免运行中任务无限堆积
        trimExcessTasks()
        self.latestStatus = L10n.AI.Task.starting( name, target)

        activityService?.startActivity(id: task.id, name: name, target: target)

        return task.id
    }

    /// 以任务追踪方式执行一段异步操作，消除 addTask / completeTask / failTask 三段式样板。
    /// 内部自动 addTask + do/catch（成功 completeTask，失败 failTask 并重新抛出）。
    /// - Parameters:
    ///   - type: 任务类型
    ///   - name: 任务名称
    ///   - target: 目标对象
    ///   - operation: 被追踪的异步操作，可抛出
    /// - Returns: 操作结果
    /// - Throws: 操作抛出的错误（已同步 failTask）
    @discardableResult
    public func runTrackedTask<T>(
        type: TaskType = .ai,
        name: String,
        target: String,
        operation: () async throws -> T
    ) async throws -> T {
        let taskID = addTask(type: type, name: name, target: target)
        do {
            let result = try await operation()
            completeTask(id: taskID)
            return result
        } catch {
            failTask(id: taskID, error: error.localizedDescription)
            throw error
        }
    }

    /// 更新Task
    /// - Parameter id: id
    /// - Parameter status: status
    /// - Parameter associatedPageID: associatedPageID
    public func updateTask(_ id: UUID, status: TaskStatus, associatedPageID: UUID? = nil) {
        if let index = taskIndex(id) {
            self.tasks[index].status = status
            if let pageID = associatedPageID {
                self.tasks[index].associatedPageID = pageID
            }

            let task = self.tasks[index]
            switch status {
            case .running(let progress, _):
                self.latestStatus = L10n.AI.Task.running( task.name, task.target)
                Task {
                    await activityService?.updateProgress(id: task.id, progress: progress, message: self.latestStatus)
                }
            case .completed:
                finishTask(task: task, statusText: L10n.AI.Task.completed( task.name))
            case .failed:
                finishTask(task: task, statusText: L10n.AI.Task.failed( task.name))
            case .pending:
                break
            }

            switch status {
            case .completed, .failed:
                trimExcessTasks()
            case .pending, .running:
                break
            }
        }
    }

    /// 完成任务（更新状态文本、发送通知、按生命周期阶段结束实时活动）
    private func finishTask(task: GlobalTask, statusText: String) {
        self.latestStatus = statusText
        NotificationCenter.default.post(name: .taskCompleted, object: task)
        let phase: ActivityPhase
        let finalMessage: String?
        switch task.status {
        case .failed(let errorMsg):
            phase = .failed
            finalMessage = errorMsg
        case .completed, .pending, .running:
            phase = .completed
            finalMessage = statusText
        }
        Task {
            await activityService?.endActivity(id: task.id, phase: phase, finalMessage: finalMessage)
        }
    }

    /// 裁剪超出容量上限的历史任务，但始终保护正在运行中的任务不被丢弃。
    /// 裁剪策略：从末尾向前移除「非运行中」任务，直到总数不超过 maxRetainedTasks；
    /// 若剩余任务全部处于运行中状态则停止裁剪，避免误删活跃任务。
    private func trimExcessTasks() {
        while self.tasks.count > FeatureConstants.TaskCenter.maxRetainedTasks {
            guard let removableIndex = self.tasks.lastIndex(where: { !isRunningStatus($0.status) }) else {
                break
            }
            self.tasks.remove(at: removableIndex)
        }
    }

    /// 判断任务状态是否为运行中
    private func isRunningStatus(_ status: TaskStatus) -> Bool {
        if case .running = status { return true }
        return false
    }

    /// 按任务 ID 查找索引（消除多处重复的 firstIndex 查找）
    private func taskIndex(_ id: UUID) -> Int? {
        self.tasks.firstIndex(where: { $0.id == id })
    }

    /// completeTask
    /// - Parameter id: id
    /// - Parameter associatedPageID: associatedPageID
    public func completeTask(id: UUID, associatedPageID: UUID? = nil) {
        updateTask(id, status: .completed, associatedPageID: associatedPageID)
    }

    /// failTask
    /// - Parameter id: id
    /// - Parameter error: error
    public func failTask(id: UUID, error: String) {
        updateTask(id, status: .failed(error: error))
    }

    /// 向指定任务追加一条细粒度子状态日志
    /// - Parameter id: 任务ID
    /// - Parameter log: 详细状态描述文本
    public func addSubLog(id: UUID, log: String) {
        if let index = taskIndex(id) {
            self.tasks[index].subLogs.append(log)
            if self.tasks[index].subLogs.count > Self.maxSubLogCount {
                self.tasks[index].subLogs.removeFirst()
            }
            self.latestStatus = "\(self.tasks[index].name): \(log)"
        }
    }

    /// 判断任务是否仍处于活跃态（未终结）
    private func isActiveStatus(_ status: TaskStatus) -> Bool {
        switch status {
        case .pending, .running: return true
        case .completed, .failed: return false
        }
    }

    /// 向当前活跃的 Ingest 任务中快捷追加子状态日志（跳过已完结的历史任务防日志污染）
    /// - Parameter log: 状态描述文本
    public func addIngestSubLog(_ log: String) {
        if let task = self.tasks.first(where: { $0.type == .ingest && isActiveStatus($0.status) }) {
            self.addSubLog(id: task.id, log: log)
        }
    }

    /// markAsRead
    /// - Parameter id: id
    public func markAsRead(_ id: UUID) {
        if let index = taskIndex(id) {
            self.tasks[index].isRead = true
        }
    }

    /// markAllAsRead
    public func markAllAsRead() {
        for i in 0..<self.tasks.count {
            self.tasks[i].isRead = true
        }
    }

    /// 移除Task（若被移除任务仍处于活跃态，同步结束对应 LiveActivity 防止灵动岛僵尸残留）
    /// - Parameter id: id
    public func removeTask(_ id: UUID) {
        if let task = self.tasks.first(where: { $0.id == id }), isActiveStatus(task.status) {
            Task {
                await activityService?.endActivity(id: id)
            }
        }
        self.tasks.removeAll(where: { $0.id == id })
    }

    /// 重置（同步结束所有活跃 LiveActivity 防止切库/清数据后灵动岛残留）
    public func reset() {
        let activeIDs = self.tasks.filter { isActiveStatus($0.status) }.map(\.id)
        self.tasks.removeAll()
        self.latestStatus = ""
        if !activeIDs.isEmpty {
            Task {
                for id in activeIDs {
                    await activityService?.endActivity(id: id)
                }
            }
        }
    }
}

// MARK: - 测试隔离注册
extension TaskCenter: TestStateResettable {
    nonisolated public func resetStateForTesting() {
        runOnMainSync {
            reset()
        }
    }
}

// MARK: - TaskCenter DependencyKey

private enum TaskCenterKey: DependencyKey {
    nonisolated static var liveValue: TaskCenter {
        let activityService = ServiceContainer.shared.resolveOptional((any LiveActivityProtocol).self) // inject_exempt: DI 就绪性检查（Key 返回非可选，测试时未注册会崩溃，故保留 resolveOptional）
        return runOnMainSync {
            TaskCenter(activityService: activityService, resolveDefaultActivity: false)
        }
    }
    nonisolated static let testValue: TaskCenter = runOnMainSync {
        TaskCenter(activityService: nil, resolveDefaultActivity: false)
    }
    nonisolated static let previewValue: TaskCenter = runOnMainSync {
        TaskCenter(activityService: nil, resolveDefaultActivity: false)
    }
}

extension DependencyValues {
    /// 任务中心依赖（原 TaskCenter.shared）
    nonisolated public var taskCenter: TaskCenter {
        get { self[TaskCenterKey.self] }
        set { self[TaskCenterKey.self] = newValue }
    }
}

extension NSNotification.Name {
    static let taskCompleted = NSNotification.Name("app_task_completed")
}

// MARK: - TaskType 展示属性（依赖 UI / L10n，留在 App 层）

extension TaskType {
    /// SF Symbol 图标名
    var icon: String {
        switch self {
        case .ai: return "sparkles"
        case .ingest: return "tray.and.arrow.down"
        case .aiScan: return "bolt.shield.fill"
        case .healthCheck: return "stethoscope"
        case .synthesis: return "wand.and.stars"
        }
    }

    /// 主题色名称
    var defaultColor: String {
        switch self {
        case .ingest: return "blue"
        case .healthCheck: return "red"
        case .aiScan, .ai: return "orange"
        case .synthesis: return "purple"
        }
    }

    /// 本地化名称
    var localizedName: String {
        switch self {
        case .ai: return "AI"
        case .ingest: return L10n.AI.Task.typeIngest
        case .aiScan: return L10n.AI.Task.typeAIScan
        case .healthCheck: return L10n.AI.Task.typeHealthCheck
        case .synthesis: return L10n.AI.Task.typeSynthesis
        }
    }
}
