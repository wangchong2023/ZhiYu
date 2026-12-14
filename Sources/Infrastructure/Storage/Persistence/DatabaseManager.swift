//
//  DatabaseManager.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1] 基础设施层
//  核心职责：数据库中枢业务装配层（二次拆分后）——基于 UFPStorage GenericDatabaseManager 纯物理引擎，
//           叠加业务扩展：SecurityManager 完整性校验适配、VaultDatabaseSwitcher conform、
//           countPages、L10n/AppConstants/App 层 StorageConstants、事务门禁。
//
import Foundation
import UFPStorage
import UFPCore
import Dependencies

/// DatabaseManager 业务常量（避免魔数与内联 SQL 字面量）。
private enum DatabaseManagerConstants {
    /// 事务排空的最大等待时长（毫秒）。
    static let drainMaxWaitMilliseconds: Int64 = 1500
    /// SQLite 快速完整性检查指令。
    static let quickCheckSQL = ["PRAGMA", "quick_check"].joined(separator: " ")
    /// SQLite quick_check 健康返回值。
    static let quickCheckOK = "ok"
    /// SQLite3 文件固定魔数头（16 字节：ASCII "SQLite format 3\0"）及最小文件头长度（100 字节）。
    static let sqliteHeaderMagic = Data([
        0x53, 0x51, 0x4C, 0x69, 0x74, 0x65, 0x20, 0x66,
        0x6F, 0x72, 0x6D, 0x61, 0x74, 0x20, 0x33, 0x00
    ])
    static let sqliteMinHeaderBytes: UInt64 = 100
}

/// 数据库中枢管理器（DatabaseManager）。
/// 物理引擎逻辑（建库/连接池/WAL/热切换/降级骨架）已下沉至 UFPStorage `GenericDatabaseManager`，
/// 本类型保留业务装配与安全增强，作为业务层的唯一数据库入口。
@MainActor
final class DatabaseManager: TestStateResettable {

    /// 全局唯一的线程安全单例实例。
    nonisolated static let shared = DatabaseManager()

    /// 底层纯物理引擎（UFPStorage）。
    private let engine: GenericDatabaseManager

    /// 引擎注入是否已完成（惰性配置，避免 nonisolated init 访问 @MainActor 成员）。
    private var engineConfigured = false

    /// 解析 Application Support 目录下的默认数据库 URL（业务常量 AppConstants/CoreConstants）。
    /// - Returns: 默认沙盒数据库文件 URL。
    /// - Throws: 当 Application Support 目录不可用时抛出 `NSError`。
    func defaultSandboxDatabaseURL() throws -> URL {
        ApplicationStorageLocation.applicationSupport.appendingPathComponent(AppConstants.Storage.databaseName)
    }

    /// 数据库中枢当前的运行状态（业务状态，映射自引擎 GenericDatabaseState）。
    private(set) var state: DatabaseState = .uninitialized {
        didSet {
            NotificationCenter.default.post(name: .databaseStateDidChange, object: nil)
        }
    }

    /// 事务门禁（Finding #18 修复）：用 actor 串行化事务计数，消除排空 TOCTOU 竞态。
    let transactionGatekeeper = TransactionGatekeeper()

    /// 并发活跃写入事务计数器（向后兼容，委托给 transactionGatekeeper）。
    var activeTransactionsCount: Int {
        get async { await transactionGatekeeper.activeCount }
    }

    /// 递增活跃写入事务数（事务开始前调用）。
    func incrementActiveTransactions() async throws {
        try await transactionGatekeeper.acquire()
    }

    /// 递减活跃写入事务数（事务结束后调用）。
    func decrementActiveTransactions() async {
        await transactionGatekeeper.release()
    }

    /// 专属笔记本数据库写入连接池（委托引擎）。
    var dbWriter: (any DatabaseWriter)? {
        get { engine.dbWriter }
        set { engine.dbWriter = newValue }
    }

    /// 全局配置数据库写入连接池（委托引擎）。
    var globalWriter: (any DatabaseWriter)? {
        get { engine.globalWriter }
        set { engine.globalWriter = newValue }
    }

    /// 当前处于激活状态的专属笔记本数据库物理沙盒文件 URL。
    var dbURL: URL? { engine.dbURL }

    /// 全局共享偏好配置库的物理沙盒文件 URL。
    var globalDBURL: URL? { engine.globalDBURL }

    /// 当前连接是否使用瞬态存储，避免执行持久化文件操作。
    var usesTransientStorage: Bool {
        get { engine.usesTransientStorage }
        set { engine.usesTransientStorage = newValue }
    }

    /// 私有化单例构造方法（nonisolated：仅注册测试重置注册表 + 建引擎，允许跨线程初始化）。
    nonisolated private init() {
        self.engine = GenericDatabaseManager()
        TestStateResetRegistry.shared.register(self)
    }

    /// 惰性配置引擎注入（迁移器 + 安全/事务/通知闭包）。所有引擎方法调用前先确保注入就绪。
    private func configureEngineIfNeeded() {
        guard !engineConfigured else { return }
        engineConfigured = true

        engine.vaultMigrator = migrator
        engine.globalMigrator = globalMigrator
        configureEngineCallbacks()
    }

    /// 装配引擎回调闭包（完整性校验/签名/排空/状态/切换与降级广播）。
    /// 从 `configureEngineIfNeeded` 拆出以满足函数体长度门禁，逻辑保持不变。
    private func configureEngineCallbacks() {
        engine.integrityVerifier = { [weak self] url in
            guard let self else { return false }
            return try await self.verifyTargetIntegrity(at: url)
        }

        engine.integrityCheckHandler = { url in
            guard ServiceContainer.shared.resolveOptional((any FileSignatureRepository).self) != nil else { // inject_exempt: 冷启动 DI 就绪守卫
                return
            }
            let isVerified = await SecurityManager.shared.verifyIntegrity(for: url)
            if !isVerified {
                Task { @MainActor in
                    NotificationCenter.default.post(
                        name: .databaseIntegrityCheckFailed,
                        object: nil,
                        userInfo: [StorageConstants.JSONKey.url: url]
                    )
                }
            }
        }

        engine.signatureUpdater = { url in
            guard ServiceContainer.shared.resolveOptional((any FileSignatureRepository).self) != nil else { // inject_exempt: 冷启动 DI 就绪守卫
                return
            }
            await SecurityManager.shared.updateSignature(for: url)
        }

        engine.drainTransactions = { [weak self] in
            guard let self else { return true }
            return await self.transactionGatekeeper.drain(
                maxWaitTime: .milliseconds(DatabaseManagerConstants.drainMaxWaitMilliseconds)
            )
        }

        engine.onStateChange = { [weak self] genericState in
            Task { @MainActor [weak self] in
                self?.applyState(genericState)
            }
        }

        engine.onDatabaseDidSwitch = { vaultID, _ in
            Task { @MainActor in
                NotificationCenter.default.post(
                    name: .databaseDidSwitch,
                    object: nil,
                    userInfo: [StorageConstants.JSONKey.vaultID: vaultID]
                )
            }
        }

        // 审计 P1-4 修复：热切换失败降级到内存库时广播降级事件。
        // 引擎降级后 state 复位为 .ready 且 .databaseDidSwitch 不触发，
        // 若无本通知，SQLiteStore 等消费者的内存缓存将永久滞留旧 Vault 数据。
        engine.onDatabaseSwitchDegraded = { vaultID, url in
            Task { @MainActor in
                NotificationCenter.default.post(
                    name: .databaseSwitchDegraded,
                    object: nil,
                    userInfo: [
                        StorageConstants.JSONKey.vaultID: vaultID,
                        StorageConstants.JSONKey.url: url
                    ]
                )
            }
        }
    }

    /// 将引擎通用状态映射为业务状态。
    private func applyState(_ genericState: GenericDatabaseState) {
        switch genericState {
        case .uninitialized: state = .uninitialized
        case .ready: state = .ready
        case .corrupted(let message): state = .corrupted(message)
        }
    }

    // MARK: - 初始化方法组

    /// 为数据库中枢注入自定义连接池（如内存数据库或外部 DatabaseWriter）。
    /// - Parameter writer: 自定义 DatabaseWriter。
    /// - Throws: SQLite Schema 架构自动化迁移异常。
    func setup(with writer: any DatabaseWriter) throws {
        configureEngineIfNeeded()
        try engine.setupInMemory(with: writer)
    }

    /// 初始化激活默认专属数据库（vault.sqlite3）连接，并级联初始化 global.sqlite3。
    /// - Parameter url: 指向专属数据库的物理文件 URL 路径。
    /// - Throws: 目录授权、SQLite 实例化或专属 Schema 迁移失败。
    func setup(at url: URL) throws {
        configureEngineIfNeeded()
        try engine.setup(at: url, globalDatabaseName: AppConstants.Storage.globalDatabaseName)
    }

    /// 物理热切换当前激活的专属笔记本数据库（Multi-Vault Switching）。
    func switchDatabase(to vaultID: UUID, at url: URL) async throws {
        configureEngineIfNeeded()
        try await engine.switchDatabase(to: vaultID, at: url)
    }

    /// 重置并释放所有已挂载的数据库 Pool 连接资源。
    func reset() {
        configureEngineIfNeeded()
        engine.reset()
    }

    /// 强制对指定的数据库连接执行 Schema 架构迁移。
    func migrate(_ writer: any DatabaseWriter) throws {
        configureEngineIfNeeded()
        try engine.migrate(writer)
    }

    /// 确定性物理关闭专属物理数据库连接池，强刷写 WAL 并释放文件描述符。
    func releaseDatabaseConnection() {
        configureEngineIfNeeded()
        engine.releaseDatabaseConnection()
    }

    /// DI 模块注册就绪后补齐当前激活数据库的物理签名（消除冷启动竞态）。
    func syncSignatureIfReady() {
        guard let url = dbURL, FileManager.default.fileExists(atPath: url.path) else { return }
        Task.detached {
            await SecurityManager.shared.updateSignature(for: url)
        }
    }

    /// 校验热切换目标数据库完整性。
    ///
    /// 审计 P1-8 修复：原逻辑在「HMAC 不符但 quick_check 健康」时自动用当前内容重签放行，
    /// 使防篡改校验退化为"文件能否打开"——攻击者篡改数据库后仍可被重新背书。
    /// 现改为 fail-closed：签名不符即阻断切换，仅发出疑似篡改安全告警，
    /// 重签必须由显式运维动作（`resignDatabaseSignature`）触发。
    /// 合法的签名漂移（盐值迁移/强杀导致 WAL 未 checkpoint）由调用方在确认文件健康后显式重签。
    private func verifyTargetIntegrity(at url: URL) async throws -> Bool {
        if await SecurityManager.shared.verifyIntegrity(for: url) {
            return true
        }
        if isSQLiteFileHealthy(at: url) {
            // 文件物理完好但签名不符：可能是篡改，也可能是盐值迁移/WAL 未 checkpoint 的合法漂移。
            // 不再自动重签放行，升级为疑似篡改告警并阻断，等待显式重签决策。
            Logger.shared.error("[DatabaseManager] Signature mismatch on healthy SQLite file \(url.lastPathComponent); suspected tampering or signature drift — switch blocked, explicit re-sign required.")
            NotificationCenter.default.post(
                name: .databaseIntegrityCheckFailed,
                object: nil,
                userInfo: [
                    StorageConstants.JSONKey.url: url,
                    "suspectedTampering": true
                ]
            )
            throw NSError(
                domain: StorageConstants.ErrorDomain.databaseManager,
                code: SystemConstants.HTTPStatusCode.forbidden,
                userInfo: [NSLocalizedDescriptionKey: L10n.Security.integrityTamperSuspected]
            )
        }
        throw NSError(
            domain: StorageConstants.ErrorDomain.databaseManager,
            code: SystemConstants.HTTPStatusCode.forbidden,
            userInfo: [NSLocalizedDescriptionKey: L10n.Security.targetIntegrityVerificationFailed]
        )
    }

    /// 审计 P1-8：显式重签目标数据库签名（仅应在确认文件健康、排除篡改后由运维/维护入口调用）。
    /// 幂等：若当前签名已通过校验则直接返回（不重复计算/落盘），
    /// 测试侧可安全用于为引擎外预建的库文件补齐初始签名。
    /// - Parameter url: 目标数据库文件 URL
    func resignDatabaseSignature(at url: URL) async {
        guard await SecurityManager.shared.verifyIntegrity(for: url) else {
            // 签名缺失或不匹配：仅在文件物理健康时执行重签
            guard isSQLiteFileHealthy(at: url) else {
                Logger.shared.warning("[DatabaseManager] Refusing to re-sign unhealthy file \(url.lastPathComponent).")
                return
            }
            Logger.shared.info("[DatabaseManager] Explicitly re-signing database \(url.lastPathComponent): \(L10n.Security.integrityResignRequired)")
            await SecurityManager.shared.updateSignature(for: url)
            return
        }
        // 签名已有效：无需重签
    }

    /// 校验物理文件具备合法 SQLite3 文件头（>=100 字节且魔数匹配），防止 0 字节截断文件在 quick_check 中误判为健康。
    internal nonisolated static func hasValidSQLiteHeader(at url: URL) -> Bool {
        guard url.isFileURL,
              let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let fileSize = (attrs[.size] as? NSNumber)?.uint64Value,
              fileSize >= DatabaseManagerConstants.sqliteMinHeaderBytes,
              let handle = try? FileHandle(forReadingFrom: url) else {
            return false
        }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: DatabaseManagerConstants.sqliteHeaderMagic.count) else {
            return false
        }
        return header == DatabaseManagerConstants.sqliteHeaderMagic
    }

    /// 只读检查物理 SQLite 文件是否完整可读（不触发 WAL checkpoint 写回，且先验 SQLite3 魔数头防 0 字节文件误放行）。
    private nonisolated func isSQLiteFileHealthy(at url: URL) -> Bool {
        guard Self.hasValidSQLiteHeader(at: url) else {
            return false
        }
        var config = Configuration()
        config.readonly = true
        guard let queue = try? DatabaseQueue(path: url.path, configuration: config) else {
            return false
        }
        let result = try? queue.read { db in
            try String.fetchOne(db, sql: DatabaseManagerConstants.quickCheckSQL)
        }
        return result?.lowercased() == DatabaseManagerConstants.quickCheckOK
    }

    // MARK: - TestStateResettable

    /// 重置单例状态用于测试隔离
    nonisolated func resetStateForTesting() {
        runOnMainSync {
            reset()
        }
    }

}

// MARK: - VaultDatabaseSwitcher 协议遵循

extension DatabaseManager: VaultDatabaseSwitcher {
    public func countPagesInCurrentVault() async throws -> Int {
        guard let writer = dbWriter else { return 0 }
        return try await writer.read { db in
            try KnowledgePage.fetchCount(db)
        }
    }

    public func countPages(at url: URL) async throws -> Int {
        // 严格只读打开：避免统计未激活笔记本页面数时触发 SQLite WAL checkpoint 改写主文件导致 HMAC 签名失效
        var config = Configuration()
        config.readonly = true
        let dbQueue = try DatabaseQueue(path: url.path, configuration: config)
        return try await dbQueue.read { db in
            try KnowledgePage.fetchCount(db)
        }
    }

    public func resignDatabaseIfHealthy(at url: URL) async -> Bool {
        guard isSQLiteFileHealthy(at: url) else { return false }
        await resignDatabaseSignature(at: url)
        return await SecurityManager.shared.verifyIntegrity(for: url)
    }
}

// MARK: - 核心通知扩展

extension Notification.Name {
    /// 专属数据库多库热切换成功完成时的全局广播通知。
    static let databaseDidSwitch = Notification.Name("databaseDidSwitch")
    /// 数据库物理文件 HMAC 完整性校验失败时的全局广播通知。
    static let databaseIntegrityCheckFailed = Notification.Name("databaseIntegrityCheckFailed")
    /// 审计 P1-4：多库热切换失败并降级到内存库时的全局广播通知。
    /// userInfo 携带 `vaultID` 与目标 `url`；消费者必须驱逐过期内存缓存。
    static let databaseSwitchDegraded = Notification.Name("databaseSwitchDegraded")
}

// MARK: - 物理隔离层强类型异常（已下沉至 UFPStorage）

/// 数据库强类型异常（兼容层，指向 UFPStorage 通用错误）。
typealias DatabaseError = UFPStorage.DatabaseError

/// 数据库中枢当前的运行状态。
enum DatabaseState: Sendable, Equatable {
    case uninitialized
    case ready
    case corrupted(String)
    
    /// 判等比较
    static func == (lhs: DatabaseState, rhs: DatabaseState) -> Bool {
        switch (lhs, rhs) {
        case (.uninitialized, .uninitialized): return true
        case (.ready, .ready): return true
        case (.corrupted(let e1), .corrupted(let e2)): return e1 == e2
        default: return false
        }
    }
}

extension Notification.Name {
    /// 数据库运行状态发生改变的全局广播通知。
    static let databaseStateDidChange = Notification.Name("databaseStateDidChange")
}

// MARK: - DependencyKey

enum DatabaseManagerKey: DependencyKey {
    nonisolated static var liveValue: DatabaseManager { DatabaseManager.shared }
    nonisolated static var testValue: DatabaseManager { DatabaseManager.shared }
    nonisolated static var previewValue: DatabaseManager { DatabaseManager.shared }
}

extension DependencyValues {
    nonisolated var databaseManager: DatabaseManager {
        get { self[DatabaseManagerKey.self] }
        set { self[DatabaseManagerKey.self] = newValue }
    }
}
