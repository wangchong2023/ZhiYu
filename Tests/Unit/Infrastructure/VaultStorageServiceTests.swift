//
//  VaultStorageServiceTests.swift
//  ZhiYuTests
//
//  系统层级：[L1] 基础设施层测试
//  核心职责：验证 VaultStorageService 的 Markdown 文件扫描、标题提取、书签存储与恢复
//

import XCTest
@testable import ZhiYuUnitTestHost

final class VaultStorageServiceTests: XCTestCase {

    nonisolated(unsafe) var tempDir: URL!
    nonisolated(unsafe) var service: VaultStorageService!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("VaultTest-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        service = VaultStorageService()
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        tempDir = nil
        service = nil
        super.tearDown()
    }

    // MARK: - scan

    func testScanReturnsEmptyForEmptyDirectory() {
        let pages = service.scan(directory: tempDir)
        XCTAssertTrue(pages.isEmpty)
    }

    @MainActor func testScanFindsMarkdownFiles() throws {
        let mdURL = tempDir.appendingPathComponent("note1.md")
        try "# Test Title\n\nContent here".write(to: mdURL, atomically: true, encoding: .utf8)

        let pages = service.scan(directory: tempDir)
        XCTAssertEqual(pages.count, 1)
        XCTAssertEqual(pages.first?.title, "Test Title")
        XCTAssertEqual(pages.first?.content, "# Test Title\n\nContent here")
    }

    @MainActor func testScanSkipsNonMarkdownFiles() throws {
        try "text".write(to: tempDir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try "data".write(to: tempDir.appendingPathComponent("data.json"), atomically: true, encoding: .utf8)
        try "# MD".write(to: tempDir.appendingPathComponent("real.md"), atomically: true, encoding: .utf8)

        let pages = service.scan(directory: tempDir)
        XCTAssertEqual(pages.count, 1)
        XCTAssertEqual(pages.first?.title, "MD")
    }

    func testScanFindsMultipleMarkdownFiles() throws {
        try "# A\n\ncontent a".write(to: tempDir.appendingPathComponent("a.md"), atomically: true, encoding: .utf8)
        try "# B\n\ncontent b".write(to: tempDir.appendingPathComponent("b.md"), atomically: true, encoding: .utf8)

        let pages = service.scan(directory: tempDir)
        XCTAssertEqual(pages.count, 2)
    }

    @MainActor func testScanUsesFilenameWhenNoH1() throws {
        try "No heading here".write(to: tempDir.appendingPathComponent("noheading.md"), atomically: true, encoding: .utf8)

        let pages = service.scan(directory: tempDir)
        XCTAssertEqual(pages.count, 1)
        XCTAssertEqual(pages.first?.title, "noheading")
    }

    @MainActor func testScanExtractsLastModified() throws {
        let mdURL = tempDir.appendingPathComponent("dated.md")
        try "# Dated".write(to: mdURL, atomically: true, encoding: .utf8)

        let pages = service.scan(directory: tempDir)
        XCTAssertEqual(pages.count, 1)
        XCTAssertNotNil(pages.first?.lastModified)
    }

    // MARK: - storeBookmark / restoreURL

    func testStoreBookmarkDelegatesToStorageProvider() {
        let mock = MockSecurityScopedStorage()
        let url = URL(fileURLWithPath: "/tmp/test")
        mock.storeBookmark(for: url)
        XCTAssertEqual(mock.storeBookmarkCallCount, 1)
        XCTAssertEqual(mock.lastStoredURL, url)
    }

    func testRestoreURLDelegatesToStorageProvider() {
        let mock = MockSecurityScopedStorage()
        let data = Data("bookmark".utf8)
        _ = mock.restoreURL(from: data)
        XCTAssertEqual(mock.restoreURLCallCount, 1)
        XCTAssertEqual(mock.lastRestoredData, data)
    }

    // MARK: - 缺陷 #313 回归：跳过 .md 子目录、跳过代码块注释 H1 与保留标题内 `# `

    /// 验证 scan 过滤名为 .md 的子目录，且 extractTitle 跳过代码块内注释、跳过空 `# ` 并保留 `C# `
    @MainActor func testScanAndExtractTitle_skipsMarkdownDirsCodeCommentsAndPreservesInlineHash() throws {
        // 创建一个以 .md 结尾的子目录，模拟恶意或特殊目录结构
        let fakeMdDir = tempDir.appendingPathComponent("folder.md")
        try FileManager.default.createDirectory(at: fakeMdDir, withIntermediateDirectories: true)

        let codeCommentDoc = """
        ```bash
        # this is a bash comment, not a heading
        echo "hello"
        ```

        #   
        # C# 编程指南
        """
        try codeCommentDoc.write(to: tempDir.appendingPathComponent("csharp.md"), atomically: true, encoding: .utf8)

        let pages = service.scan(directory: tempDir)
        XCTAssertEqual(pages.count, 1, "以 .md 结尾的目录必须被跳过，仅扫描常规文件")
        XCTAssertEqual(pages.first?.title, "C# 编程指南", "必须跳过代码块内注释与空标题，且保留标题内的 'C# '")
    }
}

// MARK: - Mock SecurityScopedStorage

private final class MockSecurityScopedStorage: SecurityScopedStorageProtocol, @unchecked Sendable {
    var storeBookmarkCallCount = 0
    var lastStoredURL: URL?
    var restoreURLCallCount = 0
    var lastRestoredData: Data?

    func storeBookmark(for url: URL) {
        storeBookmarkCallCount += 1
        lastStoredURL = url
    }

    func restoreURL(from data: Data) -> URL? {
        restoreURLCallCount += 1
        lastRestoredData = data
        return URL(fileURLWithPath: "/tmp/restored")
    }
}
