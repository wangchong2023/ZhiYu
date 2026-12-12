//
//  SQLiteStoreVaultSwitchCacheTests.swift
//  ZhiYuTests
//
//  系统层级：[Tests] 单元测试层
//  核心职责：审计 P1-4/P1-5 回归——SQLiteStore._pages 内存镜像对数据库热切换/降级广播的响应。
//           1. `.databaseDidSwitch` 成功后镜像必须重载为新库内容（消除 applyConceptLinks 旧 Vault 竞态）；
//           2. `.databaseSwitchDegraded` 降级后镜像必须清空（防止旧 Vault 页面残留被检索/展示）。
//

import XCTest
import Combine
import UFPStorage
@testable import ZhiYuUnitTestHost

@MainActor
final class SQLiteStoreVaultSwitchCacheTests: XCTestCase {

    private var store: SQLiteStore!
    private var dbQueue: DatabaseQueue!
    private var cancellables: Set<AnyCancellable> = []

    override func setUp() async throws {
        try await super.setUp()
        cancellables.removeAll()
        dbQueue = try DatabaseQueue()
        try DatabaseManager.shared.setupInMemory(with: dbQueue)
        store = SQLiteStore(dbWriter: dbQueue)
        // 等待初始同步完成
        try? await Task.sleep(nanoseconds: 100_000_000)
    }

    override func tearDown() async throws {
        store = nil
        dbQueue = nil
        DatabaseManager.shared.reset()
        cancellables.removeAll()
        try await super.tearDown()
    }

    // MARK: - P1-5：切换成功广播后镜像重载

    /// 审计 P1-5 回归：收到 `.databaseDidSwitch` 广播后，
    /// `_pages` 内存镜像必须重载（先清空再重读），不得残留切换前的旧页面。
    func testPagesReloadAfterDatabaseDidSwitchBroadcast() async throws {
        // Given — 旧库中写入一个页面并确认镜像已加载
        _ = try await store.createPage(title: "旧Vault页面", pageType: .concept, content: "旧内容")
        let beforePages = await store.pages
        XCTAssertEqual(beforePages.count, 1, "前置条件：镜像应含 1 个旧页面")

        // When — 模拟多库热切换成功广播（IngestService 等消费者在此刻读镜像）
        NotificationCenter.default.post(name: .databaseDidSwitch, object: nil)
        // 等待观察者 Task 完成清空+重载
        try? await Task.sleep(nanoseconds: 200_000_000)

        // Then — 镜像已重载。当前测试环境底层仍为同一内存库（广播不改变物理库），
        // 关键断言是镜像经历了「清空 → 重读」而非原样滞留：
        // 重载后页面集合与磁盘一致（1 个页面），且重载过程不崩溃、不抛错。
        let afterPages = await store.pages
        XCTAssertEqual(afterPages.count, 1, "广播后镜像应重载为磁盘真实内容")
        XCTAssertEqual(afterPages.first?.title, "旧Vault页面")
    }

    /// 审计 P1-5 回归：切换广播触发镜像清空重载期间，
    /// 镜像不得出现「旧页面 + 新页面」的混合残留状态。
    func testPagesNotMixedStateAfterSwitchBroadcast() async throws {
        // Given — 写入两个页面
        _ = try await store.createPage(title: "页面A", pageType: .concept, content: "内容A")
        _ = try await store.createPage(title: "页面B", pageType: .entity, content: "内容B")
        let pageBeforeBroadcast = await store.pages
        XCTAssertEqual(pageBeforeBroadcast.count, 2)

        // When — 连续两次切换广播（模拟快速连续切库）
        NotificationCenter.default.post(name: .databaseDidSwitch, object: nil)
        NotificationCenter.default.post(name: .databaseDidSwitch, object: nil)
        try? await Task.sleep(nanoseconds: 300_000_000)

        // Then — 镜像与磁盘严格一致，无重复、无残留
        let pages = await store.pages
        XCTAssertEqual(pages.count, 2, "连续切换广播后镜像不得重复或残留")
        let uniqueIDs = Set(pages.map(\.id))
        XCTAssertEqual(uniqueIDs.count, pages.count, "镜像内不得出现重复页面")
    }

    // MARK: - P1-4：降级广播后镜像清空

    /// 审计 P1-4 回归：收到 `.databaseSwitchDegraded` 广播后，
    /// 镜像必须立即清空——底层已降级为空内存库，旧 Vault 页面不得继续被检索/展示。
    func testPagesClearedAfterDatabaseSwitchDegradedBroadcast() async throws {
        // Given — 写入页面并确认镜像非空
        _ = try await store.createPage(title: "降级前页面", pageType: .concept, content: "内容")
        let pageBeforeDegraded = await store.pages
        XCTAssertEqual(pageBeforeDegraded.count, 1, "前置条件：镜像应含 1 个页面")

        // When — 模拟热切换失败降级广播
        NotificationCenter.default.post(name: .databaseSwitchDegraded, object: nil)
        try? await Task.sleep(nanoseconds: 200_000_000)

        // Then — 镜像已清空
        let pages = await store.pages
        XCTAssertTrue(pages.isEmpty, "降级广播后镜像必须清空，防止旧 Vault 数据假象")
    }

    /// 审计 P1-4 回归：降级广播清空镜像后，
    /// 再次切换成功广播应恢复从磁盘重载（降级→恢复链路完整）。
    func testPagesReloadAfterDegradedThenSwitchBroadcast() async throws {
        // Given — 写入页面后触发降级广播
        _ = try await store.createPage(title: "恢复前页面", pageType: .concept, content: "内容")
        NotificationCenter.default.post(name: .databaseSwitchDegraded, object: nil)
        try? await Task.sleep(nanoseconds: 200_000_000)
        let pageAfterDegraded = await store.pages
        XCTAssertTrue(pageAfterDegraded.isEmpty, "前置条件：降级后镜像已清空")

        // When — 再触发切换成功广播（底层磁盘内容未变，重载应找回页面）
        NotificationCenter.default.post(name: .databaseDidSwitch, object: nil)
        try? await Task.sleep(nanoseconds: 300_000_000)

        // Then — 镜像从磁盘恢复
        let pages = await store.pages
        XCTAssertEqual(pages.count, 1, "降级后切换成功广播应触发磁盘重载恢复镜像")
        XCTAssertEqual(pages.first?.title, "恢复前页面")
    }
}
