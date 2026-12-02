//
//  ApplicationStorageLocationTests.swift
//  ZhiYuTests
//
//  系统层级：[L0] 底层基座层测试
//  核心职责：验证统一存储门面的 Application Support / Caches / Temporary
//           子目录解析，以及旧 Documents 数据的一次性迁移语义
//           （目标不存在才迁移、目标已存在不覆盖、源缺失安全跳过）。
//

import XCTest
import UFPCore
@testable import ZhiYuUnitTestHost

// MARK: - ApplicationStorageLocation 存储门面测试

final class ApplicationStorageLocationTests: XCTestCase {

    private var sandbox: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        sandbox = FileManager.default.temporaryDirectory
            .appendingPathComponent("ApplicationStorageLocationTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: sandbox)
        sandbox = nil
        try super.tearDownWithError()
    }

    /// 目的：验证 dataDirectory 在注入的 Application Support 根下创建并返回子目录
    func testDataDirectoryCreatesSubdirectoryUnderInjectedRoot() {
        let root = sandbox.appendingPathComponent("Support", isDirectory: true)
        let legacy = sandbox.appendingPathComponent("Documents", isDirectory: true)

        let result = ApplicationStorageLocation.dataDirectory(
            named: "AppBackups",
            root: root,
            legacyDocuments: legacy
        )

        XCTAssertEqual(result.standardizedFileURL, root.appendingPathComponent("AppBackups").standardizedFileURL)
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: result.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue)
    }

    /// 目的：验证旧 Documents 下的目录会被整目录迁移到 Application Support 并移除源
    func testDataDirectoryMigratesLegacyDirectory() throws {
        let root = sandbox.appendingPathComponent("Support", isDirectory: true)
        let legacy = sandbox.appendingPathComponent("Documents", isDirectory: true)
        let legacyDirectory = legacy.appendingPathComponent("AppBackups", isDirectory: true)
        try FileManager.default.createDirectory(at: legacyDirectory, withIntermediateDirectories: true)
        let legacyFile = legacyDirectory.appendingPathComponent("backup_index.json")
        try Data("legacy".utf8).write(to: legacyFile)

        let result = ApplicationStorageLocation.dataDirectory(
            named: "AppBackups",
            root: root,
            legacyDocuments: legacy
        )

        let migratedFile = result.appendingPathComponent("backup_index.json")
        XCTAssertEqual(try String(contentsOf: migratedFile, encoding: .utf8), "legacy")
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacyDirectory.path))
    }

    /// 目的：验证目标目录已存在时迁移不覆盖新数据，且保留旧目录不动
    func testDataDirectoryDoesNotOverwriteExistingTarget() throws {
        let root = sandbox.appendingPathComponent("Support", isDirectory: true)
        let legacy = sandbox.appendingPathComponent("Documents", isDirectory: true)
        let target = root.appendingPathComponent("AuditLogs", isDirectory: true)
        let legacyDirectory = legacy.appendingPathComponent("AuditLogs", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: legacyDirectory, withIntermediateDirectories: true)
        try Data("new".utf8).write(to: target.appendingPathComponent("audit_logs.json"))
        try Data("old".utf8).write(to: legacyDirectory.appendingPathComponent("audit_logs.json"))

        let result = ApplicationStorageLocation.dataDirectory(
            named: "AuditLogs",
            root: root,
            legacyDocuments: legacy
        )

        let content = try String(contentsOf: result.appendingPathComponent("audit_logs.json"), encoding: .utf8)
        XCTAssertEqual(content, "new")
        XCTAssertTrue(FileManager.default.fileExists(atPath: legacyDirectory.path))
    }

    /// 目的：验证单文件（如 audit_logs.json）也能从旧 Documents 迁移到 Application Support
    func testDataFileMigratesLegacyFile() throws {
        let root = sandbox.appendingPathComponent("Support", isDirectory: true)
        let legacy = sandbox.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        let legacyFile = legacy.appendingPathComponent("audit_logs.json")
        try Data("logs".utf8).write(to: legacyFile)

        let result = ApplicationStorageLocation.dataFile(
            named: "audit_logs.json",
            root: root,
            legacyDocuments: legacy
        )

        XCTAssertEqual(result.standardizedFileURL, root.appendingPathComponent("audit_logs.json").standardizedFileURL)
        XCTAssertEqual(try String(contentsOf: result, encoding: .utf8), "logs")
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacyFile.path))
    }

    /// 目的：验证注入隔离存储根时旧路径解析收敛到注入根，避免触碰真实用户 Documents
    func testLegacyDocumentsRootUsesInjectedLocationForIsolation() {
        let injectedRoot = sandbox.appendingPathComponent("InjectedSupport", isDirectory: true)
        ServiceContainer.shared.register(
            ApplicationStorageLocation(root: injectedRoot),
            for: ApplicationStorageLocation.self
        )
        defer { ServiceContainer.shared.unregister(ApplicationStorageLocation.self) }

        XCTAssertEqual(
            ApplicationStorageLocation.legacyDocumentsRoot.standardizedFileURL,
            injectedRoot.standardizedFileURL
        )
    }

    /// 目的：验证沙盒环境直接使用 Application Support 根，不额外嵌套目录
    func testApplicationSupportRootKeepsBaseWhenSandboxed() {
        let base = sandbox.appendingPathComponent("Support", isDirectory: true)

        let result = ApplicationStorageLocation.applicationSupportRoot(
            base: base,
            isSandboxed: true,
            bundleIdentifier: "top.izhiyu.app"
        )

        XCTAssertEqual(result.standardizedFileURL, base.standardizedFileURL)
    }

    /// 目的：验证非沙盒环境按 Bundle ID 隔离，避免污染共享 ~/Library/Application Support
    func testApplicationSupportRootNestsBundleIdentifierWhenNotSandboxed() {
        let base = sandbox.appendingPathComponent("Support", isDirectory: true)

        let result = ApplicationStorageLocation.applicationSupportRoot(
            base: base,
            isSandboxed: false,
            bundleIdentifier: "top.izhiyu.app"
        )

        XCTAssertEqual(
            result.standardizedFileURL,
            base.appendingPathComponent("top.izhiyu.app", isDirectory: true).standardizedFileURL
        )
    }

    /// 目的：验证 cacheDirectory / temporaryDirectory 在注入根下创建子目录
    func testCacheAndTemporaryDirectoryCreateSubdirectory() {
        let cacheRoot = sandbox.appendingPathComponent("Caches", isDirectory: true)
        let tempRoot = sandbox.appendingPathComponent("Tmp", isDirectory: true)

        let cache = ApplicationStorageLocation.cacheDirectory(named: "AgentPrompts", root: cacheRoot)
        let temporary = ApplicationStorageLocation.temporaryDirectory(named: "PreviewArtifacts", root: tempRoot)

        XCTAssertTrue(FileManager.default.fileExists(atPath: cache.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: temporary.path))
        XCTAssertEqual(cache.deletingLastPathComponent().standardizedFileURL, cacheRoot.standardizedFileURL)
        XCTAssertEqual(temporary.deletingLastPathComponent().standardizedFileURL, tempRoot.standardizedFileURL)
    }
}
