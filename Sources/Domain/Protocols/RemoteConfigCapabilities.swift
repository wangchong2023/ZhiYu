//
//  RemoteConfigCapabilities.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/29.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1.5] 领域层 / 协议契约
//  核心职责：定义拉取远程大模型白名单 Manifest 与 Agent 智能技能配置的规范，遵循依赖倒置原则（DIP）。
//

import Foundation

/// 远程配置拉取协议能力契约
public protocol RemoteConfigCapabilities: Sendable {
    
    /// 异步拉取云端大模型兼容白名单列表
    /// - Returns: 大模型清单配置结构列表
    /// - Throws: 网络请求或 JSON 解码异常
    func fetchLLMManifests() async throws -> [LLMManifest]
    
    /// 异步拉取动态 Agent 智能技能（Prompt 模板及超参限制）集合
    /// - Returns: Agent 技能实体列表
    /// - Throws: 网络请求或 JSON 解码异常
    func fetchAgentSkills() async throws -> [AgentSkill]

    /// 异步拉取云端合规策略 Patch 包并验签合并（审计 P2-3 接线：云端策略热更新入口）。
    /// 实现必须完成 RSA 数字签名校验后才应用 Patch；签名非法或被篡改时静默失败不抛错。
    /// - Throws: 网络请求或解码异常（不含验签失败——验签失败返回 false 不抛错）
    func fetchAndApplyCompliancePatch() async throws -> Bool
}

// MARK: - NoOp 实现

/// RemoteConfigCapabilities 的空操作实现，用于测试环境安全降级
public final class NoOpRemoteConfig: RemoteConfigCapabilities, Sendable {
    public init() {}
    public func fetchLLMManifests() async throws -> [LLMManifest] { [] }
    public func fetchAgentSkills() async throws -> [AgentSkill] { [] }
    public func fetchAndApplyCompliancePatch() async throws -> Bool { false }
}

// MARK: - DependencyKey 注册

import Dependencies
import UFPCore

/// RemoteConfigCapabilities 的 DependencyKey（P7 迁移：过渡期 liveValue 从 ServiceContainer 解析）
public enum RemoteConfigKey: DependencyKey {
    public static var liveValue: any RemoteConfigCapabilities {
        ServiceContainer.shared.resolve((any RemoteConfigCapabilities).self)
    }
    public static var testValue: any RemoteConfigCapabilities {
        ServiceContainer.shared.resolveOptional((any RemoteConfigCapabilities).self) ?? NoOpRemoteConfig()
    }
    public static var previewValue: any RemoteConfigCapabilities { NoOpRemoteConfig() }
}

extension DependencyValues {
    /// 远程配置拉取依赖
    public var remoteConfig: any RemoteConfigCapabilities {
        get { self[RemoteConfigKey.self] }
        set { self[RemoteConfigKey.self] = newValue }
    }
}
