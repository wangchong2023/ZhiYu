//
//  TokenManager.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层
//  核心职责：Token 生命周期管理 — 自动登录恢复 / 登录态持久化 / 刷新 / 注销清理 / 用户资料同步。
//

import Foundation
import ZhiYuDomain
import UFPCore

extension AuthService {

    // MARK: - Int64 → UUID 规范化

    /// 将后端 Int64 类型的 userId 规范化为确定性 UUID
    /// 与 `User.init(from:)` 的解码逻辑保持一致，确保跨设备/跨登录用户身份稳定
    /// - Parameter userId: 后端返回的 Int64 用户 ID
    /// - Returns: 规范化后的 UUID（失败时回退随机 UUID）
    private static func normalizedUUID(from userId: Int64) -> UUID {
        User.deterministicUUID(from: userId)
    }

    // MARK: - 自动登录恢复

    /// 自动静默登录验证，利用 Keychain 本地缓存的 token 进行登录态恢复
    /// - Returns: 是否登录恢复成功
    public func tryAutoLogin() async -> Bool {
        // 1. 尝试从安全区 Keychain 提取现存的非空白 Token，防止空串/空白凭据误触发鉴权请求
        guard let token = try? KeychainService.shared.retrieve(key: AppConstants.Network.jwtTokenKey),
              !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }

        do {
            // 2. 发起 GET 请求拉取服务器上用户的最新 Profile 资料
            return try await fetchAndUpdateUserProfile(errorTag: FeatureConstants.AuthErrorTag.silentLoginProfileFetchFailed)
        } catch {
            Logger.shared.error("[AuthService] Silent login profile fetch failed", error: error)
            return false
        }
    }

    // MARK: - 登录成功处理

    /// 登录成功后统一处理：校验并存储非空白 Token → 拉取用户资料 → 更新本地状态
    /// - Parameters:
    ///   - response: 后端返回的登录响应（含 JWT）
    ///   - identity: 用户标识
    /// - Returns: 是否处理成功
    @MainActor
    internal func handleSuccessfulLogin(response: LoginResponse, identity: String) async -> Bool {
        // identity 参数保留供后续扩展（如多账号绑定日志），当前登录流程暂不直接使用
        _ = identity
        let trimmedAccessToken = response.accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAccessToken.isEmpty else {
            Logger.shared.error("[AuthService] Rejected blank accessToken in handleSuccessfulLogin")
            return false
        }
        do {
            // 写入本地安全区
            try KeychainService.shared.store(key: AppConstants.Network.jwtTokenKey, value: trimmedAccessToken)
            if let refresh = response.refreshToken?.trimmingCharacters(in: .whitespacesAndNewlines),
               !refresh.isEmpty {
                try KeychainService.shared.store(key: AppConstants.Network.refreshTokenKey, value: refresh)
            }
        } catch {
            Logger.shared.error("[AuthService] Token storage failed", error: error)
            return false
        }

        do {
            return try await fetchAndUpdateUserProfile(errorTag: FeatureConstants.AuthErrorTag.userProfileFetchFailed)
        } catch {
            Logger.shared.error("[AuthService] User profile fetch failed", error: error)
            return false
        }
    }

    /// 拉取用户 Profile 并更新本地状态，消除静默登录与登录成功处理的重复
    private func fetchAndUpdateUserProfile(errorTag _: String) async throws -> Bool {
        let response: UserProfileResponse = try await NetworkClient.shared.request(
            path: APIPaths.userProfilePath,
            method: AppConstants.Network.methodGET,
            requiresAuth: true
        )

        let user = User(
            id: Self.normalizedUUID(from: response.userId),
            name: response.nick,
            email: response.email ?? "",
            phone: response.mobile,
            avatarURL: response.avatar.flatMap { URL(string: $0) }
        )
        AuthSession.shared.update(user: user)
        saveState()
        return true
    }

    // MARK: - KeyStore

    // 键值存储抽象（extension 不支持 @Inject，使用 computed property 安全解析）
    // inject_exempt: DI 就绪性检查（Key 返回非可选，测试时未注册会崩溃，故保留 resolveOptional）
    private var keyStore: (any KeyStoreProtocol)? {
        ServiceContainer.shared.resolveOptional((any KeyStoreProtocol).self)
    }

    // MARK: - 状态持久化

    /// 将当前认证状态写入 KeyStore（供 App 启动恢复用）
    internal func saveState() {
        keyStore?.set(isAuthenticated, forKey: AppConstants.Keys.Storage.authIsAuthenticated)
        keyStore?.set(isGuest, forKey: AppConstants.Keys.Storage.authIsGuest)
    }

    // MARK: - 用户资料刷新

    /// 从后端拉取最新个人资料并更新本地 User 缓存
    /// 在登录成功或支付激活后调用，保证本地数据与后端同步
    public func refreshUserProfile() async throws {
        let profile: RefreshProfileResponse = try await NetworkClient.shared.request(
            path: APIPaths.userProfilePath,
            method: AppConstants.Network.methodGET,
            requiresAuth: true
        )
        let snapshot = await fetchSubscriptionSnapshot()
        guard let user = AuthSession.shared.currentUser else { return }
        applyProfile(profile, snapshot: snapshot, to: user)
    }

    /// 订阅快照：区分「请求成功」与「请求失败」，失败时不得覆盖已知权益
    private struct SubscriptionSnapshot {
        let succeeded: Bool
        let planKey: String
        let quotas: PlanQuotasVo?
        let features: [String]
    }

    private func fetchSubscriptionSnapshot() async -> SubscriptionSnapshot {
        do {
            let sub: RefreshSubscriptionResponse = try await NetworkClient.shared.request(
                path: APIPaths.subscriptionsMePath,
                method: AppConstants.Network.methodGET,
                requiresAuth: true
            )
            var quotas: PlanQuotasVo?
            if let quotasStr = sub.quotasJson {
                quotas = try? JSONDecoder().decode(PlanQuotasVo.self, from: Data(quotasStr.utf8))
            }
            var features: [String] = []
            if let featuresStr = sub.featuresJson,
               let decoded = try? JSONDecoder().decode([String].self, from: Data(featuresStr.utf8)) {
                features = decoded
            }
            return SubscriptionSnapshot(
                succeeded: true,
                planKey: sub.planKey ?? PlanKey.free,
                quotas: quotas,
                features: features
            )
        } catch {
            Logger.shared.warning("[AuthService] 获取当前订阅信息失败，保留既有权益: \(error)")
            return SubscriptionSnapshot(succeeded: false, planKey: PlanKey.free, quotas: nil, features: [])
        }
    }

    private func applyProfile(_ profile: RefreshProfileResponse, snapshot: SubscriptionSnapshot, to user: User) {
        let trimmedNick = profile.nick.trimmingCharacters(in: .whitespacesAndNewlines)
        let refreshedName = trimmedNick.isEmpty ? user.name : trimmedNick
        let refreshedEmail = profile.email.flatMap { $0.isEmpty ? nil : $0 } ?? user.email
        let refreshedPhone = profile.mobile.flatMap { $0.isEmpty ? nil : $0 } ?? user.phone
        let refreshedAvatarURL = profile.avatar.flatMap { $0.isEmpty ? nil : URL(string: $0) } ?? user.avatarURL

        if snapshot.succeeded {
            // 订阅成功：按后端返回更新套餐与配额；缺失配额时按 Free 兜底
            let quotasToUse = snapshot.quotas ?? PlanQuotasVo.createFreeDefault
            FeatureGateManager.shared.updateActiveQuotas(quotasToUse)
            AuthSession.shared.update(user: User(
                id: user.id,
                name: refreshedName,
                email: refreshedEmail,
                phone: refreshedPhone,
                avatarURL: refreshedAvatarURL,
                planKey: snapshot.planKey,
                maxVaults: quotasToUse.maxVaultsCount,
                maxPages: quotasToUse.maxKnowledgePages,
                maxPlugins: PlanTier.from(planKey: snapshot.planKey).defaultQuotas.maxPlugins,
                features: snapshot.features,
                gender: user.gender,
                birthday: user.birthday
            ))
        } else {
            // 订阅失败：仅刷新基础资料，保留既有套餐/配额/能力，避免瞬时故障导致 Pro 降级
            AuthSession.shared.update(user: User(
                id: user.id,
                name: refreshedName,
                email: refreshedEmail,
                phone: refreshedPhone,
                avatarURL: refreshedAvatarURL,
                planKey: user.planKey,
                maxVaults: user.maxVaults,
                maxPages: user.maxPages,
                maxPlugins: user.maxPlugins,
                features: user.features,
                gender: user.gender,
                birthday: user.birthday
            ))
        }
    }
}

// MARK: - 私有 DTO 结构体

/// 用户基本信息响应体
private struct RefreshProfileResponse: Codable {
    let userId: Int64
    let username: String
    let nick: String
    let avatar: String?
    let email: String?
    let mobile: String?
}

/// 用户订阅套餐信息响应体
private struct RefreshSubscriptionResponse: Codable {
    let planKey: String?
    let quotasJson: String?
    let featuresJson: String?
}
