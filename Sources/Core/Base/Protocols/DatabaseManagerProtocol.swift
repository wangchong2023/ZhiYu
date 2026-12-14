//
//  DatabaseManagerProtocol.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L0] 底层基座层
//  核心职责：定义 DatabaseManager 模块的抽象契约接口。
//
import Foundation
import Dependencies
import UFPCore

/// 数据库热切换与连接生命周期隔离契约。
///
/// 遵循此协议的实例能够安全地调度并挂载不同的物理数据库，并提供物理释放通道连接、闭合文件锁的生命周期管理，
/// 从而确保多笔记本隔离切换时不发生 `SQLITE_BUSY` 死锁。
@MainActor
public protocol VaultDatabaseSwitcher: Sendable {
    /// 进行多数据库实例的安全切换与 WAL 锁重置。
    ///
    /// - Parameters:
    ///   - vaultID: 切换目标笔记本的唯一识别码 UUID。
    ///   - url: 目标笔记本数据库在沙盒中的物理绝对路径 URL。
    /// - Throws: SQLite 实例化失败或专属 Schema 迁移失败的异常。
    func switchDatabase(to vaultID: UUID, at url: URL) async throws
    
    /// 彻底断开专属物理库写入池，清空文件锁。
    ///
    /// 此方法旨在同步释放专属物理库的所有活跃读取与写入句柄，强制关闭物理库的 WAL 缓存，
    /// 以允许对数据库文件进行离线备份、擦除或移动等操作。
    func releaseDatabaseConnection()

    /// 读取当前活跃 Vault 数据库的页面数量。
    func countPagesInCurrentVault() async throws -> Int

    /// 读取指定 URL 处数据库文件的页面数量。
    /// - Parameter url: 数据库文件路径
    func countPages(at url: URL) async throws -> Int

    /// 校验目标 SQLite 文件物理健康状态，若完好则在显式切换前补齐/更新完整性签名。
    /// - Parameter url: 目标数据库文件路径
    /// - Returns: 文件物理健康并完成重签返回 `true`，文件损坏或不可读返回 `false`
    func resignDatabaseIfHealthy(at url: URL) async -> Bool
}

public extension VaultDatabaseSwitcher {
    func resignDatabaseIfHealthy(at url: URL) async -> Bool { false }

    /// 安全切换至目标 Vault 数据库：当健康的历史库或旧容器/WAL 漂移库触发 403 签名校验阻断时，
    /// 先校验 SQLite 文件物理完好并自动补签，再重试一次切库；真正损坏的文件仍严格向上抛错。
    func switchDatabaseRecoveringLegacySignature(
        to vaultID: UUID,
        at url: URL,
        shouldRetryAfterResign: @MainActor () -> Bool = { true }
    ) async throws {
        do {
            try await switchDatabase(to: vaultID, at: url)
        } catch let error as NSError where error.code == SystemConstants.HTTPStatusCode.forbidden {
            guard shouldRetryAfterResign(),
                  await resignDatabaseIfHealthy(at: url),
                  shouldRetryAfterResign() else {
                throw error
            }
            try await switchDatabase(to: vaultID, at: url)
        }
    }
}

// MARK: - NoOp 实现

/// VaultDatabaseSwitcher 的空操作实现，用于测试环境安全降级
@MainActor
public final class NoOpVaultDatabaseSwitcher: VaultDatabaseSwitcher {
    public init() {}
    public func switchDatabase(to vaultID: UUID, at url: URL) async throws {}
    public func releaseDatabaseConnection() {}
    public func countPagesInCurrentVault() async throws -> Int { 0 }
    public func countPages(at url: URL) async throws -> Int { 0 }
    public func resignDatabaseIfHealthy(at url: URL) async -> Bool { false }
}

// MARK: - DependencyKey 注册

/// VaultDatabaseSwitcher 的 DependencyKey（P7 迁移：过渡期 liveValue 从 ServiceContainer 解析）
public enum VaultDatabaseSwitcherKey: DependencyKey {
    public nonisolated static var liveValue: any VaultDatabaseSwitcher {
        runOnMainSync {
            ServiceContainer.shared.resolve((any VaultDatabaseSwitcher).self)
        }
    }
    public nonisolated static var testValue: any VaultDatabaseSwitcher {
        runOnMainSync {
            ServiceContainer.shared.resolveOptional((any VaultDatabaseSwitcher).self) ?? NoOpVaultDatabaseSwitcher()
        }
    }
    public nonisolated static var previewValue: any VaultDatabaseSwitcher {
        runOnMainSync { NoOpVaultDatabaseSwitcher() }
    }
}

extension DependencyValues {
    /// 数据库热切换器依赖
    public var vaultDatabaseSwitcher: any VaultDatabaseSwitcher {
        get { self[VaultDatabaseSwitcherKey.self] }
        set { self[VaultDatabaseSwitcherKey.self] = newValue }
    }
}
