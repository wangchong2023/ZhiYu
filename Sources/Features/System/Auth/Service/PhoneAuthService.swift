//
//  PhoneAuthService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层
//  核心职责：手机号认证流程 — 密码登录 / 短信验证码发送 / 验证码注册登录。
//

import Foundation
import UFPCore

extension AuthService {

    // MARK: - 密码登录

    /// 统一密码登录操作
    /// - Parameters:
    ///   - identity: 用户标识（用户名/手机号）
    ///   - password: 密码
    /// - Returns: 是否登录成功
    @MainActor
    public func login(identity: String, password: String) async -> Bool {
        let trimmedIdentity = identity.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedIdentity.isEmpty else { return false }
        return await performPhoneLogin(
            request: LoginRequest.password(username: trimmedIdentity, password: password),
            identity: trimmedIdentity,
            errorTag: FeatureConstants.AuthErrorTag.passwordLoginFailed
        )
    }

    /// 执行手机登录网络请求，消除密码登录与短信登录的重复
    private func performPhoneLogin(request: LoginRequest, identity: String, errorTag: String) async -> Bool {
        guard !Task.isCancelled else { return false }
        do {
            let response: LoginResponse = try await NetworkClient.shared.request(
                path: APIPaths.phoneLoginPath,
                method: SystemConstants.HTTPMethod.post,
                body: request,
                requiresAuth: false
            )

            return await handleSuccessfulLogin(response: response, identity: identity)
        } catch is CancellationError {
            return false
        } catch {
            Logger.shared.error("[AuthService] \(errorTag)", error: error)
            return false
        }
    }

    // MARK: - 短信验证码

    /// 发送注册/登录验证码
    /// - Parameters:
    ///   - phone: 手机号
    ///   - scene: 场景标识（login / register）
    /// - Returns: 是否发送成功
    @MainActor
    public func sendSmsCode(phone: String, scene: String) async -> Bool {
        let trimmedPhone = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedScene = scene.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPhone.isEmpty, !trimmedScene.isEmpty, !Task.isCancelled else { return false }
        let req = SendSmsRequest(phone: trimmedPhone, scene: trimmedScene)
        do {
            let _: EmptyData = try await NetworkClient.shared.request(
                path: APIPaths.smsSendPath,
                method: SystemConstants.HTTPMethod.post,
                body: req,
                requiresAuth: false
            )
            return true
        } catch is CancellationError {
            return false
        } catch {
            Logger.shared.error("[AuthService] SMS send failed", error: error)
            return false
        }
    }

    // MARK: - 验证码注册/登录

    /// 手机号+验证码登录/注册操作
    /// - Parameters:
    ///   - phone: 手机号
    ///   - code: 短信验证码
    ///   - password: 密码（可选，注册时设置）
    /// - Returns: 是否成功
    @MainActor
    public func register(phone: String, code: String, password: String) async -> Bool {
        let trimmedPhone = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPhone.isEmpty, !trimmedCode.isEmpty else { return false }
        return await performPhoneLogin(
            request: LoginRequest.sms(phone: trimmedPhone, code: trimmedCode),
            identity: trimmedPhone,
            errorTag: FeatureConstants.AuthErrorTag.smsLoginRegisterFailed
        )
    }
}
