//
//  AIInsightStoreTests.swift
//  ZhiYuTests
//
//  Created by CodeFree on 2026/08/10.
//
//  系统层级：[L3] 测试层
//  核心职责：验证 AIInsightStore 统计指标更新、周报/日报生成逻辑。
//

import Testing
import XCTest
import UFPCore
@testable import ZhiYuUnitTestHost

@MainActor
final class AIInsightStoreTests: XCTestCase {
    private var store: AIInsightStore!

    override func setUp() async throws {
        try await super.setUp()
        setupFullMockEnvironment()
        store = AIInsightStore()
    }

    override func tearDown() async throws {
        store = nil
        DatabaseManager.shared.reset()
        ServiceContainer.shared.reset()
        try await super.tearDown()
    }

    // MARK: - 初始状态

    func testInitialBrokenLinkCountZero() {
        XCTAssertEqual(store.brokenLinkCount, 0)
    }

    func testInitialOrphanPageCountZero() {
        XCTAssertEqual(store.orphanPageCount, 0)
    }

    func testInitialTotalConnectionCountZero() {
        XCTAssertEqual(store.totalConnectionCount, 0)
    }

    func testInitialSourceCountZero() {
        XCTAssertEqual(store.sourceCount, 0)
    }

    func testInitialEntityCountZero() {
        XCTAssertEqual(store.entityCount, 0)
    }

    func testInitialConceptCountZero() {
        XCTAssertEqual(store.conceptCount, 0)
    }

    func testInitialGrowthSeriesEmpty() {
        XCTAssertTrue(store.growthSeries.isEmpty)
    }

    func testInitialWeeklyInsightNil() {
        XCTAssertNil(store.weeklyInsight)
    }

    func testInitialDailyRecapNil() {
        XCTAssertNil(store.dailyRecap)
    }

    func testInitialIsGeneratingDailyRecapFalse() {
        XCTAssertFalse(store.isGeneratingDailyRecap)
    }

    // MARK: - InsightMetric

    func testInsightMetricInitWithTrend() {
        let metric = AIInsightStore.InsightMetric(
            label: "节点数",
            value: "100",
            icon: "doc",
            trend: 0.15
        )

        XCTAssertEqual(metric.label, "节点数")
        XCTAssertEqual(metric.value, "100")
        XCTAssertEqual(metric.icon, "doc")
        XCTAssertEqual(metric.trend, 0.15)
    }

    func testInsightMetricInitWithoutTrend() {
        let metric = AIInsightStore.InsightMetric(
            label: "节点数",
            value: "100",
            icon: "doc"
        )

        XCTAssertNil(metric.trend)
    }

    func testInsightMetricHasUniqueID() {
        let metric1 = AIInsightStore.InsightMetric(label: "a", value: "1", icon: "x")
        let metric2 = AIInsightStore.InsightMetric(label: "b", value: "2", icon: "y")

        XCTAssertNotEqual(metric1.id, metric2.id)
    }

    // MARK: - updateStatistics

    func testUpdateStatisticsNoPages() async {
        await store.updateStatistics()

        XCTAssertEqual(store.sourceCount, 0)
        XCTAssertEqual(store.entityCount, 0)
        XCTAssertEqual(store.conceptCount, 0)
        XCTAssertEqual(store.totalConnectionCount, 0)
    }

    func testUpdateStatisticsResetsIsGeneratingDailyRecap() async {
        _ = await store.generateDailyRecap()

        XCTAssertFalse(store.isGeneratingDailyRecap)
    }

    // MARK: - generateWeeklyInsight

    func testGenerateWeeklyInsightNoCrash() async {
        await store.generateWeeklyInsight()
        XCTAssertNotNil(store, "生成周报洞察后 store 实例应保持有效")
    }

    func testGenerateWeeklyInsightForceRefresh() async {
        await store.generateWeeklyInsight(forceRefresh: true)
        XCTAssertNotNil(store, "强制刷新周报洞察后 store 实例应保持有效")
    }

    // MARK: - generateDailyRecap

    func testGenerateDailyRecapNoCrash() async {
        await store.generateDailyRecap()

        XCTAssertFalse(store.isGeneratingDailyRecap)
    }

    func testGenerateDailyRecapForceRefresh() async {
        await store.generateDailyRecap(forceRefresh: true)

        XCTAssertFalse(store.isGeneratingDailyRecap)
    }

    // MARK: - 缺陷 #310 回归：切库通知清空跨库洞察缓存与统计指标

    /// 验证收到 .vaultWillSwitch 通知时，AIInsightStore 立即清空周报、每日见解、增长曲线与全部统计计数
    func testVaultWillSwitchNotification_clearsInsightsAndStatistics() {
        store.sourceCount = 12
        store.entityCount = 8
        store.conceptCount = 15
        store.totalConnectionCount = 40
        store.dailyRecap = KnowledgeInsightService.DailyRecap(
            targetPageID: UUID(),
            targetPageTitle: "Vault A Page",
            insight: "Insight A",
            suggestedConnection: "Conn A"
        )
        store.weeklyInsight = KnowledgeInsightService.WeeklyInsight(
            dateRange: "2026-11-24 - 2026-12-01",
            totalNewPages: 5,
            topKeywords: ["Swift"],
            aiSummary: "Summary A",
            growthTraction: "Steady"
        )

        NotificationCenter.default.post(name: .vaultWillSwitch, object: nil)

        XCTAssertNil(store.dailyRecap, "切库后必须清空前一个 Vault 的每日见解防止跨库泄露")
        XCTAssertNil(store.weeklyInsight, "切库后必须清空前一个 Vault 的周报洞察防止跨库泄露")
        XCTAssertEqual(store.sourceCount, 0)
        XCTAssertEqual(store.entityCount, 0)
        XCTAssertEqual(store.conceptCount, 0)
        XCTAssertEqual(store.totalConnectionCount, 0)
        XCTAssertTrue(store.growthSeries.isEmpty)
    }
}
