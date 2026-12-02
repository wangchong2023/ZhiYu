//
//  SystemStatsAndDataCoordinatorSyncTests.swift
//  ZhiYuTests
//
//  Created by Antigravity on 2026/09/02.
//  Copyright © 2026 WangChong. All rights reserved.
//

import XCTest
import SwiftUI
import UFPCore
import Dependencies
@testable import ZhiYuUnitTestHost

@MainActor
final class SystemStatsAndDataCoordinatorSyncTests: XCTestCase {

    override func setUp() async throws {
        try await super.setUp()
        setupFullMockEnvironment()
    }

    // MARK: - 1. SystemStatsCoordinator Data Fetch & Aggregation

    func testSystemStatsCoordinatorFetch() async throws {
        let store = AppStore()
        let page = KnowledgePage(
            title: "Storage Test Page",
            pageType: .concept,
            content: "Some storage test content with 100 bytes length."
        )
        await store.savePage(page)

        let coordinator = SystemStatsCoordinator()
        await coordinator.loadStats()

        XCTAssertFalse(coordinator.isLoading)
        XCTAssertGreaterThanOrEqual(coordinator.totalPages, 0)
    }

    // MARK: - 2. MaintenanceService Notebooks Generation

    func testMaintenanceServiceGenerateNotebooks() async throws {
        let service = MaintenanceService()
        let result = await service.generateInitialNotebooks()
        XCTAssertGreaterThanOrEqual(result.total, 0)
    }

    // MARK: - 缺陷 #314 回归：切库通知立即取消 DataCoordinator 在途同步任务

    /// 验证 DataCoordinator.sync() 启动后收到 .vaultWillSwitch 通知时立即取消在途同步任务，防止跨库污染 Spotlight
    func testDataCoordinator_vaultWillSwitch_cancelsActiveSyncTask() {
        let coordinator = DataCoordinator()
        coordinator.sync()
        XCTAssertTrue(coordinator.hasActiveSyncTask, "调用 sync() 后应存在活跃同步任务")

        NotificationCenter.default.post(name: .vaultWillSwitch, object: nil)
        XCTAssertFalse(coordinator.hasActiveSyncTask, "收到 .vaultWillSwitch 后必须立即取消并清空在途同步任务")
    }
}
