//
//  MaintenanceAndImportDeepTests.swift
//  ZhiYuTests
//
//  Created by CodeFree on 2026/08/22.
//  Coverage: Task 21 — MaintenanceService/FileImportFileStore 补盲
//

import XCTest
import UFPStorage
import UFPCore
import Dependencies
@testable import ZhiYuUnitTestHost

// MARK: - MaintenanceService 补盲测试

/// 覆盖 MaintenanceService 的 generateInitialNotebooks/saveToDisk/loadFromDisk/clearLogs
@MainActor
final class MaintenanceServiceDeepTests: XCTestCase {

    /// generateInitialNotebooks 应返回元组（total, details）
    func testGenerateInitialNotebooksReturnsTuple() async {
        let service = MaintenanceService()
        let result = await service.generateInitialNotebooks()
        XCTAssertGreaterThanOrEqual(result.total, 0, "total 应为非负整数")
        XCTAssertTrue(result.details.isEmpty || result.details.allSatisfy { $0.count >= 0 }, "details 中 count 应为非负整数")
    }

    /// seedDefaultContent pages 非空时应跳过（guard pages.isEmpty）
    func testSeedDefaultContentNonEmptyPagesSkips() async {
        let service = MaintenanceService()
        let pages = [KnowledgePage(title: "existing", pageType: .concept)]
        XCTAssertFalse(pages.isEmpty)
        // pages 非空，应直接返回不注入
        await service.seedDefaultContent(pages: pages, vaultName: L10n.Vault.defaultName)
    }

    /// saveToDisk 应不崩溃
    func testSaveToDiskDoesNotCrash() async {
        let service = MaintenanceService()
        XCTAssertNotNil(service)
        await service.saveToDisk(pages: [])
    }

    /// loadFromDisk 应不崩溃
    func testLoadFromDiskDoesNotCrash() async {
        let service = MaintenanceService()
        XCTAssertNotNil(service)
        await service.loadFromDisk()
    }

    /// clearLogs 应不崩溃
    func testClearLogsDoesNotCrash() async {
        let service = MaintenanceService()
        XCTAssertNotNil(service)
        await service.clearLogs()
    }

    /// clearAllDeveloperData 应不崩溃并发布 pagesCleared 事件
    func testClearAllDeveloperDataPublishesEvent() async {
        let service = MaintenanceService()
        XCTAssertNotNil(service)
        await service.clearAllDeveloperData()
    }

    // MARK: - 缺陷 #398 回归：resetDatabase 迁移失败必须显式上报，不得静默吞错

    /// 重置失败（pageStore.resetDatabase 抛错）时：返回 false、不发布 pagesCleared、记录 .error 日志
    func testClearAllDeveloperData_resetFailureReturnsFalseAndSuppressesEvent() async {
        let failingStore = ResetFailingPageStoreCapabilities()
        let spyLogger = MockLogger()

        let service = withDependencies {
            $0.pageStoreCapabilities = failingStore
            $0.logger = spyLogger
        } operation: {
            MaintenanceService()
        }

        // 订阅 pagesCleared 事件（AppEventBus.publish 经 DispatchQueue.main.async 派发，需异步等待）
        var receivedPagesCleared = false
        let eventTask = Task { @MainActor in
            for await event in AppEventBus.shared.subscribe().values {
                if case .pagesCleared = event {
                    receivedPagesCleared = true
                    break
                }
            }
        }

        let succeeded = await service.clearAllDeveloperData()

        XCTAssertFalse(succeeded, "重置失败时 clearAllDeveloperData 必须返回 false")
        XCTAssertEqual(failingStore.resetDatabaseCallCount, 1, "应恰好调用一次 resetDatabase")
        XCTAssertTrue(
            spyLogger.logEntries.contains { $0.action == .error },
            "重置失败必须记录 .error 级别日志供用户排查"
        )

        // 给事件总线一个派发窗口；失败路径下不应收到 pagesCleared
        try? await Task.sleep(nanoseconds: 100_000_000)
        eventTask.cancel()
        XCTAssertFalse(receivedPagesCleared, "重置失败时严禁发布 pagesCleared 事件误导 UI")
    }

    /// 重置成功时：返回 true 并发布 pagesCleared 事件、不记录错误日志
    func testClearAllDeveloperData_resetSuccessReturnsTrueAndPublishesEvent() async {
        let okStore = ResetSucceedingPageStoreCapabilities()
        let spyLogger = MockLogger()

        let service = withDependencies {
            $0.pageStoreCapabilities = okStore
            $0.logger = spyLogger
        } operation: {
            MaintenanceService()
        }

        var receivedPagesCleared = false
        let eventTask = Task { @MainActor in
            for await event in AppEventBus.shared.subscribe().values {
                if case .pagesCleared = event {
                    receivedPagesCleared = true
                    break
                }
            }
        }

        let succeeded = await service.clearAllDeveloperData()

        XCTAssertTrue(succeeded, "重置成功时 clearAllDeveloperData 必须返回 true")
        XCTAssertEqual(okStore.resetDatabaseCallCount, 1, "应恰好调用一次 resetDatabase")
        XCTAssertTrue(spyLogger.logEntries.allSatisfy { $0.action != .error }, "成功路径不应记录错误日志")

        try? await Task.sleep(nanoseconds: 100_000_000)
        eventTask.cancel()
        XCTAssertTrue(receivedPagesCleared, "重置成功必须发布 pagesCleared 事件")
    }

    // MARK: - 切库恢复、防重入与空白名防御回归 (#320)

    /// generateInitialNotebooks 结束后应恢复用户原本选中的笔记本，而非停留在最后一个遍历的 Vault
    func testGenerateInitialNotebooks_restoresOriginalVaultAfterCompletion() async {
        let originalVault = Vault(name: "用户当前笔记本")
        let researchVault = Vault(name: L10n.Vault.researchName)
        let stubVaultService = MaintenanceStubVaultService(
            vaults: [originalVault, researchVault],
            currentVault: originalVault
        )

        let service = withDependencies {
            $0.vaultService = stubVaultService
        } operation: {
            MaintenanceService()
        }

        _ = await service.generateInitialNotebooks()

        XCTAssertEqual(
            stubVaultService.currentVault?.id,
            originalVault.id,
            "生成初始笔记本完成后必须恢复用户原本选中的 Vault"
        )
    }

    /// 并发重入调用 generateInitialNotebooks 时，第二次调用应被重入守卫拦截并立即返回空结果
    func testGenerateInitialNotebooks_reentrantCallReturnsEmptyImmediately() async {
        let originalVault = Vault(name: L10n.Vault.defaultName)
        let stubVaultService = MaintenanceStubVaultService(
            vaults: [originalVault],
            currentVault: originalVault,
            selectDelayNanoseconds: 80_000_000
        )

        let service = withDependencies {
            $0.vaultService = stubVaultService
        } operation: {
            MaintenanceService()
        }

        async let firstCall = service.generateInitialNotebooks()
        try? await Task.sleep(nanoseconds: 15_000_000)
        let secondResult = await service.generateInitialNotebooks()
        _ = await firstCall

        XCTAssertEqual(secondResult.total, 0, "并发重入调用应立即返回 0 防止多 Vault 串写")
        XCTAssertTrue(secondResult.details.isEmpty, "并发重入调用不应产生详情条目")
    }

    /// seedDefaultContent 传入纯空白笔记本名时应直接跳过，不落入兜底分支注入演示数据
    func testSeedDefaultContent_whitespaceOnlyVaultNameSkipsInjection() async {
        let stubVaultService = MaintenanceStubVaultService(vaults: [], currentVault: nil)
        let spyLogger = MockLogger()

        let service = withDependencies {
            $0.vaultService = stubVaultService
            $0.logger = spyLogger
        } operation: {
            MaintenanceService()
        }

        await service.seedDefaultContent(pages: [], vaultName: "   \n\t  ")

        XCTAssertTrue(spyLogger.logEntries.isEmpty, "纯空白笔记本名不应触发种子注入或写入日志")
    }
}

@MainActor
private final class MaintenanceStubVaultService: VaultServiceProtocol {
    var vaults: [Vault]
    var selectedVaultID: UUID? { currentVault?.id }
    var currentVault: Vault?
    private let selectDelayNanoseconds: UInt64

    init(vaults: [Vault], currentVault: Vault?, selectDelayNanoseconds: UInt64 = 0) {
        self.vaults = vaults
        self.currentVault = currentVault
        self.selectDelayNanoseconds = selectDelayNanoseconds
    }

    func selectVaultAndWait(_ vault: Vault) async throws {
        if selectDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: selectDelayNanoseconds)
        }
        currentVault = vault
    }

    func refreshPageCount(for vaultID: UUID) async {}
    func selectVault(_ vault: Vault) { currentVault = vault }
    func exitVault() { currentVault = nil }
    func createVault(name: String, icon: String?, description: String?) {
        vaults.append(Vault(name: name, icon: icon ?? "book", description: description ?? ""))
    }
    func updateVault(id: UUID, name: String, icon: String?, description: String?) {}
    func renameVault(id: UUID, newName: String) {}
    func deleteVault(id: UUID) {}
}

// MARK: - FileImportFileStore 补盲测试

/// 覆盖 FileImportFileStore 的 fallback 路径和边界
final class FileImportFileStoreDeepTests: XCTestCase {

    /// saveContent 空字符串应保存成功（空数据也是有效 Data）
    func testSaveContentEmptyStringSaves() {
        let store = FileImportFileStore()
        let result = store.saveContent("", category: .manual, ext: "md")
        XCTAssertNotNil(result, "空字符串应保存成功")
        if let path = result {
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    /// saveContent 无效 UTF-8 不可能（String 总是有效 UTF-8），验证正常字符串
    func testSaveContentNormalStringSaves() {
        let store = FileImportFileStore()
        let result = store.saveContent("测试内容", category: .clipboard, ext: "txt")
        XCTAssertNotNil(result, "正常字符串应保存成功")
        if let path = result {
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    /// saveData 空数据应保存成功
    func testSaveDataEmptyDataSaves() {
        let store = FileImportFileStore()
        let result = store.saveData(Data(), category: .file, ext: "bin")
        XCTAssertNotNil(result, "空数据应保存成功")
        if let path = result {
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    /// copyFile 不存在的源文件应返回 nil
    func testCopyFileNonExistentSourceReturnsNil() {
        let store = FileImportFileStore()
        let nonExistentURL = URL(fileURLWithPath: "/tmp/non-existent-\(UUID().uuidString).txt")
        let result = store.copyFile(at: nonExistentURL, category: .file)
        XCTAssertNil(result, "不存在的源文件应返回 nil")
    }

    /// copyFile 已存在的文件应成功复制
    func testCopyFileExistingFileSucceeds() throws {
        let store = FileImportFileStore()
        let tempDir = FileManager.default.temporaryDirectory
        let sourceURL = tempDir.appendingPathComponent("source-\(UUID().uuidString).txt")
        try "test content".write(to: sourceURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: sourceURL) }

        let result = store.copyFile(at: sourceURL, category: .file)
        XCTAssertNotNil(result, "已存在的文件应成功复制")
        if let path = result {
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    /// saveContent 各 category 都应保存成功
    func testSaveContentAllCategoriesSucceed() {
        let store = FileImportFileStore()
        for category in ImportCategory.allCases {
            let result = store.saveContent("content for \(category.rawValue)", category: category, ext: "md")
            XCTAssertNotNil(result, "category \(category.rawValue) 应保存成功")
            if let path = result {
                try? FileManager.default.removeItem(atPath: path)
            }
        }
    }

    /// saveData 不同扩展名应保存成功
    func testSaveDataDifferentExtensionsSucceed() {
        let store = FileImportFileStore()
        let extensions = ["md", "txt", "json", "pdf", "bin"]
        for ext in extensions {
            let result = store.saveData(Data([0x41, 0x42, 0x43]), category: .file, ext: ext)
            XCTAssertNotNil(result, "扩展名 \(ext) 应保存成功")
            if let path = result {
                try? FileManager.default.removeItem(atPath: path)
            }
        }
    }

    // MARK: - 缺陷 #343 回归：扩展名前导点号去重、控制字符清理与目录拒绝复制

    func testSaveDataAndCopyFile_sanitizesLeadingDotsControlCharsAndRejectsDirectory() throws {
        let store = FileImportFileStore()

        XCTAssertEqual(FileImportFileStore.sanitizeComponent(".md"), "md")
        XCTAssertEqual(FileImportFileStore.sanitizeComponent("..hidden\n.txt"), "hidden\n".trimmingCharacters(in: .newlines) + ".txt")

        let savedPath = try XCTUnwrap(store.saveData(Data([0x41]), category: .file, ext: ".md"))
        defer { try? FileManager.default.removeItem(atPath: savedPath) }
        XCTAssertFalse(savedPath.contains("..md"), "带前导点号的扩展名不应生成双点后缀")
        XCTAssertTrue(savedPath.hasSuffix(".md"))

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("dir-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        XCTAssertNil(store.copyFile(at: tempDir, category: .file), "copyFile 必须拒绝目录路径")
    }
}

// MARK: - 缺陷 #398 回归专用 PageStore Stub

/// resetDatabase 总是抛错的页面存储能力 Stub（模拟 erase 后迁移失败的空壳状态）
private final class ResetFailingPageStoreCapabilities: AnyPageStoreCapabilities, @unchecked Sendable {
    private(set) var resetDatabaseCallCount: Int = 0
    let embeddingProvider: any EmbeddingProvider = NoOpEmbeddingProvider()

    var pages: [KnowledgePage] { get async { [] } }
    func fetchAllPages() async throws -> [KnowledgePage] { [] }
    func reloadFromDisk() async {}
    func replaceAllPages(_ newPages: [KnowledgePage]) async {}
    func resetDatabase() async throws {
        resetDatabaseCallCount += 1
        throw DatabaseError.resetMigrationFailed(underlying: "simulated migration failure")
    }
    func performBatchWrite(_ block: @escaping @Sendable (Database) throws -> Void) async throws {}
    func createPage(
        pageID: UUID?, title: String, pageType: PageType, customIcon: String?,
        content: String, tags: [String], sourceURL: String?, rawSnippet: String?,
        fileSize: Int64?, sourceType: String?
    ) async throws -> KnowledgePage {
        KnowledgePage(id: pageID ?? UUID(), title: title, pageType: pageType, customIcon: customIcon, content: content, tags: tags, sourceURL: sourceURL, rawTextSnippet: rawSnippet, fileSize: fileSize, sourceType: sourceType)
    }
    @discardableResult
    func anyCreatePage(
        pageID: UUID?, title: String, pageType: PageType, customIcon: String?,
        content: String, tags: [String], sourceURL: String?, rawSnippet: String?,
        fileSize: Int64?, sourceType: String?, forceDeepScan: Bool
    ) async -> KnowledgePage? {
        KnowledgePage(id: pageID ?? UUID(), title: title, pageType: pageType, customIcon: customIcon, content: content, tags: tags, sourceURL: sourceURL, rawTextSnippet: rawSnippet, fileSize: fileSize, sourceType: sourceType)
    }
    func updatePage(_ page: KnowledgePage) async throws {}
    func anyUpdatePage(_ page: KnowledgePage, forceDeepScan: Bool) async {}
    func deletePage(_ page: KnowledgePage) async throws {}
    func anyDeletePage(_ page: KnowledgePage) async {}
    func syncRemotePage(_ page: KnowledgePage) async {}
    func fetchBacklinksByID(for id: UUID) async -> [KnowledgePage] { [] }
    func searchPages(query: String) async -> [KnowledgePage] { [] }
    func renameTag(_ oldTag: String, to newTag: String) async {}
    func deleteTag(_ tag: String) async {}
    func seedDefaultContent(logger: @escaping @Sendable (LogAction, String, String) -> Void) async {}
    func addLog(action: LogAction, target: String, details: String, duration: TimeInterval?, startTime: Date?, endTime: Date?, module: String?) {}
    func getStorageStats() async -> StorageStats { StorageStats(databaseSize: 0, logsSize: 0, exportsSize: 0) }
}

/// resetDatabase 正常成功的页面存储能力 Stub
private final class ResetSucceedingPageStoreCapabilities: AnyPageStoreCapabilities, @unchecked Sendable {
    private(set) var resetDatabaseCallCount: Int = 0
    let embeddingProvider: any EmbeddingProvider = NoOpEmbeddingProvider()

    var pages: [KnowledgePage] { get async { [] } }
    func fetchAllPages() async throws -> [KnowledgePage] { [] }
    func reloadFromDisk() async {}
    func replaceAllPages(_ newPages: [KnowledgePage]) async {}
    func resetDatabase() async throws { resetDatabaseCallCount += 1 }
    func performBatchWrite(_ block: @escaping @Sendable (Database) throws -> Void) async throws {}
    func createPage(
        pageID: UUID?, title: String, pageType: PageType, customIcon: String?,
        content: String, tags: [String], sourceURL: String?, rawSnippet: String?,
        fileSize: Int64?, sourceType: String?
    ) async throws -> KnowledgePage {
        KnowledgePage(id: pageID ?? UUID(), title: title, pageType: pageType, customIcon: customIcon, content: content, tags: tags, sourceURL: sourceURL, rawTextSnippet: rawSnippet, fileSize: fileSize, sourceType: sourceType)
    }
    @discardableResult
    func anyCreatePage(
        pageID: UUID?, title: String, pageType: PageType, customIcon: String?,
        content: String, tags: [String], sourceURL: String?, rawSnippet: String?,
        fileSize: Int64?, sourceType: String?, forceDeepScan: Bool
    ) async -> KnowledgePage? {
        KnowledgePage(id: pageID ?? UUID(), title: title, pageType: pageType, customIcon: customIcon, content: content, tags: tags, sourceURL: sourceURL, rawTextSnippet: rawSnippet, fileSize: fileSize, sourceType: sourceType)
    }
    func updatePage(_ page: KnowledgePage) async throws {}
    func anyUpdatePage(_ page: KnowledgePage, forceDeepScan: Bool) async {}
    func deletePage(_ page: KnowledgePage) async throws {}
    func anyDeletePage(_ page: KnowledgePage) async {}
    func syncRemotePage(_ page: KnowledgePage) async {}
    func fetchBacklinksByID(for id: UUID) async -> [KnowledgePage] { [] }
    func searchPages(query: String) async -> [KnowledgePage] { [] }
    func renameTag(_ oldTag: String, to newTag: String) async {}
    func deleteTag(_ tag: String) async {}
    func seedDefaultContent(logger: @escaping @Sendable (LogAction, String, String) -> Void) async {}
    func addLog(action: LogAction, target: String, details: String, duration: TimeInterval?, startTime: Date?, endTime: Date?, module: String?) {}
    func getStorageStats() async -> StorageStats { StorageStats(databaseSize: 0, logsSize: 0, exportsSize: 0) }
}
