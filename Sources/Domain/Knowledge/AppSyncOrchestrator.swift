//
//  AppSyncOrchestrator.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/06/01.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1.5] 领域层
//  核心职责：知识管理协调层：同步编排、LWW 冲突解决、源数据管理。
//

import Foundation
import Combine

/// 智宇全局同步引擎调度器 (AppSyncOrchestrator)
/// 负责编排地云同步链路，集成底层驱动与冲突解决算法。
@MainActor
public final class AppSyncOrchestrator: CloudSyncOrchestrator {
    
    @Published public private(set) var syncStatus: CloudSyncStatus = .idle
    @Published public private(set) var lastSyncDate: Date?
    
    private let provider: any CloudStorageProvider
    private let resolver: any SyncConflictResolver
    
    public init(provider: any CloudStorageProvider, resolver: any SyncConflictResolver) {
        self.provider = provider
        self.resolver = resolver
    }
    
    /// 执行核心同步逻辑
    public func performSync(localPages: [KnowledgePage], localLogs: [LogEntry]) async throws -> (pages: [KnowledgePage], logs: [LogEntry]) {
        // 并发重入互斥守卫：同步进行中时拒绝重叠发起，避免双路拉取推送相互覆盖
        guard syncStatus != .syncing else {
            return (localPages, localLogs)
        }
        self.syncStatus = .syncing

        // 1. 检查可用性
        let isAvailable = await provider.checkAvailability()
        guard isAvailable else {
            self.syncStatus = .error(L10n.ICloud.Status.notAvailable)
            return (localPages, localLogs)
        }

        // 2. 拉取云端：拉取失败必须报错，严禁用本地覆盖云端；取消时恢复 .idle 状态
        let remote: CloudSnapshot
        do {
            try Task.checkCancellation()
            remote = try await provider.pull()
        } catch is CancellationError {
            self.syncStatus = .idle
            throw CancellationError()
        } catch {
            self.syncStatus = .error(error.localizedDescription)
            throw error
        }

        // 3. 冲突比对与合并
        let hasRemoteNewer = lastSyncDate.map { remote.lastModified > $0 } ?? true

        let finalPages: [KnowledgePage]
        let finalLogs: [LogEntry]

        if hasRemoteNewer {
            finalPages = resolver.mergePages(local: localPages, remote: remote.pages)
            finalLogs = resolver.mergeLogs(local: localLogs, remote: remote.logs)
        } else {
            finalPages = localPages
            finalLogs = localLogs
        }

        // 4. 推送黄金数据集（失败时更新 .error，取消时恢复 .idle，避免永久卡死在 .syncing）
        do {
            try Task.checkCancellation()
            try await provider.push(pages: finalPages, logs: finalLogs)
        } catch is CancellationError {
            self.syncStatus = .idle
            throw CancellationError()
        } catch let pushError {
            self.syncStatus = .error(pushError.localizedDescription)
            throw pushError
        }

        self.syncStatus = .synced
        self.lastSyncDate = Date()

        return (finalPages, finalLogs)
    }
}
