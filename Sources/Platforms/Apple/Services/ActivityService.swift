//
//  ActivityService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 平台适配层
//  核心职责：实现 Activity 模块的核心业务逻辑服务。
//
import Foundation
#if os(iOS) && !targetEnvironment(macCatalyst)
@preconcurrency import ActivityKit
#endif

/// 灵动岛与实时活动管理服务 (iOS 专属)
/// 负责在 Dynamic Island 展示 AI 扫描、导出、同步等长时任务的进度。
@MainActor
final class ActivityService: LiveActivityProtocol {
    static let shared = ActivityService()

    private enum ActivityLimits {
        static let initialProgress: Double = 0.05
        static let minProgress: Double = 0.0
        static let maxProgress: Double = 1.0
        static let percentScale: Double = 100.0
        static let maxConcurrentActivities: Int = 5
        /// 完成/失败状态在灵动岛上保留展示的时长（秒）
        static let completionStaySeconds: TimeInterval = 6.0
        static let appGroupSuite: String = "group.top.izhiyu.app"
        static let cancelTaskIDKey: String = "live_activity_cancel_task_id"
        static let cancelDarwinNotification: String = "com.zhiyu.liveActivity.cancelTask"
    }

    /// 归一化实时活动进度值至 [0.0, 1.0]：拦截 NaN/Infinity 防止 Int(progress * 100) 触发 Swift 运行时崩溃
    internal static func sanitizedProgress(_ rawProgress: Double) -> Double {
        guard rawProgress.isFinite else { return ActivityLimits.minProgress }
        return min(max(rawProgress, ActivityLimits.minProgress), ActivityLimits.maxProgress)
    }

    /// 格式化安全百分比整数 [0, 100]
    internal static func sanitizedPercent(_ rawProgress: Double) -> Int {
        Int((sanitizedProgress(rawProgress) * ActivityLimits.percentScale).rounded())
    }

    #if os(iOS) && !targetEnvironment(macCatalyst)
    /// 任务 ID 与实时活动的映射表，支持多任务并发展示
    /// `Activity` 非 Sendable，但所有访问均在 `@MainActor` 上下文，由类级隔离保证线程安全。
    private var activeActivities: [UUID: Activity<AIProcessingAttributes>] = [:]
    /// 按启动先后顺序记录活动 ID，确保超出上限时严格淘汰最旧活动而非随机哈希项
    private var activityOrder: [UUID] = []
    /// 记录在异步启动完成前已被取消结束的 ID，防止延迟启动完成后残留幽灵灵动岛
    private var cancelledBeforeStartIDs: Set<UUID> = []
    #endif

    private init() {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let name = CFNotificationName(ActivityLimits.cancelDarwinNotification as CFString)
        CFNotificationCenterAddObserver(
            center,
            Unmanaged.passUnretained(self).toOpaque(),
            { _, _, _, _, _ in
                Task { @MainActor in
                    ActivityService.shared.forwardRemoteCancelIfNeeded()
                }
            },
            name.rawValue,
            nil,
            .deliverImmediately
        )
        #endif
    }

    private func forwardRemoteCancelIfNeeded() {
        let defaults = UserDefaults(suiteName: ActivityLimits.appGroupSuite)
        guard let rawID = defaults?.string(forKey: ActivityLimits.cancelTaskIDKey),
              let taskID = UUID(uuidString: rawID) else { return }
        defaults?.removeObject(forKey: ActivityLimits.cancelTaskIDKey)
        NotificationCenter.default.post(name: .liveActivityCancelRequested, object: taskID)
    }

    /// 遵从 LiveActivityProtocol 基础协议的启动接口
    func startActivity(id: UUID, name: String, target: String) {
        startActivity(
            id: id,
            name: name,
            target: target,
            kind: .synthesis,
            sourceCount: 0,
            currentFileName: "",
            estimatedSecondsRemaining: 0
        )
    }

    /// 启动实时活动
    func startActivity(
        id: UUID,
        name: String,
        target: String,
        kind: ActivityKind = .synthesis,
        sourceCount: Int = 0,
        currentFileName: String = "",
        estimatedSecondsRemaining: Int = 0
    ) {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        cancelledBeforeStartIDs.remove(id)
        
        Task { @MainActor in
            Logger.shared.debug("DynamicIsland_Preparing")
            
            let attributes = AIProcessingAttributes(taskName: name, startTime: Date(), taskID: id.uuidString)
            let contentState = AIProcessingAttributes.ContentState(
                progress: ActivityLimits.initialProgress,
                status: target,
                kind: kind,
                sourceCount: sourceCount,
                currentFileName: currentFileName,
                estimatedSecondsRemaining: estimatedSecondsRemaining
            )
            
            do {
                // 若同 ID 已有活动先关闭，防止覆写引用造成旧灵动岛泄漏
                if let existing = activeActivities.removeValue(forKey: id) {
                    activityOrder.removeAll { $0 == id }
                    await existing.end(nil, dismissalPolicy: .immediate)
                }

                while activeActivities.count >= ActivityLimits.maxConcurrentActivities,
                      let oldestID = activityOrder.first {
                    activityOrder.removeFirst()
                    if let oldest = activeActivities.removeValue(forKey: oldestID) {
                        await oldest.end(nil, dismissalPolicy: .immediate)
                    }
                }

                guard cancelledBeforeStartIDs.remove(id) == nil else { return }
                
                let activity = try Activity<AIProcessingAttributes>.request(
                    attributes: attributes,
                    content: ActivityContent(state: contentState, staleDate: nil)
                )
                activeActivities[id] = activity
                activityOrder.append(id)
                Logger.shared.debug("DynamicIsland_Started")
            } catch {
                Logger.shared.error("DynamicIsland_Failed")
            }
        }
        #endif
    }

    /// 遵从 LiveActivityProtocol 基础协议的更新进度接口
    func updateProgress(id: UUID, progress: Double, message: String) async {
        await updateProgress(
            id: id,
            progress: progress,
            message: message,
            sourceCount: 0,
            currentFileName: "",
            estimatedSecondsRemaining: 0
        )
    }

    /// 更新指定任务的实时进度
    func updateProgress(
        id: UUID,
        progress: Double,
        message: String,
        sourceCount: Int = 0,
        currentFileName: String = "",
        estimatedSecondsRemaining: Int = 0
    ) async {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        guard let activity = activeActivities[id] else { return }
        
        let safeProgress = Self.sanitizedProgress(progress)
        var currentState = activity.content.state
        currentState.progress = safeProgress
        currentState.status = message
        if sourceCount > 0 { currentState.sourceCount = sourceCount }
        if !currentFileName.isEmpty { currentState.currentFileName = currentFileName }
        if estimatedSecondsRemaining > 0 { currentState.estimatedSecondsRemaining = estimatedSecondsRemaining }

        let title = LocalizedStringResource(stringLiteral: "\(Self.sanitizedPercent(safeProgress))%")
        let body = LocalizedStringResource(stringLiteral: message)
        let alertConfiguration = AlertConfiguration(title: title, body: body, sound: .default)
        
        await activity.update(
            ActivityContent(state: currentState, staleDate: nil),
            alertConfiguration: alertConfiguration
        )
        #endif
    }

    /// 结束指定任务的实时活动（立即收起，适用于取消/清除）
    func endActivity(id: UUID) async {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        guard let activity = activeActivities.removeValue(forKey: id) else {
            cancelledBeforeStartIDs.insert(id)
            return
        }
        activityOrder.removeAll { $0 == id }
        
        Logger.shared.debug("DynamicIsland_Ending")
        
        let content = ActivityContent(state: activity.content.state, staleDate: nil)
        await activity.end(content, dismissalPolicy: .immediate)
        #endif
    }

    /// 按生命周期阶段结束实时活动（完成/失败时短暂停留结果摘要，再自动收起）
    func endActivity(id: UUID, phase: ActivityPhase, finalMessage: String?) async {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        guard let activity = activeActivities.removeValue(forKey: id) else {
            cancelledBeforeStartIDs.insert(id)
            return
        }
        activityOrder.removeAll { $0 == id }

        var finalState = activity.content.state
        finalState.phase = phase
        finalState.estimatedSecondsRemaining = 0
        if phase == .completed {
            finalState.progress = ActivityLimits.maxProgress
        }
        if let finalMessage, !finalMessage.isEmpty {
            finalState.status = finalMessage
            if phase == .failed {
                finalState.errorMessage = finalMessage
            }
        }

        let content = ActivityContent(state: finalState, staleDate: nil)
        let dismissalDate = Date().addingTimeInterval(ActivityLimits.completionStaySeconds)
        await activity.end(content, dismissalPolicy: .after(dismissalDate))
        #endif
    }
}
