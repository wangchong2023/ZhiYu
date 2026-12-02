//
//  FeatureGateManager.swift
//  ZhiYu
//
//  Created by Constantine on 2026/07/23.
//
//  系统层级：[L1.5] 领域层
//  核心职责：C 端集中式能力门禁与离线配额降级管理者，控制 Feature 门禁与离线 Quota。
//

import Foundation
import os
import ZhiYuDomain
import UFPCore
import Combine

/// C 端集中式能力门禁与配额管理者 (Domain Layer L1.5)
public final class FeatureGateManager: @unchecked Sendable {

    private static let defaultInstance = FeatureGateManager()

    /// 应用组装层可以注入独立的配额策略实例，默认策略始终禁用游客访问。
    public static var shared: FeatureGateManager {
        // inject_exempt: 应用级领域策略覆盖，未注入时使用严格默认实例
        ServiceContainer.shared.resolveOptional(FeatureGateManager.self) ?? defaultInstance
    }

    private let cacheKey = "zhiyu_cached_plan_quotas"
    private let userDefaults: UserDefaults
    private let lock = OSAllocatedUnfairLock()
    private var _activeQuotas: PlanQuotasVo?

    /// 当前已激活的配额能力订阅（受锁保护，确保多线程并发读写安全）
    public var activeQuotas: PlanQuotasVo? {
        lock.withLock { _activeQuotas }
    }

    /// 变化通知 Publisher
    public let quotasSubject = PassthroughSubject<PlanQuotasVo?, Never>()

    // MARK: - 生产环境游客模式红线 (Guest Mode Guard)

    /// 游客访问默认禁用，所有构建配置遵循同一权限规则
    private let allowsGuestAccess: Bool

    // MARK: - Initializer

    public init(userDefaults: UserDefaults = .standard, allowsGuestAccess: Bool = false) {
        self.allowsGuestAccess = allowsGuestAccess
        self.userDefaults = userDefaults
        // 冷启动时优先从本地持久化缓存恢复上次联网成功拉取的套餐 (Cache-First)
        self._activeQuotas = Self.loadCachedQuotas(from: userDefaults, cacheKey: cacheKey)
    }

    // MARK: - Quotas Sync & Update

    /// 联网同步成功后更新配额并刷入本地持久化缓存
    public func updateActiveQuotas(_ newQuotas: PlanQuotasVo) {
        lock.withLock {
            self._activeQuotas = newQuotas
            saveQuotasToCache(newQuotas)
        }
        quotasSubject.send(newQuotas)
    }

    /// 清空配额缓存 (如用户登出)
    public func clearQuotasCache() {
        lock.withLock {
            self._activeQuotas = nil
            userDefaults.removeObject(forKey: cacheKey)
        }
        quotasSubject.send(nil)
    }

    // MARK: - Offline Fallback Baseline Strategy

    /// C 端纯新机未联网/未登录时的 Free 基础保底策略 (Cold-Start Baseline)
    public static let offlineColdStartQuotas = PlanQuotasVo.createFreeDefault

    /// 获取当前生效的配额实体（优先使用本地已缓存套餐，若无缓存且允许游客模式则回退至 Free 基础保底）
    public var currentEffectiveQuotas: PlanQuotasVo? {
        if let cached = activeQuotas {
            return cached
        }
        // 正式环境禁用游客模式时，无登录缓存则返回 nil 拦截跳转登录页
        guard allowsGuestAccess else { return nil }
        return Self.offlineColdStartQuotas
    }

    // MARK: - Feature Gate Check APIs

    /// 检查某项布尔特权能力是否开启
    public func isFeatureEnabled(_ keyPath: KeyPath<PlanQuotasVo, Bool>) -> Bool {
        guard let quotas = currentEffectiveQuotas else { return false }
        return quotas[keyPath: keyPath]
    }

    /// 获取某项数字型配额限制 (-1 表示无限)
    public func getQuotaLimit(_ keyPath: KeyPath<PlanQuotasVo, Int>) -> Int {
        guard let quotas = currentEffectiveQuotas else { return 0 }
        return quotas[keyPath: keyPath]
    }

    /// 校验当前是否超出某项数字上限（对负使用量下限钳位为 0，杜绝负数绕过 limit == 0 门禁）
    public func isQuotaExceeded(_ keyPath: KeyPath<PlanQuotasVo, Int>, currentUsage: Int) -> Bool {
        let limit = getQuotaLimit(keyPath)
        if limit == -1 { return false } // -1 表示无限，绝不超限
        let normalizedUsage = max(0, currentUsage)
        return normalizedUsage >= limit
    }

    // MARK: - Private Persistence Helpers

    private static func loadCachedQuotas(from userDefaults: UserDefaults, cacheKey: String) -> PlanQuotasVo? {
        guard let data = userDefaults.data(forKey: cacheKey) else { return nil }
        do {
            let decoder = JSONDecoder()
            return try decoder.decode(PlanQuotasVo.self, from: data)
        } catch {
            // 清理损坏的缓存载荷，避免每次冷启动重复触发解码失败
            userDefaults.removeObject(forKey: cacheKey)
            return nil
        }
    }

    private func saveQuotasToCache(_ quotas: PlanQuotasVo) {
        do {
            let encoder = JSONEncoder()
            let data = try encoder.encode(quotas)
            userDefaults.set(data, forKey: cacheKey)
        } catch {
            // Log encoding failure
        }
    }
}
