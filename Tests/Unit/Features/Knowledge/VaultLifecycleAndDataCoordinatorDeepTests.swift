//
//  VaultLifecycleAndDataCoordinatorDeepTests.swift
//  ZhiYuTests
//
//  Created by Antigravity on 2026/09/01.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Unit] 单元测试层
//  核心职责：深度测试 VaultService 多保险库生命周期管理、物理路径生成、
//           元数据持久化与退出切换状态机。
//

import XCTest
import SwiftUI
import Dependencies
import UFPCore
import UFPStorage
@testable import ZhiYuUnitTestHost

@MainActor
final class VaultLifecycleAndCoordinatorDeepTests: XCTestCase {

    override func setUp() async throws {
        try await super.setUp()
        setupFullMockEnvironment()
    }

    // MARK: - 1. Vault 物理路径生成测试

    func testVaultService_GetVaultDatabaseURL() {
        let service = VaultService.shared
        let vaultID = UUID()
        let url = service.getVaultDatabaseURL(for: vaultID)

        XCTAssertTrue(url.path.contains("Vaults"))
        XCTAssertTrue(url.path.contains(vaultID.uuidString))
        XCTAssertTrue(url.lastPathComponent.hasSuffix(".sqlite3"))
    }

    // MARK: - 2. 保险库创建、更新与选择状态机测试

    func testVaultService_CreateUpdateAndSelectLifecycle() async {
        let service = VaultService.shared

        // 1. 创建新保险库
        service.createVault(name: "深度学习研究库", icon: "brain.head.profile", description: "关于神经网络的笔记")
        guard let created = service.vaults.first(where: { $0.name == "深度学习研究库" }) else {
            XCTFail("应当成功创建并添加到列表")
            return
        }
        XCTAssertEqual(created.icon, "brain.head.profile")
        XCTAssertEqual(created.description, "关于神经网络的笔记")

        // 2. 选择当前保险库
        service.selectVault(created)
        XCTAssertEqual(service.selectedVaultID, created.id)
        XCTAssertEqual(service.currentVault?.name, "深度学习研究库")

        // 3. 更新保险库配置
        service.updateVault(id: created.id, name: "深度学习前沿库", icon: "sparkles", description: "更新后的描述")
        XCTAssertEqual(service.currentVault?.name, "深度学习前沿库")
        XCTAssertEqual(service.currentVault?.icon, "sparkles")

        // 4. 退出保险库
        service.exitVault()
        XCTAssertNil(service.selectedVaultID)
        XCTAssertNil(service.currentVault)
    }

    // MARK: - 3. 保险库冷启动热恢复与默认演示库测试

    func testVaultService_AutoRestoreAndBuildDemoVaults() {
        let service = VaultService.shared
        let demoVaults = service.buildDefaultDemoVaults()
        XCTAssertEqual(demoVaults.count, 2)

        let fallbackVaults = service.buildFallbackDemoVaults()
        XCTAssertEqual(fallbackVaults.count, 2)

        // 模拟偏好恢复
        guard let first = demoVaults.first else { return }
        service.vaults = demoVaults
        service.keyStore?.set(first.id.uuidString, forKey: AppConstants.Keys.Storage.vaultsSelectedID)

        service.autoRestoreActiveVault()
        XCTAssertEqual(service.selectedVaultID, first.id)
    }

    // MARK: - 4. 缺陷 #129 回归：空白笔记本名称创建与重命名防护

    func testVaultLifecycle_BlankNameFallsBackOrIgnoredSafely() {
        let service = VaultService.shared
        let initialCount = service.vaults.count

        service.createVault(name: "   \n  ")
        XCTAssertEqual(service.vaults.count, initialCount + 1)
        guard let created = service.vaults.last else {
            XCTFail("应成功创建兜底命名笔记本"); return
        }
        XCTAssertEqual(created.name, L10n.Vault.defaultName)

        service.renameVault(id: created.id, newName: "   ")
        XCTAssertEqual(service.vaults.first(where: { $0.id == created.id })?.name, L10n.Vault.defaultName, "纯空白名称不得覆盖原笔记本名")

        service.updateVault(id: created.id, name: "   ", icon: "book", description: "desc")
        XCTAssertEqual(service.vaults.first(where: { $0.id == created.id })?.name, L10n.Vault.defaultName)
    }

    // MARK: - 5. 缺陷 #215 回归：快速连续切库与切库后立即退出不得发生 ABA 竞态回写

    @MainActor
    private final class RecordingVaultDatabaseSwitcher: VaultDatabaseSwitcher {
        var switchedVaultIDs: [UUID] = []
        var releaseCount: Int = 0
        var failFirstSwitchWithForbidden = false
        var shouldSucceedResign = true
        var resignCallCount = 0

        func switchDatabase(to vaultID: UUID, at _: URL) async throws {
            switchedVaultIDs.append(vaultID)
            if failFirstSwitchWithForbidden {
                failFirstSwitchWithForbidden = false
                throw NSError(
                    domain: "DatabaseManager",
                    code: SystemConstants.HTTPStatusCode.forbidden
                )
            }
        }

        func releaseDatabaseConnection() {
            releaseCount += 1
        }

        func countPagesInCurrentVault() async throws -> Int { 0 }

        func countPages(at _: URL) async throws -> Int { 0 }

        func resignDatabaseIfHealthy(at _: URL) async -> Bool {
            resignCallCount += 1
            return shouldSucceedResign
        }
    }

    func testSelectVault_rapidSwitchAndImmediateExitCancelsStaleSwitch() async {
        let switcher = RecordingVaultDatabaseSwitcher()
        ServiceContainer.shared.register(switcher, for: (any VaultDatabaseSwitcher).self)

        let service = VaultService.shared
        let vaultA = Vault(id: UUID(), name: "VaultA", createdAt: Date(), updatedAt: Date(), pageCount: 0, themePayload: nil)
        let vaultB = Vault(id: UUID(), name: "VaultB", createdAt: Date(), updatedAt: Date(), pageCount: 0, themePayload: nil)
        service.vaults = [vaultA, vaultB]

        // 1. 快速连切 A -> B：A 的异步切库任务应被立即取消，最终仅切换到 B
        service.selectVault(vaultA)
        service.selectVault(vaultB)
        await service.activeSwitchTask?.value

        XCTAssertEqual(service.selectedVaultID, vaultB.id)
        XCTAssertEqual(switcher.switchedVaultIDs, [vaultB.id], "过时的 VaultA 切库任务必须被取消，不得发生乱序切换")

        // 2. 切库后立即退出：挂起切库任务应被取消，不得在退出后重新切回
        switcher.switchedVaultIDs.removeAll()
        service.selectVault(vaultA)
        service.exitVault()
        try? await Task.sleep(for: .milliseconds(50))

        XCTAssertNil(service.selectedVaultID)
        XCTAssertTrue(switcher.switchedVaultIDs.isEmpty, "exitVault 之后不得触发已取消的切库回调")
        XCTAssertGreaterThanOrEqual(switcher.releaseCount, 1)
    }

    // MARK: - 6. 回归测试：历史健康库签名缺失/漂移触发 403 时自动补签并重试

    func testSelectVault_forbiddenLegacyHealthyDBResignsAndRetries() async throws {
        // 等待 setupFullMockEnvironment() 内触发的异步 loadVaults 任务收敛，避免竞态覆写 selectedVaultID
        try? await Task.sleep(for: .milliseconds(100))
        let service = VaultService.shared
        await service.activeSwitchTask?.value

        let switcher = RecordingVaultDatabaseSwitcher()
        switcher.failFirstSwitchWithForbidden = true
        switcher.shouldSucceedResign = true
        ServiceContainer.shared.register(switcher, for: (any VaultDatabaseSwitcher).self)

        let vault = Vault(id: UUID(), name: "知识图谱", createdAt: Date(), updatedAt: Date(), pageCount: 18, themePayload: nil)
        service.vaults = [vault]

        try await service.selectVaultAndWait(vault)

        XCTAssertEqual(switcher.resignCallCount, 1, "首次切库遇到 403 签名校验失败时应校验健康度并自动补签")
        XCTAssertEqual(switcher.switchedVaultIDs, [vault.id, vault.id], "补签成功后应立即重试切库一次")

        // 损坏文件（resign 返回 false）不得重试且必须向上抛错
        switcher.switchedVaultIDs.removeAll()
        switcher.resignCallCount = 0
        switcher.failFirstSwitchWithForbidden = true
        switcher.shouldSucceedResign = false

        do {
            try await service.selectVaultAndWait(vault)
            XCTFail("损坏数据库在补签失败后不应切库成功")
        } catch let error as NSError {
            XCTAssertEqual(error.code, SystemConstants.HTTPStatusCode.forbidden)
            XCTAssertEqual(switcher.resignCallCount, 1)
            XCTAssertEqual(switcher.switchedVaultIDs.count, 1)
        }
    }

    // MARK: - 7. 回归测试：App Group 目录只读探测与整套库文件兜底复制

    func testAppEnvironment_readOnlyDirectoryDetectionAndCompanionCopy() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("ZhiYuEnvProbe_\(UUID().uuidString)")
        let readOnlyDir = root.appendingPathComponent("ReadOnlySource")
        let destDir = root.appendingPathComponent("WritableDest")
        try fm.createDirectory(at: readOnlyDir, withIntermediateDirectories: true)
        defer {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: readOnlyDir.path)
            try? fm.removeItem(at: root)
        }

        let sourceDB = readOnlyDir.appendingPathComponent("global.sqlite3")
        let sourceWAL = URL(fileURLWithPath: sourceDB.path + "-wal")
        try Data("primary".utf8).write(to: sourceDB)
        try Data("wal-data".utf8).write(to: sourceWAL)

        XCTAssertTrue(AppEnvironment.isDirectoryWritable(readOnlyDir, fileManager: fm))
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: readOnlyDir.path)
        XCTAssertFalse(AppEnvironment.isDirectoryWritable(readOnlyDir, fileManager: fm), "只读目录必须被识别为不可写以触发回退")

        let destDB = destDir.appendingPathComponent("global.sqlite3")
        let destWAL = URL(fileURLWithPath: destDB.path + "-wal")
        AppEnvironment.copyDatabaseFilesIfNeeded(from: sourceDB, to: destDB, fileManager: fm)

        XCTAssertTrue(fm.fileExists(atPath: destDB.path))
        XCTAssertTrue(fm.fileExists(atPath: destWAL.path))
        XCTAssertEqual(try Data(contentsOf: destWAL), Data("wal-data".utf8))
    }
}
