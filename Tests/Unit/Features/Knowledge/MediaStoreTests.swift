//
//  MediaStoreTests.swift
//  ZhiYuTests
//
//  Created by Antigravity on 2026/08/09.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层测试
//  核心职责：验证 MediaStore 的附件保存（MD5 命名）、读取、删除与目录自动创建逻辑。
//

import XCTest
import CryptoKit
@testable import ZhiYuUnitTestHost

final class MediaStoreTests: XCTestCase {

    /// 临时 vault 根目录
    private var tempDir: URL!

    /// 被测 MediaStore
    private var mediaStore: MediaStore!

    override func setUp() async throws {
        try await super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        mediaStore = MediaStore(vaultURL: tempDir)
    }

    override func tearDown() async throws {
        if let tempDir, FileManager.default.fileExists(atPath: tempDir.path) {
            try? FileManager.default.removeItem(at: tempDir)
        }
        tempDir = nil
        mediaStore = nil
        try await super.tearDown()
    }

    // MARK: - 初始化与目录创建

    /// 验证 init 自动创建 Attachments 子目录
    func testInitCreatesAttachmentsDirectory() {
        let attachmentsURL = tempDir.appendingPathComponent("Attachments", isDirectory: true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: attachmentsURL.path),
                      "init 应自动创建 Attachments 目录")
    }

    /// 验证 attachmentsDirectoryURL 指向正确子目录
    func testAttachmentsDirectoryURL() {
        let expected = tempDir.appendingPathComponent("Attachments", isDirectory: true)
        XCTAssertEqual(mediaStore.attachmentsDirectoryURL, expected)
    }

    /// 验证 vaultURL 属性正确存储
    func testVaultURLStored() {
        XCTAssertEqual(mediaStore.vaultURL, tempDir)
    }

    // MARK: - saveMedia

    /// 验证 saveMedia 返回 MD5 命名的文件名
    func testSaveMediaReturnsMD5FileName() throws {
        let data = Data("测试内容".utf8)
        let fileName = try mediaStore.saveMedia(data: data, fileExtension: "txt")

        // 手动计算预期 MD5
        let expectedHash = Insecure.MD5.hash(data: data)
            .map { String(format: "%02hhx", $0) }.joined()
        XCTAssertEqual(fileName, "\(expectedHash).txt", "文件名应为 MD5 哈希 + 扩展名")
    }

    /// 验证 saveMedia 扩展名转小写
    func testSaveMediaLowercasesExtension() throws {
        let data = Data("test".utf8)
        let fileName = try mediaStore.saveMedia(data: data, fileExtension: "PNG")
        XCTAssertTrue(fileName.hasSuffix(".png"), "扩展名应转小写")
    }

    /// 验证 saveMedia 物理写入文件
    func testSaveMediaWritesFile() throws {
        let data = Data("物理写入测试".utf8)
        let fileName = try mediaStore.saveMedia(data: data, fileExtension: "md")

        let fileURL = mediaStore.attachmentsDirectoryURL.appendingPathComponent(fileName)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path), "文件应被物理写入")

        let written = try Data(contentsOf: fileURL)
        XCTAssertEqual(written, data, "写入内容应与输入一致")
    }

    /// 验证相同内容 saveMedia 返回相同文件名（去重）
    func testSaveMediaSameContentReturnsSameFileName() throws {
        let data = Data("相同内容".utf8)
        let name1 = try mediaStore.saveMedia(data: data, fileExtension: "txt")
        let name2 = try mediaStore.saveMedia(data: data, fileExtension: "txt")
        XCTAssertEqual(name1, name2, "相同内容应返回相同文件名（MD5 去重）")
    }

    /// 验证不同内容 saveMedia 返回不同文件名
    func testSaveMediaDifferentContentReturnsDifferentFileName() throws {
        let name1 = try mediaStore.saveMedia(data: Data("内容1".utf8), fileExtension: "txt")
        let name2 = try mediaStore.saveMedia(data: Data("内容2".utf8), fileExtension: "txt")
        XCTAssertNotEqual(name1, name2, "不同内容应返回不同文件名")
    }

    // MARK: - loadMedia

    /// 验证 loadMedia 读取已保存的文件
    func testLoadMediaReadsSavedFile() throws {
        let originalData = Data("读取测试".utf8)
        let fileName = try mediaStore.saveMedia(data: originalData, fileExtension: "txt")

        let loaded = try mediaStore.loadMedia(fileName: fileName)
        XCTAssertEqual(loaded, originalData, "读取内容应与保存内容一致")
    }

    /// 验证 loadMedia 不存在文件抛错
    func testLoadMediaNonExistentThrows() {
        XCTAssertThrowsError(try mediaStore.loadMedia(fileName: "nonexistent.png")) { error in
            XCTAssertNotNil(error, "读取不存在的文件应抛错")
        }
    }

    // MARK: - deleteMedia

    /// 验证 deleteMedia 删除已保存的文件
    func testDeleteMediaRemovesFile() throws {
        let data = Data("删除测试".utf8)
        let fileName = try mediaStore.saveMedia(data: data, fileExtension: "txt")

        let fileURL = mediaStore.attachmentsDirectoryURL.appendingPathComponent(fileName)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path), "前置：文件应存在")

        try mediaStore.deleteMedia(fileName: fileName)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path), "删除后文件不应存在")
    }

    /// 验证 deleteMedia 不存在文件不抛错（静默）
    func testDeleteMediaNonExistentNoThrow() {
        XCTAssertNoThrow(try mediaStore.deleteMedia(fileName: "nonexistent.png"),
                         "删除不存在的文件不应抛错")
    }

    // MARK: - 完整循环

    /// 验证 save → load → delete 完整循环
    func testSaveLoadDeleteCycle() throws {
        let data = Data("完整循环测试内容".utf8)

        // Save
        let fileName = try mediaStore.saveMedia(data: data, fileExtension: "json")
        XCTAssertFalse(fileName.isEmpty)

        // Load
        let loaded = try mediaStore.loadMedia(fileName: fileName)
        XCTAssertEqual(loaded, data)

        // Delete
        try mediaStore.deleteMedia(fileName: fileName)

        // 再读应失败
        XCTAssertThrowsError(try mediaStore.loadMedia(fileName: fileName))
    }

    // MARK: - 安全边界（缺陷 #162：路径穿越读/删/写防护）

    /// 验证 loadMedia 与 deleteMedia 拦截 `../`、`/`、`\`、`.`、空字符串等路径穿越输入，不泄露也不误删 Vault 根目录文件
    func testPathTraversalBlockedForLoadAndDelete() throws {
        // 在 Vault 根目录放置一个敏感哨兵文件（位于 Attachments 目录之外）
        let sentinelURL = tempDir.appendingPathComponent("vault_secret.sqlite")
        let sentinelData = Data("SENSITIVE_VAULT_DATA".utf8)
        try sentinelData.write(to: sentinelURL)

        let maliciousNames = [
            "../vault_secret.sqlite",
            "../../etc/passwd",
            ".",
            "..",
            "",
            "   ",
            "sub/file.png",
            "sub\\file.png"
        ]

        for badName in maliciousNames {
            XCTAssertThrowsError(try mediaStore.loadMedia(fileName: badName), "loadMedia 应拦截非法路径: \(badName)")
            XCTAssertThrowsError(try mediaStore.deleteMedia(fileName: badName), "deleteMedia 应拦截非法路径: \(badName)")
        }

        // 哨兵文件与 Attachments 目录必须完好无损
        XCTAssertTrue(FileManager.default.fileExists(atPath: sentinelURL.path), "Vault 根目录哨兵文件不得被越权删除")
        XCTAssertTrue(FileManager.default.fileExists(atPath: mediaStore.attachmentsDirectoryURL.path), "Attachments 目录不得被 `.` 或空路径删除")
    }

    /// 验证 saveMedia 清洗恶意扩展名（含 `../` 或空扩展名不拼尾随点）
    func testSaveMediaSanitizesMaliciousExtension() throws {
        let data = Data("safe_payload".utf8)

        let traversalName = try mediaStore.saveMedia(data: data, fileExtension: "../evil/png")
        XCTAssertFalse(traversalName.contains("/"), "清洗后的文件名不得包含斜杠")
        XCTAssertFalse(traversalName.contains(".."), "清洗后的文件名不得包含父目录穿越")
        XCTAssertTrue(traversalName.hasSuffix(".evilpng"))

        let emptyExtName = try mediaStore.saveMedia(data: data, fileExtension: "   ")
        XCTAssertFalse(emptyExtName.hasSuffix("."), "空扩展名不得生成尾随点")
    }

    // MARK: - 缺陷 #311 回归：附件目录被删后 saveMedia 自动重建 & 拦截前导点/控制字符

    /// 验证运行期 Attachments 目录被外部删除后，saveMedia 能自动重建目录并成功落盘
    func testSaveMedia_recreatesAttachmentsDirectoryIfDeletedAtRuntime() throws {
        try FileManager.default.removeItem(at: mediaStore.attachmentsDirectoryURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: mediaStore.attachmentsDirectoryURL.path))

        let payload = Data("recovered_media".utf8)
        let fileName = try mediaStore.saveMedia(data: payload, fileExtension: "bin")
        let loaded = try mediaStore.loadMedia(fileName: fileName)
        XCTAssertEqual(loaded, payload, "目录被删后 saveMedia 必须自动重建目录并完整落盘")
    }

    /// 验证 loadMedia / deleteMedia 拦截前导点隐藏文件与控制字符文件名
    func testLoadAndDeleteMedia_rejectsHiddenFilesAndControlCharacters() {
        let invalidNames = [".hidden", ".DS_Store", "file\tname.png", "file\u{0007}.png"]
        for name in invalidNames {
            XCTAssertThrowsError(try mediaStore.loadMedia(fileName: name), "loadMedia 必须拦截隐藏/控制字符文件名: \(name)")
            XCTAssertThrowsError(try mediaStore.deleteMedia(fileName: name), "deleteMedia 必须拦截隐藏/控制字符文件名: \(name)")
        }
    }
}
