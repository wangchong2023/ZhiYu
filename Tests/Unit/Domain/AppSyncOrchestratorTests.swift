//
//  AppSyncOrchestratorTests.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/06/13.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 测试层
//  核心职责：对 AppSyncOrchestrator 双向云同步逻辑、自愈同步、逻辑时钟状态机转化及错误重试流程提供高保真的单元测试。
//

import XCTest
import Combine
@testable import ZhiYuUnitTestHost

/// Mock 云存储提供商
final class MockCloudStorageProvider: CloudStorageProvider, @unchecked Sendable {
    var checkAvailabilityHandler: (() async -> Bool)?
    var pushHandler: (([KnowledgePage], [LogEntry]) async throws -> Void)?
    var pullHandler: (() async throws -> CloudSnapshot)?
    
    func checkAvailability() async -> Bool {
        return await checkAvailabilityHandler?() ?? true
    }
    
    func push(pages: [KnowledgePage], logs: [LogEntry]) async throws {
        try await pushHandler?(pages, logs)
    }
    
    func pull() async throws -> CloudSnapshot {
        if let handler = pullHandler {
            return try await handler()
        }
        throw NSError(domain: "MockCloudStorageProvider", code: -1, userInfo: [NSLocalizedDescriptionKey: "No pull handler"])
    }
    
    func subscribeToChanges() async throws {}
}

/// Mock 冲突合并解决器
final class MockSyncConflictResolver: SyncConflictResolver, @unchecked Sendable {
    var mergePagesHandler: (([KnowledgePage], [KnowledgePage]) -> [KnowledgePage])?
    var mergeLogsHandler: (([LogEntry], [LogEntry]) -> [LogEntry])?
    
    func mergePages(local: [KnowledgePage], remote: [KnowledgePage]) -> [KnowledgePage] {
        return mergePagesHandler?(local, remote) ?? local
    }
    
    func mergeLogs(local: [LogEntry], remote: [LogEntry]) -> [LogEntry] {
        return mergeLogsHandler?(local, remote) ?? local
    }
}

@MainActor
final class AppSyncOrchestratorTests: XCTestCase {
    
    nonisolated(unsafe) private var provider: MockCloudStorageProvider!
    nonisolated(unsafe) private var resolver: MockSyncConflictResolver!
    nonisolated(unsafe) private var orchestrator: AppSyncOrchestrator!
    
    nonisolated(unsafe) private var localPages: [KnowledgePage]!
    nonisolated(unsafe) private var localLogs: [LogEntry]!
    
    override func setUp() async throws {
        try await super.setUp()
        provider = MockCloudStorageProvider()
        resolver = MockSyncConflictResolver()
        orchestrator = AppSyncOrchestrator(provider: provider, resolver: resolver)
        
        // 构造基础测试数据
        localPages = [KnowledgePage(title: "Local Page A")]
        localLogs = [LogEntry(action: .create, target: "pageA")]
    }
    
    override func tearDown() {
        provider = nil
        resolver = nil
        orchestrator = nil
        localPages = nil
        localLogs = nil
        super.tearDown()
    }
    
    // MARK: - 辅助断言方法
    
    /// 由于 LogEntry 并不遵循 Equatable，使用此方法手动检验两个 LogEntry 数组的值是否一致
    private func assertLogEntriesEqual(_ actual: [LogEntry], _ expected: [LogEntry], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.count, expected.count, "日志数量不一致", file: file, line: line)
        for (act, exp) in zip(actual, expected) {
            XCTAssertEqual(act.id, exp.id, "日志 ID 不一致", file: file, line: line)
            XCTAssertEqual(act.action, exp.action, "日志 action 不一致", file: file, line: line)
            XCTAssertEqual(act.target, exp.target, "日志 target 不一致", file: file, line: line)
            XCTAssertEqual(act.details, exp.details, "日志 details 不一致", file: file, line: line)
        }
    }
    
    // MARK: - 测试用例
    
    /// 测试当云端存储不可用时，同步应当安全退出并报出对应状态错误，且不改变本地数据
    func testPerformSyncWhenCloudUnavailable() async throws {
        // Arrange
        provider.checkAvailabilityHandler = { false }
        
        // Act
        let (pages, logs) = try await orchestrator.performSync(localPages: localPages, localLogs: localLogs)
        
        // Assert
        XCTAssertEqual(pages, localPages, "云端不可用时应返回原本地数据")
        assertLogEntriesEqual(logs, localLogs)
        
        // 验证状态机变迁为 error 态
        if case .error(let errMsg) = orchestrator.syncStatus {
            XCTAssertEqual(errMsg, L10n.ICloud.Status.notAvailable, "错误消息应与本地化契约一致")
        } else {
            XCTFail("同步状态应处于 error，实际为 \(orchestrator.syncStatus)")
        }
    }
    
    /// 测试云端拉取失败时，严禁用本地数据覆盖云端，必须抛错并置 error 状态
    func testPerformSyncWhenCloudPullFails_doesNotPushAndReportsError() async throws {
        // Arrange
        nonisolated(unsafe) var pushCalled = false
        provider.pullHandler = {
            // 模拟云端拉取失败（如网络/权限异常）
            throw NSError(domain: "iCloud", code: 404, userInfo: nil)
        }
        provider.pushHandler = { _, _ in
            pushCalled = true
        }
        let previousSyncDate = orchestrator.lastSyncDate

        // Act & Assert
        do {
            _ = try await orchestrator.performSync(localPages: localPages, localLogs: localLogs)
            XCTFail("拉取失败应向上抛出错误")
        } catch {
            XCTAssertEqual((error as NSError).code, 404, "应透传原始拉取错误")
        }

        XCTAssertFalse(pushCalled, "拉取失败时严禁用本地数据覆盖云端")
        if case .error = orchestrator.syncStatus {
        } else {
            XCTFail("同步状态应处于 error，实际为 \(orchestrator.syncStatus)")
        }
        XCTAssertEqual(orchestrator.lastSyncDate, previousSyncDate, "拉取失败不应刷新最后同步时间")
    }
    
    /// 测试当云端数据未更新（上一次同步后云端无修改），则跳过冲突解决，维持本地不变
    func testPerformSyncWhenCloudNotUpdated() async throws {
        // Arrange
        var pushCallCount = 0

        provider.pullHandler = {
            return CloudSnapshot(pages: self.localPages, logs: self.localLogs, lastModified: Date().addingTimeInterval(-10))
        }
        provider.pushHandler = { _, _ in
            pushCallCount += 1
        }
        
        // 第一次同步：确立 lastSyncDate 状态为“现在”
        _ = try await orchestrator.performSync(localPages: localPages, localLogs: localLogs)
        XCTAssertEqual(orchestrator.syncStatus, .synced)
        
        // 重置 push 计数
        pushCallCount = 0
        
        // 修改云端快照为更早的修改时间（模拟云端没有发生新更新）
        provider.pullHandler = {
            return CloudSnapshot(pages: [KnowledgePage(title: "Cloud Page Ignore")], logs: [], lastModified: Date().addingTimeInterval(-120))
        }
        
        // Act
        let (pages, logs) = try await orchestrator.performSync(localPages: localPages, localLogs: localLogs)
        
        // Assert
        XCTAssertEqual(pages, localPages, "云端未更新时应当忽略合并，保持本地数据")
        assertLogEntriesEqual(logs, localLogs)
        XCTAssertEqual(pushCallCount, 1, "忽略合并后仍应推送以对齐两端逻辑时钟")
    }
    
    /// 测试当云端存在更新时，同步调用 ConflictResolver 并把合并后的黄金数据推送至云端
    func testPerformSyncWhenCloudHasNewerUpdate() async throws {
        // Arrange
        let remotePage = KnowledgePage(title: "Remote Page B")
        let remoteLogs = [LogEntry(action: .create, target: "pageB")]
        
        provider.pullHandler = {
            // 提供拉取修改时间为“现在”的云快照
            return CloudSnapshot(pages: [remotePage], logs: remoteLogs, lastModified: Date())
        }
        
        nonisolated(unsafe) var pushedPages: [KnowledgePage] = []
        nonisolated(unsafe) var pushedLogs: [LogEntry] = []
        provider.pushHandler = { pages, logs in
            pushedPages = pages
            pushedLogs = logs
        }
        
        let mergedPage = KnowledgePage(title: "Merged Page")
        resolver.mergePagesHandler = { local, remote in
            XCTAssertEqual(local, self.localPages)
            XCTAssertEqual(remote, [remotePage])
            return [mergedPage]
        }
        
        resolver.mergeLogsHandler = { local, remote in
            self.assertLogEntriesEqual(local, self.localLogs)
            self.assertLogEntriesEqual(remote, remoteLogs)
            return remote
        }
        
        // Act
        let (pages, logs) = try await orchestrator.performSync(localPages: localPages, localLogs: localLogs)
        
        // Assert
        XCTAssertEqual(pages, [mergedPage], "应返回合并后的页面列表")
        assertLogEntriesEqual(logs, remoteLogs)
        XCTAssertEqual(pushedPages, [mergedPage], "推送去云端的页面应是合并后的黄金数据")
        assertLogEntriesEqual(pushedLogs, remoteLogs)
        XCTAssertEqual(orchestrator.syncStatus, .synced, "同步状态应为 synced")
        XCTAssertNotNil(orchestrator.lastSyncDate)
    }

    /// 缺陷 #122 回归：推送云端抛错时 syncStatus 必须回落至 .error，不得永久卡死在 .syncing
    func testPerformSyncWhenPushFailsTransitionsToErrorStatus() async {
        struct PushError: Error, LocalizedError {
            var errorDescription: String? { "iCloud quota exceeded" }
        }
        provider.pullHandler = {
            CloudSnapshot(pages: self.localPages, logs: self.localLogs, lastModified: Date())
        }
        provider.pushHandler = { _, _ in
            throw PushError()
        }

        do {
            _ = try await orchestrator.performSync(localPages: localPages, localLogs: localLogs)
            XCTFail("push 抛错应继续向上抛出")
        } catch {
            if case .error(let msg) = orchestrator.syncStatus {
                XCTAssertEqual(msg, "iCloud quota exceeded")
            } else {
                XCTFail("push 失败后 syncStatus 必须为 .error，实际为 \(orchestrator.syncStatus)")
            }
        }
    }

    // MARK: - 缺陷 #359 回归：并发重入互斥守卫与 CancellationError 恢复 .idle

    func testPerformSync_whenCancelledDuringPull_restoresIdleStatus() async {
        provider.pullHandler = {
            throw CancellationError()
        }

        do {
            _ = try await orchestrator.performSync(localPages: localPages, localLogs: localLogs)
            XCTFail("取消同步应抛出 CancellationError")
        } catch is CancellationError {
            XCTAssertEqual(orchestrator.syncStatus, .idle, "同步被取消时应恢复为 .idle，而非卡死在 .syncing 或误报 .error")
        } catch {
            XCTFail("应抛出 CancellationError，实际为: \(error)")
        }
    }
}
