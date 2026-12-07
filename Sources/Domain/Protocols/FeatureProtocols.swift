//
//  FeatureProtocols.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1.5] 领域层
//  核心职责：领域层协议定义（Repository、Service、Strategy 等抽象）。
//
import Foundation
import Dependencies
import UFPCore

/// 身份认证服务协议
@MainActor
public protocol AuthServiceProtocol {
    /// 用户是否已通过身份验证
    var isAuthenticated: Bool { get }
    
    /// 是否以游客身份登录
    var isGuest: Bool { get }
    
    /// 当前登录的用户信息
    var currentUser: User? { get }
    
    /// 以游客身份继续
    func continueAsGuest()
    
    /// 登录
    /// - Parameters:
    ///   - identity: 账号/手机号
    ///   - password: 密码
    /// - Returns: 是否登录成功
    func login(identity: String, password: String) async -> Bool
    
    /// 注册
    /// - Parameters:
    ///   - phone: 手机号
    ///   - code: 验证码
    ///   - password: 密码
    /// - Returns: 是否注册成功
    func register(phone: String, code: String, password: String) async -> Bool
    
    /// 退出登录（发起异步登出，非阻塞）
    func logout()
    
    /// 退出登录（结构化并发异步版本：等待服务端吊销与本地令牌清理彻底完成）
    func performLogout() async
    
    /// 自动静默登录验证
    /// - Returns: 是否成功恢复会话
    func tryAutoLogin() async -> Bool
}

/// 笔记本/库管理服务协议
@MainActor
public protocol VaultServiceProtocol: Sendable {
    /// 所有可用的笔记本列表
    var vaults: [Vault] { get }
    
    /// 当前选中的笔记本 ID
    var selectedVaultID: UUID? { get }
    
    /// 当前活跃的笔记本
    var currentVault: Vault? { get }
    
    /// 切换/选择笔记本（异步等待数据库切换完成再返回）
    func selectVaultAndWait(_ vault: Vault) async throws

    /// 刷新指定笔记本的页面计数（从活跃数据库查询并写回全局元数据）
    func refreshPageCount(for vaultID: UUID) async

    /// 刷新全部笔记本的页面计数（直接读取各笔记本数据库文件）
    func refreshAllPageCounts() async

    /// 切换/选择笔记本（用于 UI 交互，异步执行）
    func selectVault(_ vault: Vault)
    
    /// 退出当前笔记本
    func exitVault()
    
    /// 创建新笔记本
    func createVault(name: String, icon: String?, description: String?)
    
    /// 更新笔记本信息
    func updateVault(id: UUID, name: String, icon: String?, description: String?)
    
    /// 重命名笔记本
    func renameVault(id: UUID, newName: String)
    
    /// 删除笔记本
    func deleteVault(id: UUID)
}

public extension VaultServiceProtocol {
    func refreshAllPageCounts() async {}
}

/// AI 知识综合服务协议
public protocol AISynthesisServiceProtocol: Sendable {
    /// 生成内容摘要
    func summarize(content: String) async throws -> String
    
    /// 生成思维导图 (Mermaid 格式)
    func generateMindMap(content: String) async throws -> String
    
    /// 生成启发式问题列表
    func generateInsightfulQuestions(pages: [KnowledgePage]) async throws -> [String]
    
    /// 根据对话上下文，预测用户可能还会问的 3 个问题
    /// - Parameters:
    ///   - history: 当前对话的历史记录
    ///   - pages: 相关知识库页面列表
    /// - Returns: 预测的 3 个问题字符串列表
    func predictFollowUpQuestions(history: [ChatMessage], pages: [KnowledgePage]) async throws -> [String]
}

/// 聊天服务协议
@MainActor
protocol ChatServiceProtocol: Sendable {
    /// 加载历史消息
    func loadHistory() -> [ChatMessage]
    
    /// 清除对话历史
    func clearHistory()
    
    /// 发起流式对话
    /// - Parameters:
    ///   - query: 用户提问
    ///   - pages: 相关上下文页面
    /// - Returns: 文本流
    func streamChat(query: String, pages: [KnowledgePage]) -> AsyncThrowingStream<String, Error>
    
    /// 保存助手消息
    func saveAssistantMessage(_ content: String)
    
    /// 保存用户消息
    func saveUserMessage(_ content: String)
}

// MARK: - DependencyKey 注册

/// VaultServiceProtocol 的 DependencyKey（P7 迁移：过渡期 liveValue 从 ServiceContainer 解析）
public enum VaultServiceKey: DependencyKey {
    nonisolated public static var liveValue: any VaultServiceProtocol {
        ServiceContainer.shared.resolve((any VaultServiceProtocol).self)
    }

    nonisolated public static var testValue: any VaultServiceProtocol {
        ServiceContainer.shared.resolveOptional((any VaultServiceProtocol).self)
            ?? runOnMainSync { NoOpVaultService() }
    }
    nonisolated public static var previewValue: any VaultServiceProtocol { testValue }
}

/// 无操作笔记本服务（测试/预览占位，DI 未就绪时降级）
@MainActor
public final class NoOpVaultService: VaultServiceProtocol {
    public var vaults: [Vault] { [] }
    public var selectedVaultID: UUID? { nil }
    public var currentVault: Vault? { nil }
    public init() {}
    public func selectVaultAndWait(_ vault: Vault) async throws {}
    public func refreshPageCount(for vaultID: UUID) async {}
    public func selectVault(_ vault: Vault) {}
    public func exitVault() {}
    public func createVault(name: String, icon: String?, description: String?) {}
    public func updateVault(id: UUID, name: String, icon: String?, description: String?) {}
    public func renameVault(id: UUID, newName: String) {}
    public func deleteVault(id: UUID) {}
}

extension DependencyValues {
    /// Vault 服务依赖
    nonisolated public var vaultService: any VaultServiceProtocol {
        get { self[VaultServiceKey.self] }
        set { self[VaultServiceKey.self] = newValue }
    }
}

/// AISynthesisServiceProtocol 的 DependencyKey
public enum AISynthesisServiceKey: DependencyKey {
    nonisolated public static var liveValue: any AISynthesisServiceProtocol {
        ServiceContainer.shared.resolve((any AISynthesisServiceProtocol).self)
    }
    nonisolated public static var testValue: any AISynthesisServiceProtocol {
        ServiceContainer.shared.resolveOptional((any AISynthesisServiceProtocol).self) ?? NoOpAISynthesisService()
    }
    nonisolated public static var previewValue: any AISynthesisServiceProtocol { NoOpAISynthesisService() }
}

/// 无操作 AI 知识综合服务（测试/预览占位，DI 未就绪时降级）
public final class NoOpAISynthesisService: AISynthesisServiceProtocol, Sendable {
    public init() {}
    public func summarize(content: String) async throws -> String { "" }
    public func generateMindMap(content: String) async throws -> String { "" }
    public func generateInsightfulQuestions(pages: [KnowledgePage]) async throws -> [String] { [] }
    public func predictFollowUpQuestions(history: [ChatMessage], pages: [KnowledgePage]) async throws -> [String] { [] }
}

extension DependencyValues {
    nonisolated public var aiSynthesisService: any AISynthesisServiceProtocol {
        get { self[AISynthesisServiceKey.self] }
        set { self[AISynthesisServiceKey.self] = newValue }
    }
}

/// ChatServiceProtocol 的 DependencyKey
enum ChatServiceKey: DependencyKey {
    nonisolated static var liveValue: any ChatServiceProtocol {
        ServiceContainer.shared.resolve((any ChatServiceProtocol).self)
    }

    nonisolated static var testValue: any ChatServiceProtocol {
        ServiceContainer.shared.resolveOptional((any ChatServiceProtocol).self)
            ?? runOnMainSync { NoOpChatService() }
    }
    nonisolated static var previewValue: any ChatServiceProtocol { testValue }
}

/// 无操作聊天服务（测试/预览占位，DI 未就绪时降级）
@MainActor
public final class NoOpChatService: ChatServiceProtocol {
    public init() {}
    public func loadHistory() -> [ChatMessage] { [] }
    public func clearHistory() {}
    public func streamChat(query: String, pages: [KnowledgePage]) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in continuation.finish() }
    }
    public func saveAssistantMessage(_ content: String) {}
    public func saveUserMessage(_ content: String) {}
}

extension DependencyValues {
    nonisolated var chatService: any ChatServiceProtocol {
        get { self[ChatServiceKey.self] }
        set { self[ChatServiceKey.self] = newValue }
    }
}

// MARK: - 笔记本配置与选择策略契约

/// 笔记本自动加载配置策略契约
public protocol VaultConfigurationProtocol: Sendable {
    /// 是否在启动时自动从存储加载笔记本数据
    var shouldAutoLoadOnStartup: Bool { get }
}

/// 生产环境默认笔记本配置策略
public struct DefaultVaultConfiguration: VaultConfigurationProtocol {
    public init() {}
    public var shouldAutoLoadOnStartup: Bool { true }
}

/// 笔记本自动选择策略契约
public protocol VaultSelectionPolicyProtocol: Sendable {
    /// 决策是否应当自动选择第一个笔记本
    var shouldAutoSelectFirstVault: Bool { get }
}

/// 生产环境默认笔记本选择策略
public struct DefaultVaultSelectionPolicy: VaultSelectionPolicyProtocol {
    public init() {}
    public var shouldAutoSelectFirstVault: Bool { false }
}

/// VaultSelectionPolicyProtocol 的 DependencyKey
public enum VaultSelectionPolicyKey: DependencyKey {
    public static var liveValue: any VaultSelectionPolicyProtocol {
        DefaultVaultSelectionPolicy()
    }
    public static var testValue: any VaultSelectionPolicyProtocol {
        DefaultVaultSelectionPolicy()
    }
    public static var previewValue: any VaultSelectionPolicyProtocol { testValue }
}

extension DependencyValues {
    /// 笔记本自动选择策略
    public var vaultSelectionPolicy: any VaultSelectionPolicyProtocol {
        get { self[VaultSelectionPolicyKey.self] }
        set { self[VaultSelectionPolicyKey.self] = newValue }
    }
}

// MARK: - 交互与布局决策策略契约

/// 笔记本标识交互策略契约
public protocol VaultBadgeInteractionPolicyProtocol: Sendable {
    /// 是否渲染为直通点击按钮（true：点击直接退出笔记本；false：点击展开上下文菜单）
    var isDirectButton: Bool { get }
}

/// 生产环境默认笔记本标识交互策略
/// iOS 使用原生 Menu 展开返回与切换笔记本列表，macOS 在 VaultBadge 中单独使用 popover 展示。
public struct DefaultVaultBadgeInteractionPolicy: VaultBadgeInteractionPolicyProtocol {
    public init() {}
    public var isDirectButton: Bool { false }
}

/// VaultBadgeInteractionPolicyProtocol 的 DependencyKey
public enum VaultBadgeInteractionPolicyKey: DependencyKey {
    public static var liveValue: any VaultBadgeInteractionPolicyProtocol {
        DefaultVaultBadgeInteractionPolicy()
    }
    public static var testValue: any VaultBadgeInteractionPolicyProtocol {
        DefaultVaultBadgeInteractionPolicy()
    }
    public static var previewValue: any VaultBadgeInteractionPolicyProtocol { testValue }
}

extension DependencyValues {
    /// 笔记本标识交互策略
    public var vaultBadgeInteractionPolicy: any VaultBadgeInteractionPolicyProtocol {
        get { self[VaultBadgeInteractionPolicyKey.self] }
        set { self[VaultBadgeInteractionPolicyKey.self] = newValue }
    }
}

/// 导航与布局渲染策略契约
public protocol NavigationLayoutPolicyProtocol: Sendable {
    /// 是否强制使用传统 TabView 布局
    var prefersLegacyTabView: Bool { get }
    /// 是否启用辅助退出入口
    var enablesAuxiliaryExitAccess: Bool { get }
}

/// 生产环境默认导航布局策略
public struct DefaultNavigationLayoutPolicy: NavigationLayoutPolicyProtocol {
    public init() {}
    public var prefersLegacyTabView: Bool { false }
    public var enablesAuxiliaryExitAccess: Bool { false }
}

/// NavigationLayoutPolicyProtocol 的 DependencyKey
public enum NavigationLayoutPolicyKey: DependencyKey {
    public static var liveValue: any NavigationLayoutPolicyProtocol {
        DefaultNavigationLayoutPolicy()
    }
    public static var testValue: any NavigationLayoutPolicyProtocol {
        DefaultNavigationLayoutPolicy()
    }
    public static var previewValue: any NavigationLayoutPolicyProtocol { testValue }
}

extension DependencyValues {
    /// 导航与布局渲染策略
    public var navigationLayoutPolicy: any NavigationLayoutPolicyProtocol {
        get { self[NavigationLayoutPolicyKey.self] }
        set { self[NavigationLayoutPolicyKey.self] = newValue }
    }
}

/// 自动登录尝试策略契约
public protocol AutoLoginPolicyProtocol: Sendable {
    /// 决策是否应当在启动挂载时尝试从本地恢复凭据登录
    var shouldAttemptAutoLogin: Bool { get }
}

/// 生产环境默认自动登录策略
public struct DefaultAutoLoginPolicy: AutoLoginPolicyProtocol {
    public init() {}
    public var shouldAttemptAutoLogin: Bool { true }
}

/// AutoLoginPolicyProtocol 的 DependencyKey
public enum AutoLoginPolicyKey: DependencyKey {
    public static var liveValue: any AutoLoginPolicyProtocol {
        DefaultAutoLoginPolicy()
    }
    public static var testValue: any AutoLoginPolicyProtocol {
        DefaultAutoLoginPolicy()
    }
    public static var previewValue: any AutoLoginPolicyProtocol { testValue }
}

extension DependencyValues {
    /// 自动登录尝试策略
    public var autoLoginPolicy: any AutoLoginPolicyProtocol {
        get { self[AutoLoginPolicyKey.self] }
        set { self[AutoLoginPolicyKey.self] = newValue }
    }
}

/// 笔记本冷启动引导内容播种策略契约
public protocol VaultSeedingPolicyProtocol: Sendable {
    /// 决策是否应当执行播种
    func shouldSeed(vaultID: UUID, hasSeededBefore: Bool) -> Bool
}

/// 生产环境默认笔记本播种策略
public struct DefaultVaultSeedingPolicy: VaultSeedingPolicyProtocol {
    public init() {}
    public func shouldSeed(vaultID: UUID, hasSeededBefore: Bool) -> Bool {
        !hasSeededBefore
    }
}

/// VaultSeedingPolicyProtocol 的 DependencyKey
public enum VaultSeedingPolicyKey: DependencyKey {
    public static var liveValue: any VaultSeedingPolicyProtocol {
        DefaultVaultSeedingPolicy()
    }
    public static var testValue: any VaultSeedingPolicyProtocol {
        DefaultVaultSeedingPolicy()
    }
    public static var previewValue: any VaultSeedingPolicyProtocol { testValue }
}

extension DependencyValues {
    /// 笔记本冷启动播种策略
    public var vaultSeedingPolicy: any VaultSeedingPolicyProtocol {
        get { self[VaultSeedingPolicyKey.self] }
        set { self[VaultSeedingPolicyKey.self] = newValue }
    }
}
