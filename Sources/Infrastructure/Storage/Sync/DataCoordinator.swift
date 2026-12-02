//
//  DataCoordinator.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1] 基础设施层
//  核心职责：负责 Data 业务流的导航路由与协作管理。
//
import Foundation
import Combine
import UFPCore
import Dependencies
import Observation

/// 数据协调器：编排存储变更与 AI 增强任务（如向量化）的联动。
/// @SRS-7.1: 关键路径编排与日志记录
/// @SRS-7.2: 性能指标监控起点
@MainActor
final class DataCoordinator {
    private enum SyncGenerationConstants {
        static let initialGeneration: UInt64 = 0
        static let generationStep: UInt64 = 1
    }

    @ObservationIgnored @Dependency(\.pageStore) private var sqliteStore: any AnyPageStore
    @ObservationIgnored @Dependency(\.embeddingProvider) private var embeddingProvider: any EmbeddingProvider
    @ObservationIgnored @Dependency(\.logger) private var logger: any LoggerProtocol
    
    /// 同步任务句柄
    private var syncTask: Task<Void, Never>?
    /// 同步代际令牌：切库或清库时递增，阻断在途旧库同步写入 Spotlight 索引
    private var syncGeneration: UInt64 = SyncGenerationConstants.initialGeneration
    private var cancellables = Set<AnyCancellable>()

    /// 当前是否存在未取消的活跃同步任务
    internal var hasActiveSyncTask: Bool {
        guard let task = syncTask else { return false }
        return !task.isCancelled
    }
    
    /// 构造函数：订阅切库与清库事件以及时取消在途同步，不在 init 直接触发 sync() 避免启动竞争
    init() {
        AppEventBus.shared.subscribeClearAllData { [weak self] in
            self?.cancelSync()
        }
        .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .vaultWillSwitch)
            .sink { [weak self] _ in
                self?.cancelSync()
            }
            .store(in: &cancellables)
    }

    /// 取消当前进行中的同步任务并递增代际令牌
    func cancelSync() {
        syncGeneration &+= SyncGenerationConstants.generationStep
        syncTask?.cancel()
        syncTask = nil
    }
    
    /// 执行数据同步编排
    /// 负责监控存储层的页面变化，并触发向量化同步任务 (@PR-02, @PR-05)
    func sync() {
        syncTask?.cancel()
        syncGeneration &+= SyncGenerationConstants.generationStep
        let capturedGeneration = syncGeneration
        syncTask = Task { [weak self] in
            guard let self = self else { return }
            defer {
                if self.syncGeneration == capturedGeneration {
                    self.syncTask = nil
                }
            }

            // Bug #140 修复：在每个 await 后检查取消与代际一致，避免切库/取消后仍执行副作用
            guard !Task.isCancelled, self.syncGeneration == capturedGeneration else { return }

            // 1. 监控存储层的页面变化
            // SQLiteStore 现在只负责通知数据已更新，由协调器决定后续动作
            logSyncEvent(details: StorageConstants.LogDetails.dataCoordinatorStart)

            // 2. 触发向量化同步 (@RR-01: 确保向量存储与主库最终一致性)
            let currentPages = await self.sqliteStore.pages
            guard !Task.isCancelled, self.syncGeneration == capturedGeneration else { return }
            await self.embeddingProvider.syncEmbeddings(pages: currentPages)

            // 3. 触发 Spotlight 索引同步
            guard !Task.isCancelled, self.syncGeneration == capturedGeneration else { return }
            SpotlightService.shared.indexPages(currentPages)

            logSyncEvent(details: StorageConstants.LogDetails.dataCoordinatorEnd)
        }
    }

    /// 记录同步事件日志（消除 start/end 两处 addLog 样板重复）。
    private func logSyncEvent(details: String) {
        logger.addLog(
            action: .sync,
            target: StorageConstants.LogTarget.dataCoordinator,
            details: details,
            module: StorageConstants.LogModule.core
        )
    }
}
