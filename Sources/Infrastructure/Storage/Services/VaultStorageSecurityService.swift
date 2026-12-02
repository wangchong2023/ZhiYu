//
//  VaultStorageSecurityService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1] 基础设施层
//  核心职责：实现 VaultStorageSecurity 模块的核心业务逻辑服务。
//
import Foundation
import UFPCore
import Dependencies
import LocalAuthentication
import Observation

@MainActor
@Observable
final class VaultStorageSecurityService {
    /// 当前笔记本是否处于锁定状态（UI 应据此显示遮罩或锁定视图）
    var isLocked = false

    /// 当前硬件环境是否支持并已配置生物识别（FaceID/TouchID）
    private var _biometricsAvailable: Bool?
    var biometricsAvailable: Bool {
        if let existing = _biometricsAvailable {
            return existing
        }
        checkBiometrics()
        return _biometricsAvailable ?? false
    }

    /// 注入的平台策略提供者（过渡期：每次从 ServiceContainer 解析，确保测试中重新注册生效）
    private var provider: any BiometricAuthProviderProtocol {
        ServiceContainer.shared.resolveOptional((any BiometricAuthProviderProtocol).self) ?? NoOpBiometricAuthProvider() // inject_exempt
    }

    /**
     * @description: 初始化安全服务
     * @return {*}
     */
    init() {
        // 不再在 init 中调用 checkBiometrics，推迟到首次使用时
    }

    private enum SecurityGenerationConstants {
        static let initialGeneration: UInt64 = 0
        static let generationStep: UInt64 = 1
    }

    /// 暂存当前的认证上下文，防止闭包回调前被释放导致闪退
    private var activeContext: LAContext?
    /// 锁状态代际令牌：每次 lock() 递增，阻断锁定前发起的异步 unlock() 返回后绕过安全锁定
    private var lockGeneration: UInt64 = SecurityGenerationConstants.initialGeneration

    /// 检查Biometrics
    func checkBiometrics() {
        let context = LAContext()
        _biometricsAvailable = provider.canEvaluatePolicy(context: context)
    }

    /// 异步触发生物识别解锁流程，成功后更新 isLocked 状态并返回结果（受 lockGeneration 守卫防止绕过中途 lock）
    /// - Returns: 是否解锁成功
    func unlock() async -> Bool {
        let capturedGeneration = lockGeneration
        let success = await authenticateWithBiometrics()
        guard success, !Task.isCancelled, lockGeneration == capturedGeneration else {
            if !success {
                HapticFeedback.shared.trigger(.error)
            }
            return false
        }
        self.isLocked = false
        HapticFeedback.shared.trigger(.unlock)
        return true
    }

    /// 认证WithBiometrics（并发重入时先失效前序 LAContext，且仅释放自身上下文）
    /// - Returns: 是否成功；无法评估认证策略时必须拒绝，禁止默认放行
    func authenticateWithBiometrics() async -> Bool {
        if let previous = self.activeContext {
            previous.invalidate()
            self.activeContext = nil
        }

        let context = LAContext()
        self.activeContext = context // 保持引用
        defer {
            if self.activeContext === context {
                self.activeContext = nil
            }
        }
        
        guard provider.canEvaluatePolicy(context: context) else {
            return false
        }

        return await provider.evaluatePolicy(context: context, reason: L10n.Common.Security.unlockReason)
    }

    /// 立即锁定笔记本，递增锁代际、失效进行中的生物识别上下文并触发震动反馈
    func lock() {
        lockGeneration &+= SecurityGenerationConstants.generationStep
        activeContext?.invalidate()
        activeContext = nil
        isLocked = true
        HapticFeedback.shared.trigger(.lock)
    }
}

// MARK: - DependencyKey 注册

/// VaultStorageSecurityService 的 DependencyKey（P7 迁移：过渡期 liveValue 从 ServiceContainer 解析）
enum VaultStorageSecurityServiceKey: DependencyKey {
    nonisolated static var liveValue: VaultStorageSecurityService {
        ServiceContainer.shared.resolve(VaultStorageSecurityService.self)
    }
    nonisolated static var testValue: VaultStorageSecurityService {
        ServiceContainer.shared.resolveOptional(VaultStorageSecurityService.self)
            ?? runOnMainSync { VaultStorageSecurityService() }
    }
    nonisolated static var previewValue: VaultStorageSecurityService { testValue }
}

extension DependencyValues {
    /// Vault 存储安全服务依赖
    var vaultStorageSecurityService: VaultStorageSecurityService {
        get { self[VaultStorageSecurityServiceKey.self] }
        set { self[VaultStorageSecurityServiceKey.self] = newValue }
    }
}
