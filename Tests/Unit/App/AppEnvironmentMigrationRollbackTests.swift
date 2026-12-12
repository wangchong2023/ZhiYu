//
//  AppEnvironmentMigrationRollbackTests.swift
//  ZhiYuTests
//
//  系统层级：[L3] 测试层
//  核心职责：验证 AppEnvironment 数据库 App Group 热迁移的组级回滚行为（审计 P1-2）。
//

import XCTest
import UFPCore
import Dependencies
@testable import ZhiYuUnitTestHost

/// 审计 P1-2 回归：migrateDatabaseFiles 必须提供组级回滚 —
/// 任一分组（主库组或 global 库组）中途失败时，已搬走的文件全部移回原位，
/// 避免半迁移状态被下次启动误判为完整库。
///
/// 路径语义（与生产实现同源）：生产端 `migrateDatabaseFiles(from:to:fileManager:)`
/// 接收**主库完整文件 URL**（如 …/App.sqlite），伴随文件路径为
/// `source.path + suffix` 字符串拼接（DatabaseCompanionSuffix：primary=""、
/// wal="-wal"、shm="-shm"、journal="-journal"），即 "…/App.sqlite-wal"。
/// 本测试以 `目录path + "/" + dbFileName + suffix` 构造同语义路径。
@MainActor
final class AppEnvironmentMigrationRollbackTests: XCTestCase {

    private var tempRoot: URL!
    /// 测试用主库完整文件名（生产端为 App.sqlite / global.sqlite3，语义一致）
    private let dbFileName = "db.sqlite3"

    override func setUp() async throws {
        try await super.setUp()
        setupFullMockEnvironment()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("MigrationRollback-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        // 不触碰 AppEnvironment.shared：其生产初始化链会调用 markProductionChainComplete()
        // 锁定共享 DI 容器，导致后续测试 reset() 失效、跨用例状态泄漏（测试隔离破坏）。
        // migrateDatabaseFiles/rollbackMigratedFiles 已改为 nonisolated static，
        // 纯文件操作无需任何实例即可直接测试。
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempRoot)
        try await super.tearDown()
    }

    /// 生产 DatabaseCompanionSuffix 常量同源复用（去魔鬼化）
    private var companionSuffixes: [String] {
        [
            AppEnvironment.DatabaseCompanionSuffix.primary,
            AppEnvironment.DatabaseCompanionSuffix.wal,
            AppEnvironment.DatabaseCompanionSuffix.shm,
            AppEnvironment.DatabaseCompanionSuffix.journal
        ]
    }

    /// 与生产 migrateDatabaseFiles 同语义的伴随文件路径构造：
    /// 主库完整文件 URL + suffix 直接字符串拼接（source.path + suffix）
    private func companionFile(primaryURL: URL, suffix: String) -> URL {
        URL(fileURLWithPath: primaryURL.path + suffix)
    }

    /// 构造源/目标目录（位于 tempRoot 下），并在源目录内写入 4 个伴随文件
    /// （db.sqlite3 主库 + wal + shm + journal，文件位于源目录内）
    private struct FileGroup {
        let sourcePrimary: URL
        let destinationPrimary: URL
        let sourceDir: URL
        let destDir: URL
    }

    private func makeFileGroup(named name: String, content: String) throws -> FileGroup {
        let sourceDir = tempRoot.appendingPathComponent("\(name)-src", isDirectory: true)
        let destDir = tempRoot.appendingPathComponent("\(name)-dst", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
        // 源伴随文件位于源目录内（与生产 oldDbURL = …/App.sqlite 同语义）
        let sourcePrimary = URL(fileURLWithPath: sourceDir.path + "/" + dbFileName)
        let destinationPrimary = URL(fileURLWithPath: destDir.path + "/" + dbFileName)
        for suffix in companionSuffixes {
            try Data(content.utf8).write(to: companionFile(primaryURL: sourcePrimary, suffix: suffix))
        }
        return FileGroup(
            sourcePrimary: sourcePrimary,
            destinationPrimary: destinationPrimary,
            sourceDir: sourceDir,
            destDir: destDir
        )
    }

    // MARK: - 1. 成功路径：全部伴随文件搬迁且返回迁移清单

    func testMigrateDatabaseFiles_allFilesMoved_returnsManifest() throws {
        let group = try makeFileGroup(named: "success", content: "payload")

        let migrated = try AppEnvironment.migrateDatabaseFiles(
            from: group.sourcePrimary,
            to: group.destinationPrimary,
            fileManager: .default
        )

        XCTAssertEqual(migrated.count, 4, "4 个伴随文件应全部搬迁并记录在返回清单中")
        for suffix in companionSuffixes {
            let destFile = companionFile(primaryURL: group.destinationPrimary, suffix: suffix)
            XCTAssertTrue(
                FileManager.default.fileExists(atPath: destFile.path),
                "目标位置应存在 \(suffix.isEmpty ? "主库" : suffix)"
            )
            let srcFile = companionFile(primaryURL: group.sourcePrimary, suffix: suffix)
            XCTAssertFalse(
                FileManager.default.fileExists(atPath: srcFile.path),
                "源位置不应残留已搬迁文件 \(suffix.isEmpty ? "主库" : suffix)"
            )
        }
        // 目录本身保留（迁移只搬文件）
        XCTAssertTrue(FileManager.default.fileExists(atPath: group.sourceDir.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: group.destDir.path))
    }

    // MARK: - 2. 失败注入：中途失败必须整组回滚（P1-2 核心回归）

    /// 注入故障：主库文件搬迁成功后，将目标目录置为只读，
    /// 使后续 wal/shm/journal 的 moveItem 必然失败（Permission denied）。
    /// 断言：已搬走的主库文件被移回源目录，目标目录无残留，异常向上抛出。
    /// 注意：不能用目录/只读文件占位——生产 guard `!fileExists(destination)` 对目录同样返回 true
    /// 会被静默跳过；只读目标文件 moveItem 也会因 rename 语义成功覆盖，均无法触发回滚路径。
    func testMigrateDatabaseFiles_failureMidway_rollsBackAllMigratedFiles() throws {
        let group = try makeFileGroup(named: "rollback", content: "payload")

        // 故障注入：目标目录预置只读占位文件（wal 位置），
        // 同时目标目录置只读——moveItem 到只读目录必然抛错
        let blockerFile = companionFile(
            primaryURL: group.destinationPrimary,
            suffix: AppEnvironment.DatabaseCompanionSuffix.wal
        )
        try Data("blocker".utf8).write(to: blockerFile)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o500],
            ofItemAtPath: group.destDir.path
        )

        XCTAssertThrowsError(
            try AppEnvironment.migrateDatabaseFiles(from: group.sourcePrimary, to: group.destinationPrimary, fileManager: .default),
            "搬迁中途失败必须向上抛出，供调用方执行组间回滚"
        ) { error in
            XCTAssertTrue(error is CocoaError, "预期 FileManager 搬迁失败错误，实际: \(error)")
        }

        // 恢复目录可写（回滚与清理需要）
        try? FileManager.default.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: group.destDir.path
        )

        // 回滚断言：主库文件应回到源目录，目标目录不应残留主库文件
        let primarySource = companionFile(
            primaryURL: group.sourcePrimary,
            suffix: AppEnvironment.DatabaseCompanionSuffix.primary
        )
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: primarySource.path),
            "失败回滚后主库文件必须移回源目录（P1-2 组级回滚）"
        )
        let primaryDest = companionFile(
            primaryURL: group.destinationPrimary,
            suffix: AppEnvironment.DatabaseCompanionSuffix.primary
        )
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: primaryDest.path),
            "失败回滚后目标目录不应残留主库文件"
        )

        // 清理占位以便 tearDown 删除目录
        try? FileManager.default.removeItem(at: blockerFile)
    }

    // MARK: - 3. 边界：目标已存在的文件跳过，不破坏既有内容

    /// 生产语义：migrateDatabaseFiles 逐文件检查 `!fileExists(destination)`——
    /// 目标已存在的文件被跳过且不进迁移清单；目标不存在的伴随文件仍正常迁移。
    /// 本用例验证：预置的目标主库文件内容不被覆盖，且主库不出现在迁移清单中。
    func testMigrateDatabaseFiles_existingDestination_skippedWithoutOverwrite() throws {
        let group = try makeFileGroup(named: "skip", content: "source-content")
        // 目标主库已存在（如上次迁移残留）
        let destPrimary = companionFile(
            primaryURL: group.destinationPrimary,
            suffix: AppEnvironment.DatabaseCompanionSuffix.primary
        )
        try Data("existing-content".utf8).write(to: destPrimary)

        let migrated = try AppEnvironment.migrateDatabaseFiles(
            from: group.sourcePrimary,
            to: group.destinationPrimary,
            fileManager: .default
        )

        // 主库（suffix 为空）因目标已存在被跳过，不得出现在迁移清单
        let migratedSuffixes = migrated.map { $0.to.lastPathComponent }
        XCTAssertFalse(
            migratedSuffixes.contains(destPrimary.lastPathComponent),
            "目标已存在的主库文件应跳过且不计入迁移清单"
        )
        let destContent = try Data(contentsOf: destPrimary)
        XCTAssertEqual(
            String(data: destContent, encoding: .utf8),
            "existing-content",
            "目标既有文件内容不得被迁移覆盖"
        )
    }
}
