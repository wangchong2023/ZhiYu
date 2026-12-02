//
//  PaymentRetryQueue.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/10/10.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层 - Auth 子域
//  核心职责：支付凭证验证失败后的离线重试队列。
//    - 验证失败时不 finish StoreKit 交易（交易由 StoreKit 在下次启动重新推送），
//      本队列在此基础上提供指数退避的主动重试，缩短用户到账等待时间。
//    - 队列编码为 JSON 持久化到 UserDefaults，App 重启后自动恢复并继续重试。
//    - 重试走通用支付验证接口，携带当前 accessToken（requiresAuth: true）。
//

import Foundation
import UFPCore
import Dependencies

/// 支付凭证验证失败重试队列
///
/// - 指数退避：30s / 60s / 120s / 300s / 900s，最多重试 5 次
/// - 幂等去重：以 `transactionId` 为队列 key，同一交易重复入队不会产生重复项
/// - 持久化：队列编码为 JSON 存入 UserDefaults，App 重启后调用 `start()` 恢复重试
/// - 线程安全：actor 隔离所有状态与调度
actor PaymentRetryQueue {

    /// 全局单例
    static let shared = PaymentRetryQueue()

    // MARK: - 常量

    /// 指数退避时间（秒）：第 n 次重试前的等待间隔
    private let backoffSeconds: [TimeInterval] = PaymentRetryQueue.BackoffIntervals.allCases.map(\.rawValue)
    /// 最大重试次数（达到后丢弃该交易）
    private let maxAttempts = PaymentRetryQueue.BackoffIntervals.allCases.count
    /// 支付渠道标识（对齐后端 PaymentStrategyFactory 路由）
    private let channel = "APPLE"
    /// 持久化存储 key（UserDefaults）
    private let storageKey = AppConstants.Keys.Storage.paymentRetryQueue

    // MARK: - 依赖

    /// 键值存储抽象（由 @Dependency(\.keyStore) 注入，支持可选安全降级）
    @Dependency(\.keyStore) private var keyStore: (any KeyStoreProtocol)?

    // MARK: - 状态

    /// 待重试的验证项（key: transactionId）
    private var pending: [String: PendingVerify] = [:]
    /// 当前正在运行的重试调度 Task
    private var scheduledTask: Task<Void, Never>?
    /// 调度代际令牌：防止取消/登出前的旧 Task 在网络挂起返回后误清新一轮调度
    private var scheduleGeneration: UInt64 = 0

    private init() {
        @Dependency(\.keyStore) var injectedKeyStore
        let store = injectedKeyStore ?? UserDefaultsKeyStore.shared
        pending = Self.loadPersisted(from: store, key: storageKey)
    }

    // MARK: - 对外接口

    /// 将一次失败的支付验证加入重试队列
    /// - Parameters:
    ///   - productId: App Store 商品 ID
    ///   - receiptData: StoreKit 返回的 Base64 编码收据
    ///   - transactionId: StoreKit 交易 ID（后端幂等去重）
    ///   - orderNo: 预建订单号（可选）
    func enqueue(productId: String, receiptData: String, transactionId: String, orderNo: String? = nil) {
        let trimmedTx = transactionId.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedProduct = productId.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedReceipt = receiptData.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTx.isEmpty, !trimmedProduct.isEmpty, !trimmedReceipt.isEmpty else {
            Logger.shared.warning("[PaymentRetryQueue] 拒绝入队空交易或空凭证记录")
            return
        }
        // 幂等合并：同一交易重复入队时保留已有退避进度，防止无限重置 attemptCount
        if let existing = pending[trimmedTx] {
            pending[trimmedTx] = PendingVerify(
                productId: trimmedProduct,
                receiptData: trimmedReceipt,
                transactionId: trimmedTx,
                orderNo: orderNo ?? existing.orderNo,
                attemptCount: existing.attemptCount,
                lastAttemptAt: existing.lastAttemptAt
            )
        } else {
            pending[trimmedTx] = PendingVerify(
                productId: trimmedProduct,
                receiptData: trimmedReceipt,
                transactionId: trimmedTx,
                orderNo: orderNo,
                attemptCount: 0,
                lastAttemptAt: nil
            )
        }
        persist()
        scheduleNextAttempt()
        Logger.shared.info("[PaymentRetryQueue] 支付验证失败已入队待重试 transactionId=\(trimmedTx)")
    }

    /// 启动重试调度（App 启动时调用，用于恢复上次未完成的重试）
    func start() {
        guard !pending.isEmpty else { return }
        scheduleNextAttempt()
    }

    // MARK: - 重试调度

    /// 为队列中最早的待重试项安排一次重试（幂等：已有调度在运行则跳过）
    private func scheduleNextAttempt() {
        guard scheduledTask == nil,
              let (transactionId, item) = oldestPending() else { return }

        scheduleGeneration &+= 1
        let generation = scheduleGeneration
        let delay = backoffDelay(for: item.attemptCount)
        scheduledTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                // 取消时仅在代际一致时清理 scheduledTask，防止误清新一轮调度
                await self?.clearScheduledTask(generation: generation, reschedule: false)
                return
            }
            await self?.performRetry(transactionId: transactionId, generation: generation)
            await self?.clearScheduledTask(generation: generation, reschedule: true)
        }
    }

    /// 取出最早应重试（未达上限）的待重试项（同时间按 transactionId 字典序稳定排序）
    private func oldestPending() -> (String, PendingVerify)? {
        pending
            .filter { $0.value.attemptCount < maxAttempts }
            .min { lhs, rhs in
                let lhsTime = lhs.value.lastAttemptAt ?? .distantPast
                let rhsTime = rhs.value.lastAttemptAt ?? .distantPast
                if lhsTime != rhsTime {
                    return lhsTime < rhsTime
                }
                return lhs.key < rhs.key
            }
    }

    internal func backoffDelay(for attemptCount: Int) -> TimeInterval {
        guard !backoffSeconds.isEmpty else { return 0 }
        let index = max(0, min(attemptCount, backoffSeconds.count - 1))
        return backoffSeconds[index]
    }

    /// 当前待重试条目数量
    internal var pendingCount: Int { pending.count }

    /// 查询指定交易当前已记录的退避重试次数（供测试与诊断）
    internal func attemptCount(for transactionId: String) -> Int? {
        pending[transactionId]?.attemptCount
    }

    /// 取消当前调度并清空全部待重试队列（用于登出或重置支付状态）
    func cancelAllPending() {
        scheduleGeneration &+= 1
        scheduledTask?.cancel()
        scheduledTask = nil
        pending.removeAll()
        persist()
    }

    // MARK: - 重试执行

    /// 对指定交易执行一次后端验证；成功移除队列，失败则按退避调度下一次重试
    private func performRetry(transactionId: String, generation: UInt64) async {
        guard generation == scheduleGeneration,
              var item = pending[transactionId] else { return }

        item.attemptCount += 1
        item.lastAttemptAt = Date()
        pending[transactionId] = item
        persist()

        do {
            let _: VerifyResponse = try await NetworkClient.shared.request(
                path: APIPaths.subscriptionVerifyPath,
                method: SystemConstants.HTTPMethod.post,
                body: VerifyBody(
                    channel: channel,
                    productId: item.productId,
                    receiptData: item.receiptData,
                    transactionId: transactionId,
                    orderNo: item.orderNo
                ),
                requiresAuth: true
            )
            guard generation == scheduleGeneration, pending[transactionId] != nil else { return }
            pending.removeValue(forKey: transactionId)
            persist()
            Logger.shared.info("[PaymentRetryQueue] 支付验证重试成功 transactionId=\(transactionId)")
        } catch {
            guard generation == scheduleGeneration, pending[transactionId] != nil else { return }
            if item.attemptCount >= maxAttempts {
                pending.removeValue(forKey: transactionId)
                persist()
                Logger.shared.error("[PaymentRetryQueue] 支付验证重试达到上限，放弃 transactionId=\(transactionId)")
            } else {
                Logger.shared.warning("[PaymentRetryQueue] 支付验证重试失败（第 \(item.attemptCount)/\(maxAttempts) 次），稍后继续重试")
            }
        }
    }

    /// 清空当前调度 Task，并在代际匹配且队列仍有待重试项时继续调度
    private func clearScheduledTask(generation: UInt64, reschedule: Bool = true) {
        guard generation == scheduleGeneration else { return }
        scheduledTask = nil
        if reschedule, pending.contains(where: { $0.value.attemptCount < maxAttempts }) {
            scheduleNextAttempt()
        }
    }

    // MARK: - 持久化

    private func persist() {
        do {
            let data = try JSONEncoder().encode(Array(pending.values))
            let store = keyStore ?? UserDefaultsKeyStore.shared
            store.set(data, forKey: storageKey)
        } catch {
            Logger.shared.error("[PaymentRetryQueue] 队列持久化失败", error: error)
        }
    }

    /// 解析持久化的待重试队列 JSON，过滤空白脏数据与已达上限条目，遇到重复 transactionId 安全合并（保留更高 attemptCount）
    internal static func decodePersistedItems(from data: Data) -> [String: PendingVerify] {
        let maxRetryCount = BackoffIntervals.allCases.count
        do {
            let items = try JSONDecoder().decode([PendingVerify].self, from: data)
            let validItems = items.filter { item in
                !item.transactionId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && !item.productId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && !item.receiptData.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && item.attemptCount < maxRetryCount
            }
            return Dictionary(
                validItems.map { ($0.transactionId, $0) },
                uniquingKeysWith: { existing, incoming in
                    existing.attemptCount >= incoming.attemptCount ? existing : incoming
                }
            )
        } catch {
            Logger.shared.error("[PaymentRetryQueue] 队列恢复失败", error: error)
            return [:]
        }
    }

    private static func loadPersisted(from store: any KeyStoreProtocol, key: String) -> [String: PendingVerify] {
        guard let data = store.data(forKey: key) else {
            return [:]
        }
        return decodePersistedItems(from: data)
    }

    // MARK: - 内部枚举

    /// 指数退避重试间隔（秒）
    private enum BackoffIntervals: TimeInterval, CaseIterable {
        case first = 30
        case second = 60
        case third = 120
        case fourth = 300
        case fifth = 900
    }

    // MARK: - 内部模型

    /// 一条待重试的验证项
    internal struct PendingVerify: Codable, Sendable {
        let productId: String
        let receiptData: String
        let transactionId: String
        let orderNo: String?
        var attemptCount: Int
        var lastAttemptAt: Date?
    }

    /// 通用支付凭证验证请求体（对齐后端 PaymentVerifyRequest）
    private struct VerifyBody: Codable, Sendable {
        let channel: String
        let productId: String
        let receiptData: String
        let transactionId: String
        let orderNo: String?
    }

    /// 通用支付凭证验证响应体（仅需校验成功与否，字段宽松）
    private struct VerifyResponse: Codable, Sendable {
        let orderNo: String?
        let status: String?
        let planKey: String?
    }
}
