//
//  AppBackupService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1] 基础设施层
//  核心职责：实现 AppBackup 模块的核心业务逻辑服务。
//
import Foundation
import UFPCore
import Dependencies

// MARK: - Backup Service
/// Automatic data backup and crash recovery service.
/// Creates timestamped backups on each save, auto-cleans old backups, and recovers from crash.
@MainActor
final class BackupService: ObservableObject {
    @Published var backupEntries: [BackupEntry] = []
    @Published var lastBackupDate: Date?
    @Published var isAutoBackupEnabled: Bool = true

    private enum BackupFileConstants {
        static let directoryName: String = "AppBackups"
        static let indexFileName: String = "backup_index.json"
        static let dirtyFlagFileName: String = ".knowledge-management_dirty"
        static let missingSizePlaceholder: String = "-"
        static let fileNameDateFormat: String = "yyyy-MM-dd_HH-mm-ss-SSS"
        static let uniqueSuffixLength: Int = 6
        static let uniqueSuffixSeparator: String = "_"
    }

    /// Maximum number of backups to retain before auto-cleanup removes the oldest.
    private static let maxBackups = 20
    /// Minimum time interval (seconds) between consecutive auto-backups to avoid thrashing.
    private static let backupInterval: TimeInterval = 300

    let baseDirectory: URL

    /// 记录备份操作日志（成功/失败统一格式），消除多处 addLog 样板重复。
    private func logBackupOperation(
        action: LogAction,
        target: String,
        details: String,
        startTime: Date
    ) {
        let endTime = Date()
        Logger.shared.addLog(
            action: action,
            target: target,
            details: details,
            duration: endTime.timeIntervalSince(startTime),
            startTime: startTime,
            endTime: endTime,
            module: StorageConstants.LogModule.backupService
        )
    }

    /// 构造备份条目（消除 createBackup 与 scanBackupDirectory 的重复构造）。
    private func makeBackupEntry(timestamp: Date, pages: [KnowledgePage], fileName: String) -> BackupEntry {
        BackupEntry(
            id: UUID(),
            timestamp: timestamp,
            pageCount: pages.count,
            totalWords: pages.reduce(0) { $0 + $1.wordCount },
            fileName: fileName
        )
    }

    struct BackupEntry: Identifiable, Codable {
        let id: UUID
        let timestamp: Date
        let pageCount: Int
        let totalWords: Int
        let fileName: String

        var displayName: String {
            DateFormatterFactory.shared.string(from: timestamp, dateStyle: .medium, timeStyle: .short)
        }

        /// fileSize
        /// - Returns: 字符串
        func fileSize(in directory: URL) -> String {
            guard let url = BackupService.safeBackupFileURL(for: fileName, in: directory) else {
                return BackupFileConstants.missingSizePlaceholder
            }
            if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
               let size = attrs[.size] as? UInt64 {
                return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
            }
            return BackupFileConstants.missingSizePlaceholder
        }
    }

    // MARK: - Directory Helper
    /// default备份Directory
    /// - Returns: 链接
    static func defaultBackupDirectory() -> URL {
        ApplicationStorageLocation.dataDirectory(named: BackupFileConstants.directoryName)
    }

    var backupDirectory: URL {
        let dir = ApplicationStorageLocation.dataDirectory(
            named: BackupFileConstants.directoryName,
            root: baseDirectory
        )
        // 备份目录不进入 iCloud 系统备份，避免加密前的历史明文残留被同步
        var excluded = dir
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? excluded.setResourceValues(values)
        return dir
    }

    /// 静态校验备份文件名严格落在目标目录内，防止篡改索引触发目录穿越读/删/探测任意文件
    nonisolated internal static func safeBackupFileURL(for fileName: String, in directory: URL) -> URL? {
        let trimmed = fileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed != SystemConstants.Character.dot,
              !trimmed.unicodeScalars.contains(UnicodeScalar(0)),
              !trimmed.contains(SystemConstants.Character.slash),
              !trimmed.contains(SystemConstants.Character.backslash),
              !trimmed.contains(SystemConstants.Character.dot + SystemConstants.Character.dot) else {
            return nil
        }
        let baseDir = directory.standardizedFileURL
        let candidate = baseDir.appendingPathComponent(trimmed).standardizedFileURL
        guard candidate.deletingLastPathComponent().path == baseDir.path else {
            return nil
        }
        return candidate
    }

    /// 校验备份文件名严格落在 backupDirectory 内，防止篡改索引触发目录穿越读/删任意文件
    internal func safeBackupFileURL(for fileName: String) -> URL? {
        Self.safeBackupFileURL(for: fileName, in: backupDirectory)
    }

    // MARK: - Init
    init(baseDirectory: URL? = nil) {
        self.baseDirectory = baseDirectory ?? ApplicationStorageLocation.applicationSupport
        loadBackupEntries()
        checkForCrashRecovery()
    }

    // MARK: - Create Backup
    /// 创建自动备份（受 `isAutoBackupEnabled` 开关与节流策略控制）。
    /// - Parameter pages: pages
    func createBackup(pages: [KnowledgePage]) {
        guard isAutoBackupEnabled else { return }

        // Throttle: don't backup too frequently, with protection against clock rollback
        if let last = lastBackupDate {
            let elapsed = Date().timeIntervalSince(last)
            if elapsed >= 0 && elapsed < Self.backupInterval {
                return
            }
        }

        writeBackup(pages: pages)
    }

    /// 创建强制备份（绕过 `isAutoBackupEnabled` 开关与节流策略）。
    ///
    /// 用于"立即创建备份"按钮、恢复前的安全备份等不可错过的场景，
    /// 避免因开关关闭或节流窗口未到而静默丢失数据（Bug #56/#57）。
    /// - Parameter pages: pages
    func createForcedBackup(pages: [KnowledgePage]) {
        writeBackup(pages: pages)
    }

    /// 实际写入备份文件并更新索引的内部实现，由 `createBackup`/`createForcedBackup` 共用。
    private func writeBackup(pages: [KnowledgePage]) {
        let startTime = Date()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601

        let timestamp = Date()
        let baseStem = "\(StorageConstants.Backup.prefix)\(DateFormatterFactory.shared.string(from: timestamp, format: BackupFileConstants.fileNameDateFormat))"
        var fileName = "\(baseStem).\(SystemConstants.FileExtension.json)"
        let dir = backupDirectory
        // 同一毫秒内多次强制备份时附加短随机后缀，防止覆盖物理文件并产生重复索引项
        if FileManager.default.fileExists(atPath: dir.appendingPathComponent(fileName).path)
            || backupEntries.contains(where: { $0.fileName == fileName }) {
            let suffix = String(UUID().uuidString.prefix(BackupFileConstants.uniqueSuffixLength))
            fileName = "\(baseStem)\(BackupFileConstants.uniqueSuffixSeparator)\(suffix).\(SystemConstants.FileExtension.json)"
        }

        do {
            let encoded = try encoder.encode(pages)
            guard let plaintext = String(bytes: encoded, encoding: .utf8) else {
                throw CocoaError(.fileWriteInapplicableStringEncoding)
            }
            let ciphertext = try SecurityManager.shared.encrypt(plaintext)
            let data = Data(ciphertext.utf8)
            let url = dir.appendingPathComponent(fileName)
            try data.write(to: url, options: .atomicWrite)

            let entry = makeBackupEntry(timestamp: timestamp, pages: pages, fileName: fileName)
            backupEntries.append(entry)
            lastBackupDate = timestamp

            // Save entries index
            saveBackupEntries()

            // Clean old backups
            cleanOldBackups()

            logBackupOperation(
                action: .ingest,
                target: fileName,
                details: StorageConstants.LogDetails.appBackupSuccess1,
                startTime: startTime
            )
        } catch {
            logBackupOperation(
                action: .error,
                target: fileName,
                details: String(format: L10n.Backup.log.createFailed, error.localizedDescription),
                startTime: startTime
            )
        }
    }

    // MARK: - Restore Backup
    /// 恢复备份
    /// - Parameter entry: entry
    /// - Returns: 列表
    func restoreBackup(_ entry: BackupEntry) -> [KnowledgePage]? {
        let startTime = Date()
        guard let url = safeBackupFileURL(for: entry.fileName) else {
            logBackupOperation(
                action: .error,
                target: entry.fileName,
                details: String(format: L10n.Backup.log.restoreFailed, entry.fileName),
                startTime: startTime
            )
            return nil
        }
        do {
            let data = try Data(contentsOf: url)
            let pages = try Self.decodeBackupPages(from: data)
            logBackupOperation(
                action: .ingest,
                target: entry.fileName,
                details: StorageConstants.LogDetails.appBackupSuccess2,
                startTime: startTime
            )
            return pages
        } catch {
            logBackupOperation(
                action: .error,
                target: entry.fileName,
                details: String(format: L10n.Backup.log.restoreFailed, error.localizedDescription),
                startTime: startTime
            )
            return nil
        }
    }

    /// 统一解码备份文件内容：优先解密新版加密备份，解密失败时回退兼容旧版明文 JSON 备份
    private static func decodeBackupPages(from data: Data) throws -> [KnowledgePage] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let ciphertext = String(data: data, encoding: .utf8),
           let plaintext = try? SecurityManager.shared.decrypt(ciphertext),
           let plaintextData = plaintext.data(using: .utf8) {
            return try decoder.decode([KnowledgePage].self, from: plaintextData)
        }
        return try decoder.decode([KnowledgePage].self, from: data)
    }

    // MARK: - Delete Backup
    /// 删除备份（物理删除失败时保留索引防孤儿，删除成功后同步重算 lastBackupDate 防误节流）
    /// - Parameter entry: entry
    func deleteBackup(_ entry: BackupEntry) {
        if let url = safeBackupFileURL(for: entry.fileName),
           FileManager.default.fileExists(atPath: url.path) {
            do {
                try FileManager.default.removeItem(at: url)
            } catch {
                Logger.shared.addLog(
                    action: .error,
                    target: entry.fileName,
                    details: error.localizedDescription,
                    module: StorageConstants.LogModule.backupService
                )
                return
            }
        }
        backupEntries.removeAll { $0.id == entry.id }
        lastBackupDate = backupEntries.map(\.timestamp).max()
        saveBackupEntries()
    }

    // MARK: - Crash Recovery
    private func checkForCrashRecovery() {
        // Check if there's a "dirty flag" file indicating unsaved changes at crash
        let dirtyFlag = baseDirectory.appendingPathComponent(BackupFileConstants.dirtyFlagFileName)

        if FileManager.default.fileExists(atPath: dirtyFlag.path) {
            Logger.shared.addLog(action: .systemInit, target: StorageConstants.LogTarget.backupService, details: L10n.Backup.log.crashRecovery)
            // The dirty flag means the app crashed before completing a save
            // BackupService will make the latest backup available for recovery
            try? FileManager.default.removeItem(at: dirtyFlag)
        }
    }

    /// markDirty
    func markDirty() {
        let dirtyFlag = baseDirectory.appendingPathComponent(BackupFileConstants.dirtyFlagFileName)
        try? Data().write(to: dirtyFlag)
    }

    /// mark清理
    func markClean() {
        let dirtyFlag = baseDirectory.appendingPathComponent(BackupFileConstants.dirtyFlagFileName)
        try? FileManager.default.removeItem(at: dirtyFlag)
    }

    var hasUnsavedChanges: Bool {
        let dirtyFlag = baseDirectory.appendingPathComponent(BackupFileConstants.dirtyFlagFileName)
        return FileManager.default.fileExists(atPath: dirtyFlag.path)
    }

    // MARK: - Clean Old Backups
    private func cleanOldBackups() {
        guard backupEntries.count > Self.maxBackups else { return }

        let sorted = backupEntries.sorted { $0.timestamp > $1.timestamp }
        let toRemove = Array(sorted.suffix(from: Self.maxBackups))

        // Bug #137 修复：删除文件成功才从 entries 移除，避免索引与磁盘不一致
        // 文件不存在的条目（如被覆盖）直接移除，避免索引孤儿
        var kept = Array(sorted.prefix(Self.maxBackups))
        for entry in toRemove {
            guard let url = safeBackupFileURL(for: entry.fileName) else {
                // 拦截篡改索引中的路径穿越项：绝不执行物理删除，并从索引中安全清理
                continue
            }
            if FileManager.default.fileExists(atPath: url.path) {
                do {
                    try FileManager.default.removeItem(at: url)
                } catch {
                    // 删除失败则保留该条目，避免索引孤儿
                    kept.append(entry)
                }
            }
            // 文件不存在则直接丢弃条目（已被覆盖或手动删除）
        }
        backupEntries = kept.sorted { $0.timestamp > $1.timestamp }
        saveBackupEntries()
    }

    // MARK: - Persistence
    private func saveBackupEntries() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        do {
            let data = try encoder.encode(backupEntries)
            let url = backupDirectory.appendingPathComponent(BackupFileConstants.indexFileName)
            try data.write(to: url, options: .atomicWrite)
        } catch {
            Logger.shared.addLog(action: .error, target: StorageConstants.LogTarget.backupService, details: String(format: L10n.Backup.log.saveIndexFailed, error.localizedDescription))
        }
    }

    private func loadBackupEntries() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let url = backupDirectory.appendingPathComponent(BackupFileConstants.indexFileName)
        do {
            let data = try Data(contentsOf: url)
            backupEntries = try decoder.decode([BackupEntry].self, from: data)
            // Bug #138 修复：取最大时间戳而非 .last，避免降序数组下取到最旧时间
            lastBackupDate = backupEntries.map(\.timestamp).max()
        } catch {
            // No index file yet, scan directory
            scanBackupDirectory()
        }
    }

    private func scanBackupDirectory() {
        let dir = backupDirectory
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [URLResourceKey.creationDateKey]) else { return }

        var entries: [BackupEntry] = []
        for file in files where file.lastPathComponent.hasPrefix(StorageConstants.Backup.prefix) && file.pathExtension == SystemConstants.FileExtension.json {
            if let data = try? Data(contentsOf: file),
               let pages = try? Self.decodeBackupPages(from: data) {
                let entry = makeBackupEntry(
                    timestamp: (try? file.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? Date(),
                    pages: pages,
                    fileName: file.lastPathComponent
                )
                entries.append(entry)
            }
        }
        backupEntries = entries.sorted { $0.timestamp > $1.timestamp }
        lastBackupDate = backupEntries.first?.timestamp
    }
}

// MARK: - DependencyKey 注册

/// BackupService 的 DependencyKey（P7 迁移：过渡期 liveValue 从 ServiceContainer 解析）
enum BackupServiceKey: DependencyKey {
    nonisolated public static var liveValue: BackupService {
        ServiceContainer.shared.resolve(BackupService.self)
    }

    nonisolated public static var testValue: BackupService {
        ServiceContainer.shared.resolveOptional(BackupService.self)
            ?? runOnMainSync { BackupService() }
    }
    nonisolated static var previewValue: BackupService { testValue }
}

extension DependencyValues {
    /// 备份服务依赖
    nonisolated var backupService: BackupService {
        get { self[BackupServiceKey.self] }
        set { self[BackupServiceKey.self] = newValue }
    }
}
