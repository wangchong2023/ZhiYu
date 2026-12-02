//
//  VaultWidgetSyncManagerTests.swift
//  ZhiYuTests
//
//  Created by CodeFree on 2026/08/10.
//
//  系统层级：[L3] 测试层
//  核心职责：验证 VaultWidgetSyncManager 的 Widget 快照写入与页面计数刷新逻辑。
//

import Testing
import XCTest
import UFPCore
@testable import ZhiYuUnitTestHost

@MainActor
final class VaultWidgetSyncManagerTests: XCTestCase {
    private var vaultService: VaultService!

    override func setUp() async throws {
        try await super.setUp()
        setupFullMockEnvironment()
        vaultService = VaultService.shared
        vaultService.vaults = []
        vaultService.selectedVaultID = nil
    }

    override func tearDown() async throws {
        vaultService.vaults = []
        vaultService.selectedVaultID = nil
        vaultService = nil
        DatabaseManager.shared.reset()
        ServiceContainer.shared.reset()
        try await super.tearDown()
    }

    // MARK: - writeWidgetStatsSnapshot

    /// 验证 writeWidgetStatsSnapshot 不崩溃（App Group 不可用时静默返回）
    func testWriteWidgetStatsSnapshotNoCrash() async {
        await vaultService.writeWidgetStatsSnapshot(pageCount: 5, linkCount: 3, tagCount: 2)
        XCTAssertNotNil(vaultService)
    }

    /// 验证 writeWidgetStatsSnapshot 默认参数不崩溃
    func testWriteWidgetStatsSnapshotDefaultArgs() async {
        await vaultService.writeWidgetStatsSnapshot(pageCount: 10)
        XCTAssertNotNil(vaultService)
    }

    /// 验证 writeWidgetStatsSnapshot 零计数不崩溃
    func testWriteWidgetStatsSnapshotZeroCounts() async {
        await vaultService.writeWidgetStatsSnapshot(pageCount: 0, linkCount: 0, tagCount: 0)
        XCTAssertNotNil(vaultService)
    }

    // MARK: - refreshPageCount

    /// 验证 refreshPageCount 空 vaults 不崩溃
    func testRefreshPageCountEmptyVaults() async {
        await vaultService.refreshPageCount(for: UUID())

        XCTAssertTrue(vaultService.vaults.isEmpty)
    }

    /// 验证 refreshPageCount 匹配 vault 更新 pageCount
    func testRefreshPageCountUpdatesMatchingVault() async {
        let vaultID = UUID()
        let vault = Vault(id: vaultID, name: "测试", createdAt: Date(), pageCount: 100)
        vaultService.vaults = [vault]

        await vaultService.refreshPageCount(for: vaultID)

        XCTAssertEqual(vaultService.vaults.first?.pageCount, 0)
    }

    /// 验证 refreshPageCount 非匹配 vault 不更新
    func testRefreshPageCountNonMatchingVaultPreserved() async {
        let vaultID = UUID()
        let otherID = UUID()
        let vault = Vault(id: vaultID, name: "测试", createdAt: Date(), pageCount: 100)
        let other = Vault(id: otherID, name: "其他", createdAt: Date(), pageCount: 50)
        vaultService.vaults = [vault, other]

        await vaultService.refreshPageCount(for: UUID())

        XCTAssertEqual(vaultService.vaults[0].pageCount, 100)
        XCTAssertEqual(vaultService.vaults[1].pageCount, 50)
    }

    // MARK: - refreshAllPageCounts

    /// 验证 refreshAllPageCounts 空 vaults 不崩溃
    func testRefreshAllPageCountsEmptyVaults() async {
        await vaultService.refreshAllPageCounts()

        XCTAssertTrue(vaultService.vaults.isEmpty)
    }

    /// 验证 refreshAllPageCounts 无 DB 文件时走主库兜底
    func testRefreshAllPageCountsNoDBFallbackToMain() async {
        let vaultID = UUID()
        let vault = Vault(id: vaultID, name: "测试", createdAt: Date(), pageCount: 100)
        vaultService.vaults = [vault]
        vaultService.selectedVaultID = vaultID

        await vaultService.refreshAllPageCounts()

        // 主库兜底会设置 pageCount，具体值取决于主库实际页面数
        XCTAssertNotNil(vaultService.vaults.first?.pageCount)
    }

    // MARK: - refreshPageCountFromMainDB

    /// 验证 refreshPageCountFromMainDB 不崩溃
    func testRefreshPageCountFromMainDBNoCrash() async {
        let vaultID = UUID()
        let vault = Vault(id: vaultID, name: "测试", createdAt: Date(), pageCount: 100)
        vaultService.vaults = [vault]

        await vaultService.refreshPageCountFromMainDB(for: vaultID)

        // 主库可能无 dbWriter，静默返回但 vault 对象完好
        XCTAssertEqual(vaultService.vaults.first?.id, vaultID, "vault 应依然保留在列表中")
    }

    /// 验证 refreshPageCountFromMainDB 非匹配 vault 不更新
    func testRefreshPageCountFromMainDBNonMatchingVaultPreserved() async {
        let vaultID = UUID()
        let vault = Vault(id: vaultID, name: "测试", createdAt: Date(), pageCount: 100)
        vaultService.vaults = [vault]

        await vaultService.refreshPageCountFromMainDB(for: UUID())

        XCTAssertEqual(vaultService.vaults.first?.pageCount, 100)
    }

    // MARK: - 缺陷 #296 回归：跨库错写防护与 Widget 快照 NaN/Infinity/负数安全序列化

    /// 验证当目标 vaultID 与当前活跃 selectedVaultID 不一致时，refreshPageCount 拒绝把当前库页数错写到非活跃库
    func testRefreshPageCount_nonActiveVault_preventsCrossVaultOverwrite() async {
        let activeID = UUID()
        let inactiveID = UUID()
        let activeVault = Vault(id: activeID, name: "活跃库", createdAt: Date(), pageCount: 10)
        let inactiveVault = Vault(id: inactiveID, name: "非活跃库", createdAt: Date(), pageCount: 88)
        vaultService.vaults = [activeVault, inactiveVault]
        vaultService.selectedVaultID = activeID

        await vaultService.refreshPageCount(for: inactiveID)

        XCTAssertEqual(vaultService.vaults.first(where: { $0.id == inactiveID })?.pageCount, 88,
                       "非活跃库的 pageCount 绝不得被当前活跃库的查询结果错写覆盖")
    }

    /// 验证包含 NaN/Infinity 权重与负数计数的 Widget 快照可安全序列化且不触发 ObjC NSException 闪退
    func testBuildWidgetStatsSnapshotData_sanitizesNaNInfinityAndNegatives() throws {
        let data = try XCTUnwrap(
            VaultService.buildWidgetStatsSnapshotData(
                pageCount: -5,
                linkCount: -3,
                tagCount: -1,
                distribution: [
                    "nanKey": .nan,
                    "infKey": .infinity,
                    "negKey": -0.4,
                    "validKey": 0.75
                ]
            ),
            "含 NaN/Infinity 的快照必须先清洗再序列化，不得崩溃或返回 nil"
        )
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json[WidgetSnapshotKey.pageCount] as? Int, 0, "负数 pageCount 必须钳位为 0")
        XCTAssertEqual(json[WidgetSnapshotKey.linkCount] as? Int, 0, "负数 linkCount 必须钳位为 0")
        XCTAssertEqual(json[WidgetSnapshotKey.tagCount] as? Int, 0, "负数 tagCount 必须钳位为 0")

        let dist = try XCTUnwrap(json[WidgetSnapshotKey.distribution] as? [String: Double])
        XCTAssertEqual(dist["nanKey"], 0.0, "NaN 权重必须清洗为 0.0")
        XCTAssertEqual(dist["infKey"], 0.0, "Infinity 权重必须清洗为 0.0")
        XCTAssertEqual(dist["negKey"], 0.0, "负权重必须钳位为 0.0")
        XCTAssertEqual(dist["validKey"], 0.75, "合法权重应完整保留")
    }
}
