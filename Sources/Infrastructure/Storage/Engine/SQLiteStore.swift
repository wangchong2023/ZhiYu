//
//  SQLiteStore.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1] 基础设施层
//  核心职责：持久化引擎：GRDB/SQLite 仓库、同步、加密、数据库管理。
//
import Foundation
import Combine
import UFPStorage
import UFPCore

/// 核心持久化存储引擎 (L1Actor)
/// 采用 actor 模式确保多端并发下的数据一致性，封装复杂的 SQL 事务。
public actor SQLiteStore: AnyPageStoreCapabilities {
    
    // ── 内存缓存 ──
    private var _pages: [KnowledgePage] = []
    
    // ── 物理写入器 ──
    private var dbWriter: any DatabaseWriter {
        get async throws {
            // 等待 notebook 切换完成（selectVault 异步 Task 可能尚未完成）
            // 使用 RetryTask.poll 固定间隔轮询，耗尽后抛 DatabaseError.notReady
            do {
                return try await RetryTask.poll(
                    maxAttempts: StorageConstants.WriterRetry.maxAttempts,
                    interval: StorageConstants.WriterRetry.intervalSeconds
                ) {
                    await DatabaseManager.shared.dbWriter
                }
            } catch {
                throw DatabaseError.notReady
            }
        }
    }
    
    // ── 仓库依赖 (DI) ──
    private let knowledgeRepository: any KnowledgeRepository
    private let vectorRepository: any VectorRepository
    private let governanceRepository: any RAGGovernanceRepository
    
    // ── 助手服务 ──
    public let embeddingProvider: any EmbeddingProvider

    // MARK: - 初始化
    
    public init(dbWriter: any DatabaseWriter) {
        let knowledgeRepo = KnowledgePageRepository(dbWriter: dbWriter)
        let vectorRepo = VectorDataRepository(dbWriter: dbWriter)
        let governanceRepo = RAGGovernanceSQLiteStore()
        
        self.knowledgeRepository = knowledgeRepo
        self.vectorRepository = vectorRepo
        self.governanceRepository = governanceRepo
        self.embeddingProvider = EmbeddingManager(repository: vectorRepo)

        // 初始同步
        Task {
            await reloadFromDisk()
        }

        // 审计 P1-4/P1-5 修复：订阅数据库切换/降级广播。
        // 1. `.databaseDidSwitch`：热切换成功后重载 `_pages` 内存镜像前必须先清空，
        //    否则 reloadFromDisk 的 `try?` 吞错语义会在读取失败时保留旧 Vault 页面
        //    （宁可短暂为空，不可跨 Vault 残留）；
        // 2. `.databaseSwitchDegraded`：切换失败降级到内存库时清空镜像，
        //    避免 UI 继续展示旧 Vault 数据而底层已是空内存库。
        startDatabaseSwitchObservers()
    }

    /// 订阅数据库热切换与降级广播（审计 P1-4/P1-5）。
    /// 使用 `notifications(named:)` AsyncSequence，与 EmbeddingManager 的
    /// Vault 隔离观察者模式保持一致；actor 生命周期内持续监听。
    private nonisolated func startDatabaseSwitchObservers() {
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .databaseDidSwitch) {
                guard let self else { break }
                // 先清空再重载：消除读取失败时旧 Vault 页面残留的竞态窗口
                await self.clearPagesCache()
                await self.reloadFromDisk()
            }
        }
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .databaseSwitchDegraded) {
                guard let self else { break }
                // 降级后底层为全新空内存库：清空镜像，防止旧 Vault 页面残留被检索/展示
                await self.clearPagesCache()
            }
        }
    }

    /// 清空页面内存镜像（降级场景专用；不触发磁盘重读，因底层已是空内存库）。
    private func clearPagesCache() {
        _pages = []
    }

    // MARK: - 基础访问 (AnyPageStoreCapabilities)
    
    public var pages: [KnowledgePage] { _pages }
    
    /// reloadFromDisk
    public func reloadFromDisk() async {
        _pages = (try? await knowledgeRepository.fetchAll()) ?? []
        await refreshDatabaseSignature()
    }

    /// 更新数据库文件签名（消除多处 if let url = dbURL 重复）。
    private func refreshDatabaseSignature() async {
        if let url = await DatabaseManager.shared.dbURL {
            await SecurityManager.shared.updateSignature(for: url)
        }
    }

    /// 全量获取页面列表
    public func fetchAllPages() async throws -> [KnowledgePage] {
        try await knowledgeRepository.fetchAll()
    }

    // MARK: - 页面操作

    /// 创建Page
    ///
    /// 审计 P0-1/P1-1 修复：
    /// 1. 支持调用方显式传入 `pageID`（RAG 摄入管道预生成的分块索引键必须贯穿到持久层）；
    /// 2. 返回 Upsert 后的真实页面对象——同名标题覆盖时仓储会复用既有行 id，
    ///    本地构造对象的 id 可能是未持久化的过期值。
    public func createPage(
        pageID: UUID? = nil,
        title: String,
        pageType: PageType,
        customIcon: String? = nil,
        content: String = "",
        tags: [String] = [],
        sourceURL: String? = nil,
        rawSnippet: String? = nil,
        fileSize: Int64? = nil,
        sourceType: String? = nil
    ) async throws -> KnowledgePage {
        let page = KnowledgePage(input: CreatePageInput(
            pageID: pageID,
            title: title, pageType: pageType, customIcon: customIcon, content: content,
            tags: tags, sourceURL: sourceURL, rawSnippet: rawSnippet,
            fileSize: fileSize, sourceType: sourceType))
        let savedID = try await knowledgeRepository.save(page)
        // 同名标题 Upsert 时仓储复用既有行 id：以真实 id 修正返回对象，
        // 避免调用方持有未持久化的过期 id 做后续 fetch/update/delete
        let persistedPage = savedID == page.id ? page : {
            var corrected = page
            corrected.id = savedID
            return corrected
        }()
        await reloadFromDisk()
        return persistedPage
    }
    
    /// 更新Page
    /// - Parameter page: page
    public func updatePage(_ page: KnowledgePage) async throws {
        try await knowledgeRepository.save(page)
        await reloadFromDisk()
    }
    
    /// 删除Page
    /// - Parameter page: page
    public func deletePage(_ page: KnowledgePage) async throws {
        try await knowledgeRepository.delete(id: page.id)
        await reloadFromDisk()
    }

    /// 同步RemotePage
    /// - Parameter page: page
    public func syncRemotePage(_ page: KnowledgePage) async {
        _ = try? await knowledgeRepository.save(page)
        await reloadFromDisk()
    }

    /// 重置Database
    public func resetDatabase() async throws {
        let writer = try await dbWriter
        // 核心步骤：直接使用绑定的局部 dbWriter 进行数据清空，不再强耦合 MainActor 全局单例
        try await writer.erase()
        _pages = []

        // 🚨 极其重要：因为 erase() 会把全部表及 grdb_migrations 抹除，
        // 必须立刻重新运行数据库迁移器来建立空表、触发器与 FTS 索引，从而保全数据库重置后的后续读写可用性。
        // 失败时数据库已处于「空壳」状态（无表、无迁移记录），后续任何读写都会崩溃，
        // 因此迁移失败必须向上抛出且绝不吞错——调用方（AppStore.resetDatabase）会将错误传递至
        // 系统重置入口，由用户重试；同时不刷新签名，保持 file_signatures 与残留文件状态一致。
        do {
            try await DatabaseManager.shared.migrate(writer)
        } catch {
            throw DatabaseError.resetMigrationFailed(underlying: String(describing: error))
        }

        await refreshDatabaseSignature()
    }

    // MARK: - 搜索与关联

    /// 搜索Pages
    /// - Parameter query: query
    /// - Returns: 列表
    public func searchPages(query: String) async -> [KnowledgePage] {
        return (try? await knowledgeRepository.search(query: query)) ?? []
    }

    /// 拉取BacklinksByID
    /// - Returns: 列表
    public func fetchBacklinksByID(for id: UUID) async -> [KnowledgePage] {
        let backlinkIDs = (try? await knowledgeRepository.fetchBacklinks(for: id)) ?? []
        return _pages.filter { backlinkIDs.contains($0.id) }
    }
    
    // MARK: - 标签管理
    
    /// 重命名Tag
    /// - Parameter oldTag: oldTag
    public func renameTag(_ oldTag: String, to newTag: String) async {
        _ = try? await knowledgeRepository.renameTag(old: oldTag, to: newTag)
        await reloadFromDisk()
    }
    
    /// 删除Tag
    /// - Parameter tag: tag
    public func deleteTag(_ tag: String) async {
        _ = try? await knowledgeRepository.deleteTag(tag)
        await reloadFromDisk()
    }
    
    // MARK: - 统计与系统

    /// 获取存储资源统计信息，级联累加多笔记本分库及全局配置库大小
    /// - Returns: 数据库总大小、日志总大小、导出文件总大小 (字节)
    public func getStorageStats() async -> StorageStats {
        // 直接 await @MainActor 属性，避免 MainActor.run 死锁
        let dbPath = await DatabaseManager.shared.dbURL?.path ?? ""
        let globalDBPath = await DatabaseManager.shared.globalDBURL?.path ?? ""
        
        var totalDbSize: Int64 = 0
        
        // 1. 累加当前活跃的专属笔记本数据库物理文件大小及其 WAL/SHM 缓存文件
        if !dbPath.isEmpty {
            totalDbSize += (try? FileManager.default.attributesOfItem(atPath: dbPath)[.size] as? Int64) ?? 0
            
            let walPath = dbPath + SystemConstants.FileExtension.walSuffix
            let shmPath = dbPath + SystemConstants.FileExtension.shmSuffix
            totalDbSize += (try? FileManager.default.attributesOfItem(atPath: walPath)[.size] as? Int64) ?? 0
            totalDbSize += (try? FileManager.default.attributesOfItem(atPath: shmPath)[.size] as? Int64) ?? 0
        }
        
        // 2. 累加全局主配置库大小及其 WAL/SHM 缓存文件
        if !globalDBPath.isEmpty {
            totalDbSize += (try? FileManager.default.attributesOfItem(atPath: globalDBPath)[.size] as? Int64) ?? 0
            
            let globalWalPath = globalDBPath + SystemConstants.FileExtension.walSuffix
            let globalShmPath = globalDBPath + SystemConstants.FileExtension.shmSuffix
            totalDbSize += (try? FileManager.default.attributesOfItem(atPath: globalWalPath)[.size] as? Int64) ?? 0
            totalDbSize += (try? FileManager.default.attributesOfItem(atPath: globalShmPath)[.size] as? Int64) ?? 0
        }
        
        // 3. 级联遍历扫描沙盒目录，累加其他非激活状态笔记本专属库大小
        let appSupport = ApplicationStorageLocation.applicationSupport
        let vaultsDir = appSupport.appendingPathComponent(AppConstants.Storage.vaultsDirectoryName)
        
        if let fileURLs = try? FileManager.default.contentsOfDirectory(at: vaultsDir, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) {
            for fileURL in fileURLs {
                let isSqlite = fileURL.pathExtension == StorageConstants.SQLiteExtension.sqlite3 || fileURL.pathExtension == StorageConstants.SQLiteExtension.sqlite
                let isCompanion = fileURL.path.hasSuffix(StorageConstants.SQLiteExtension.walSuffix) || fileURL.path.hasSuffix(StorageConstants.SQLiteExtension.shmSuffix)
                
                if isSqlite || isCompanion {
                    // Bug #135 修复：用标准化路径精确比较，排除当前活跃库和全局库
                    let normalizedFilePath = URL(fileURLWithPath: fileURL.path).standardizedFileURL.path
                    let normalizedDbPath = URL(fileURLWithPath: dbPath).standardizedFileURL.path
                    let normalizedGlobalPath = URL(fileURLWithPath: globalDBPath).standardizedFileURL.path
                    let isCurrentDB = !dbPath.isEmpty && normalizedFilePath == normalizedDbPath
                    let isCurrentCompanion = !dbPath.isEmpty && (normalizedFilePath == normalizedDbPath + StorageConstants.SQLiteExtension.walSuffix || normalizedFilePath == normalizedDbPath + StorageConstants.SQLiteExtension.shmSuffix)
                    let isGlobalDB = !globalDBPath.isEmpty && normalizedFilePath == normalizedGlobalPath
                    let isGlobalCompanion = !globalDBPath.isEmpty && (normalizedFilePath == normalizedGlobalPath + StorageConstants.SQLiteExtension.walSuffix || normalizedFilePath == normalizedGlobalPath + StorageConstants.SQLiteExtension.shmSuffix)

                    if !isCurrentDB && !isCurrentCompanion && !isGlobalDB && !isGlobalCompanion {
                        let resourceValues = try? fileURL.resourceValues(forKeys: [.fileSizeKey])
                        if let fileSize = resourceValues?.fileSize {
                            totalDbSize += Int64(fileSize)
                        }
                    }
                }
            }
        }
        
        let totalModelSize = calculateLocalModelsStorageSize(appSupport: appSupport)
        let totalPluginSize = calculatePluginsStorageSize(appSupport: appSupport)
        let totalCachesSize = calculateCachesStorageSize()
        
        return StorageStats(
            databaseSize: totalDbSize,
            logsSize: 0,
            exportsSize: 0,
            modelsSize: totalModelSize,
            pluginsSize: totalPluginSize,
            cachesSize: totalCachesSize
        )
    }

    private func calculateLocalModelsStorageSize(appSupport: URL) -> Int64 {
        calculateDualDirStorageSize(subdir: StorageConstants.Subdirectory.models, appSupport: appSupport)
    }

    private func calculatePluginsStorageSize(appSupport: URL) -> Int64 {
        calculateDualDirStorageSize(subdir: StorageConstants.Subdirectory.plugins, appSupport: appSupport)
    }

    /// 计算旧版 Documents 与 applicationSupportDirectory 下指定子目录的总大小。
    /// 消除 calculateLocalModelsStorageSize 与 calculatePluginsStorageSize 的结构重复。
    private func calculateDualDirStorageSize(subdir: String, appSupport: URL) -> Int64 {
        // 同时统计新存储根与旧版 Documents 遗留目录，避免迁移期间的占用统计缺口
        let dirs = [
            ApplicationStorageLocation.legacyDocumentsRoot.appendingPathComponent(subdir),
            appSupport.appendingPathComponent(subdir)
        ]
        return dirs.reduce(0) { $0 + folderSize(at: $1) }
    }

    private func calculateCachesStorageSize() -> Int64 {
        guard let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return 0 }
        return folderSize(at: cachesDir)
    }

    func folderSize(at dir: URL) -> Int64 {
        var size: Int64 = 0
        if let enumerator = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) {
            while let fileURL = enumerator.nextObject() as? URL {
                if let resourceValues = try? fileURL.resourceValues(forKeys: [.fileSizeKey]),
                   let fileSize = resourceValues.fileSize {
                    size += Int64(fileSize)
                }
            }
        }
        return size
    }
    
    /// 执行批量数据库写入操作 (在隔离环境内)
    public func performBatchWrite(_ block: @escaping @Sendable (Database) throws -> Void) async throws {
        let writer = try await dbWriter
        // 核心步骤：基于 UFPStorage 通用引擎执行写入，实现 100% 线程安全的隔离事务
        try await GenericSQLiteEngine(writer: writer).write(block)
    }
    
    /// 填充默认引导内容 (Obsolete)
    public func seedDefaultContent(logger: @escaping @Sendable (LogAction, String, String) -> Void) async {
        // Obsolete: Content generation is now fully handled by InitialNotebookGenerator and MaintenanceService
    }

    /// 替换AllPages
    /// - Parameter newPages: newPages
    public func replaceAllPages(_ newPages: [KnowledgePage]) async {
        try? await performBatchWrite { db in
            try KnowledgePage.deleteAll(db)
            for p in newPages { try p.insert(db) }
        }
        await reloadFromDisk()
    }
}

// MARK: - 类型抹除适配 (AnyPageStore)

extension SQLiteStore {

    /// any创建Page
    public func anyCreatePage(
        pageID: UUID?,
        title: String,
        pageType: PageType,
        customIcon: String?,
        content: String,
        tags: [String],
        sourceURL: String?,
        rawSnippet: String?,
        fileSize: Int64?,
        sourceType: String?,
        forceDeepScan: Bool
    ) async -> KnowledgePage? {
        // Bug #136 修复：失败时返回 nil 而非空 KnowledgePage，让调用方感知失败
        do {
            return try await createPage(
                pageID: pageID,
                title: title,
                pageType: pageType,
                customIcon: customIcon,
                content: content,
                tags: tags,
                sourceURL: sourceURL,
                rawSnippet: rawSnippet,
                fileSize: fileSize,
                sourceType: sourceType
            )
        } catch {
            Logger.shared.error("anyCreatePage failed: \(error)")
            return nil
        }
    }

    /// any更新Page
    /// - Parameter page: page
    /// - Parameter forceDeepScan: forceDeep扫描
    public func anyUpdatePage(_ page: KnowledgePage, forceDeepScan: Bool) async {
        _ = try? await updatePage(page)
    }
    
    /// any删除Page
    /// - Parameter page: page
    public func anyDeletePage(_ page: KnowledgePage) async {
        _ = try? await deletePage(page)
    }

    /// 添加记录日志
    /// - Parameter action: action
    /// - Parameter target: target
    /// - Parameter details: details
    /// - Parameter duration: duration
    /// - Parameter startTime: 启动Time
    /// - Parameter endTime: 结束Time
    /// - Parameter module: module
    public nonisolated func addLog(action: LogAction, target: String, details: String, duration: TimeInterval?, startTime: Date?, endTime: Date?, module: String?) {
        // 存储引擎层不直接记录日志，由上层协调
    }
}
