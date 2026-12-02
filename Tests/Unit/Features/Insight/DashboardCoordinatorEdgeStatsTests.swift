//
//  DashboardCoordinatorEdgeStatsTests.swift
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
final class DashboardCoordinatorEdgeStatsTests: XCTestCase {

    override func setUp() async throws {
        try await super.setUp()
        setupFullMockEnvironment()
    }

    // MARK: - 1. Empty State Stats & Tag Aggregation

    func testDashboardCoordinatorEmptyState() async throws {
        let store = AppStore()
        let coordinator = DashboardCoordinator()
        await coordinator.calculateStats(store: store)

        XCTAssertEqual(coordinator.totalLinks, 0)
        XCTAssertTrue(coordinator.densityData.isEmpty)

        coordinator.updateTags(store: store)
        XCTAssertTrue(coordinator.tags.isEmpty)
    }

    // MARK: - 2. Self-Loop & Multi-Link Graph Density Calculation

    func testDashboardCoordinatorGraphDensityWithSelfLoops() async throws {
        let store = AppStore()
        let coordinator = DashboardCoordinator()

        // 构造含自环引用与复杂拓扑的知识页面
        let page1 = KnowledgePage(
            title: "Hub Page",
            pageType: .concept,
            content: "Links to [[Hub Page]], [[Leaf A]], [[Leaf B]] and [[Leaf C]]",
            tags: ["Architecture", "Core"]
        )
        let page2 = KnowledgePage(
            title: "Leaf A",
            pageType: .concept,
            content: "Links back to [[Hub Page]]",
            tags: ["Architecture"]
        )
        let page3 = KnowledgePage(
            title: "Leaf B",
            pageType: .concept,
            content: "Isolated links",
            tags: ["Unrelated"]
        )

        await store.savePage(page1)
        await store.savePage(page2)
        await store.savePage(page3)

        // 触发全量计算
        await coordinator.refreshAll(store: store)

        XCTAssertFalse(coordinator.isCalculating)
        XCTAssertGreaterThan(coordinator.totalLinks, 0)
        XCTAssertFalse(coordinator.densityData.isEmpty)
        XCTAssertEqual(coordinator.densityData.first?.name, "Hub Page")

        // 验证标签排序
        XCTAssertFalse(coordinator.tags.isEmpty)
        XCTAssertEqual(coordinator.tags.first?.tag, "Architecture")
        XCTAssertEqual(coordinator.tags.first?.count, 2)
    }

    // MARK: - 3. AI Insights Sync Trigger

    func testDashboardCoordinatorAIInsightsSync() async throws {
        let coordinator = DashboardCoordinator()
        await coordinator.refreshInsights()
        XCTAssertFalse(coordinator.isGeneratingInsights)
    }

    // MARK: - 缺陷 #299 回归：反链大小写/空白归一化、空白标签过滤与同分确定性排序

    /// 验证 calculateStats 对 [[swift]] / [[ Swift ]] 等大小写与空白差异双链正确归并入度，且同分确定性排序
    func testCalculateStats_normalizesBacklinkCaseAndWhitespaceAndSortsDeterministically() async throws {
        let store = AppStore()
        let coordinator = DashboardCoordinator()
        let swiftPage = KnowledgePage(
            title: "Swift",
            pageType: .concept,
            content: "核心语言",
            tags: ["  ", "\t", "Beta", "Alpha"]
        )
        let refPage = KnowledgePage(
            title: "Guide",
            pageType: .entity,
            content: "参考 [[swift]] 与 [[  SWIFT  ]] 教程",
            tags: ["Alpha"]
        )
        await store.savePage(swiftPage)
        await store.savePage(refPage)

        await coordinator.calculateStats(store: store)
        coordinator.updateTags(store: store)

        let swiftDensity = try XCTUnwrap(coordinator.densityData.first(where: { $0.name == "Swift" }))
        XCTAssertEqual(swiftDensity.inbound, 2.0, "大小写与首尾空白差异的双链应被归一化并计入 Swift 入度")

        XCTAssertFalse(coordinator.tags.contains(where: { $0.tag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
                       "纯空白标签不得进入 Dashboard 标签统计")
        XCTAssertEqual(coordinator.tags.first?.tag, "Alpha")
        XCTAssertEqual(coordinator.tags.first?.count, 2)
    }
}
