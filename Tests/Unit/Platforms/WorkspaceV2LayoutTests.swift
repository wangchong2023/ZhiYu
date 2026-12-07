//
//  WorkspaceV2LayoutTests.swift
//  ZhiYuTests
//
//  系统层级：[Tests] 单元测试
//  核心职责：验证桌面与宽屏工作台 V2（isWideCanvas 四形态断点、知识库三栏选中回退、侧栏快捷聚合、
//           搜索双栏游标、任务中心 KPI 汇总、可拖拽分栏持久化钳制、Mermaid 围栏分段解析）行为与边界。
//

import XCTest
@testable import ZhiYuUnitTestHost
@testable import ZhiYuDomain

final class WorkspaceV2LayoutTests: XCTestCase {

    // MARK: - UT-MAC-10 & UT-DUO-01: isWideCanvas 四形态断点与折叠屏展开态判定

    func testWideCanvasLayoutDistributionAcrossDeviceIdioms() {
        XCTAssertTrue(isWideCanvasLayout(idiom: .mac, isCompactWidth: false))
        XCTAssertTrue(isWideCanvasLayout(idiom: .mac, isCompactWidth: true))
        XCTAssertTrue(isWideCanvasLayout(idiom: .macCatalyst, isCompactWidth: false))
        XCTAssertTrue(isWideCanvasLayout(idiom: .iPad, isCompactWidth: false))
        XCTAssertFalse(isWideCanvasLayout(idiom: .iPad, isCompactWidth: true))
        // UT-DUO-01: 折叠屏 iPhone Duo 展开态（non-compact）启用宽画布，折叠态保持单栏
        XCTAssertTrue(isWideCanvasLayout(idiom: .iPhone, isCompactWidth: false))
        XCTAssertFalse(isWideCanvasLayout(idiom: .iPhone, isCompactWidth: true))
        XCTAssertFalse(isWideCanvasLayout(idiom: .watch, isCompactWidth: false))
    }

    // MARK: - UT-MAC-01 & UT-MAC-02: 知识库三栏选中与删除回退

    func testKnowledgeWorkspaceSelectionResolvesAndFallsBackSafely() {
        let p1 = KnowledgePage(title: "Alpha", pageType: .concept, content: "A")
        let p2 = KnowledgePage(title: "Beta", pageType: .entity, content: "B")
        let p3 = KnowledgePage(title: "Gamma", pageType: .source, content: "C")
        let pages = [p1, p2, p3]

        XCTAssertEqual(KnowledgeWorkspaceSelection.resolveSelection(currentID: nil, in: pages), p1.id)
        XCTAssertEqual(KnowledgeWorkspaceSelection.resolveSelection(currentID: p2.id, in: pages), p2.id)

        // 删除当前选中页后自动回退至首条，避免悬空引用
        XCTAssertEqual(KnowledgeWorkspaceSelection.resolveSelection(currentID: p2.id, in: [p1, p3]), p1.id)
        // 空知识库返回 nil
        XCTAssertNil(KnowledgeWorkspaceSelection.resolveSelection(currentID: p1.id, in: []))

        // 键盘上下移动安全钳制
        XCTAssertEqual(KnowledgeWorkspaceSelection.moveSelection(currentID: p1.id, in: pages, delta: -1), p1.id)
        XCTAssertEqual(KnowledgeWorkspaceSelection.moveSelection(currentID: p1.id, in: pages, delta: 1), p2.id)
        XCTAssertEqual(KnowledgeWorkspaceSelection.moveSelection(currentID: p3.id, in: pages, delta: 5), p3.id)
    }

    // MARK: - UT-MAC-03: 侧边栏快捷访问聚合（置顶 / 最近 / 高频标签）

    func testSidebarQuickAccessAggregatesPinnedRecentAndTopTags() {
        let now = Date()
        var p1 = KnowledgePage(title: "Pinned 1", pageType: .concept, content: "1", tags: ["RAG", "Swift"])
        p1.isPinned = true
        p1.updatedAt = now.addingTimeInterval(-10)

        var p2 = KnowledgePage(title: "Pinned 2", pageType: .concept, content: "2", tags: ["RAG"])
        p2.isPinned = true
        p2.updatedAt = now

        var p3 = KnowledgePage(title: "Recent 1", pageType: .entity, content: "3", tags: ["Swift", "Design"])
        p3.updatedAt = now.addingTimeInterval(-5)

        var p4 = KnowledgePage(title: "Recent 2", pageType: .source, content: "4", tags: ["RAG"])
        p4.updatedAt = now.addingTimeInterval(-20)

        let pages = [p1, p2, p3, p4]

        let pinned = SidebarQuickAccessBuilder.pinnedPages(from: pages, limit: 1)
        XCTAssertEqual(pinned.map(\.id), [p2.id])

        let recents = SidebarQuickAccessBuilder.recentPages(from: pages, excluding: Set([p1.id, p2.id]), limit: 2)
        XCTAssertEqual(recents.map(\.id), [p3.id, p4.id])

        let topTags = SidebarQuickAccessBuilder.topTags(from: pages, limit: 2)
        XCTAssertEqual(topTags.first?.tag, "RAG")
        XCTAssertEqual(topTags.first?.count, 3)
        XCTAssertEqual(topTags.last?.tag, "Swift")
        XCTAssertEqual(topTags.last?.count, 2)
    }

    // MARK: - UT-MAC-04 & UT-MAC-05: 搜索双栏游标边界钳制

    func testSearchWorkbenchCursorClampsWithinBounds() {
        XCTAssertNil(SearchWorkbenchCursor.clampIndex(current: 0, delta: 1, count: 0))
        XCTAssertEqual(SearchWorkbenchCursor.clampIndex(current: 0, delta: -1, count: 5), 0)
        XCTAssertEqual(SearchWorkbenchCursor.clampIndex(current: 4, delta: 2, count: 5), 4)
        XCTAssertEqual(SearchWorkbenchCursor.clampIndex(current: 1, delta: 1, count: 5), 2)
    }

    // MARK: - UT-MAC-06: 任务中心 KPI 汇总与选中回退

    func testTaskCenterSummaryCountsStatusesAccurately() {
        let t1 = GlobalTask(type: .ingest, name: "PDF", target: "a.pdf", status: .running(progress: 0.5, stage: .embedding))
        let t2 = GlobalTask(type: .synthesis, name: "Mindmap", target: "topic", status: .completed)
        let t3 = GlobalTask(type: .ai, name: "Lint", target: "vault", status: .failed(error: "timeout"))
        let t4 = GlobalTask(type: .ingest, name: "OCR", target: "img.png", status: .pending)

        let summary = TaskCenterSummaryCalculator.summarize(tasks: [t1, t2, t3, t4])
        XCTAssertEqual(summary, TaskCenterSummary(running: 2, completed: 1, failed: 1, total: 4))
        XCTAssertEqual(TaskCenterSummaryCalculator.resolveSelectedTask(currentID: t3.id, in: [t1, t2])?.id, t1.id)
        XCTAssertNil(TaskCenterSummaryCalculator.resolveSelectedTask(currentID: t1.id, in: []))
    }

    // MARK: - UT-MAC-08: 可拖拽分栏持久化与安全钳制

    func testSplitPaneWidthStoreClampsOutOfRangeValues() throws {
        let suiteName = "zhiyu.test.splitpane.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let key = "test.split.width"
        // 过窄极值被钳制至 minWidth
        SplitPaneWidthStore.save(50, forKey: key, min: 260, max: 640, defaults: defaults)
        XCTAssertEqual(SplitPaneWidthStore.load(forKey: key, defaultWidth: 360, min: 260, max: 640, defaults: defaults), 260)

        // 过宽极值被钳制至 maxWidth
        SplitPaneWidthStore.save(2000, forKey: key, min: 260, max: 640, defaults: defaults)
        XCTAssertEqual(SplitPaneWidthStore.load(forKey: key, defaultWidth: 360, min: 260, max: 640, defaults: defaults), 640)

        // 未写入时返回 defaultWidth
        XCTAssertEqual(SplitPaneWidthStore.load(forKey: "missing.key", defaultWidth: 360, min: 260, max: 640, defaults: defaults), 360)
    }

    func testSplitPaneWidthStoreResolvesTightContainerRatioWithoutStarvingTrailingPane() {
        XCTAssertEqual(
            SplitPaneWidthStore.resolvedLeadingWidth(preferred: 340, totalWidth: 1000, min: 240, max: 520),
            340,
            accuracy: 0.001
        )
        let tightWidth: CGFloat = 520
        let resolved = SplitPaneWidthStore.resolvedLeadingWidth(preferred: 340, totalWidth: tightWidth, min: 240, max: 520)
        XCTAssertEqual(resolved, tightWidth * SplitPaneWidthStore.maxLeadingWidthRatio, accuracy: 0.001)
    }

    // MARK: - UT-MAC-09: Mermaid 围栏分段解析与未闭合容错

    func testMermaidSegmentParserExtractsFencedBlocksAndDegradesUnclosedFence() {
        let input = """
        # Overview
        Intro line
        ```mermaid
        flowchart TD
            A --> B
        ```
        Conclusion
        """
        let segments = MermaidSegmentParser.split(input)
        XCTAssertEqual(segments.count, 3)
        XCTAssertEqual(segments[0], .text("# Overview\nIntro line"))
        XCTAssertEqual(segments[1], .mermaid("flowchart TD\n    A --> B"))
        XCTAssertEqual(segments[2], .text("Conclusion"))

        // 未闭合围栏优雅降级为纯文本，不崩溃、不丢内容
        let unclosed = "Header\n```mermaid\nflowchart TD\nA --> B"
        let fallback = MermaidSegmentParser.split(unclosed)
        XCTAssertEqual(fallback.count, 2)
        if case .text(let tail) = fallback[1] {
            XCTAssertTrue(tail.contains("flowchart TD"))
        } else {
            XCTFail("Unclosed mermaid fence should fall back to .text segment")
        }
    }

    // MARK: - UT-MAC-11~15: V3 分栏持久化键唯一性与宽屏状态边界

    func testWorkspaceV3SplitPersistenceKeysAreDistinctAndNonEmpty() {
        let keys = [
            FeatureConstants.WorkspaceV2.SplitPersistenceKey.knowledge,
            FeatureConstants.WorkspaceV2.SplitPersistenceKey.search,
            FeatureConstants.WorkspaceV2.SplitPersistenceKey.taskCenter,
            FeatureConstants.WorkspaceV2.SplitPersistenceKey.ingest,
            FeatureConstants.WorkspaceV2.SplitPersistenceKey.synthesis,
            FeatureConstants.WorkspaceV2.SplitPersistenceKey.lint,
            FeatureConstants.WorkspaceV2.SplitPersistenceKey.tagCloud,
            FeatureConstants.WorkspaceV2.SplitPersistenceKey.pluginCenter
        ]
        XCTAssertEqual(Set(keys).count, keys.count, "All split-pane persistence keys must be globally unique")
        XCTAssertTrue(keys.allSatisfy { !$0.isEmpty })
    }

    // MARK: - UT-MAC-16: 三端来源入口网格列数策略

    func testIngestGridColumnResolverAdaptsAcrossPlatforms() {
        XCTAssertEqual(
            IngestGridColumnResolver.columnCount(isWideCanvas: true, isRegularWidth: true),
            FeatureConstants.IngestGrid.macColumns
        )
        XCTAssertEqual(
            IngestGridColumnResolver.columnCount(isWideCanvas: false, isRegularWidth: true),
            FeatureConstants.IngestGrid.regularColumns
        )
        XCTAssertEqual(
            IngestGridColumnResolver.columnCount(isWideCanvas: false, isRegularWidth: false),
            FeatureConstants.IngestGrid.compactColumns
        )
    }

    // MARK: - UT-MAC-17: 跨系统协作邀请码与 URI 协议往返

    func testCollaborationInvitePayloadRoundTripAndValidation() {
        let codeA = CollaborationInvitePayload.generateCode(seed: "demo-seed-1")
        let codeB = CollaborationInvitePayload.generateCode(seed: "demo-seed-1")
        XCTAssertEqual(codeA, codeB)
        XCTAssertEqual(codeA.count, CollaborationInviteProtocol.codeLength)
        XCTAssertFalse(codeA.contains("0") || codeA.contains("O") || codeA.contains("1") || codeA.contains("I"))

        let payload = CollaborationInvitePayload(
            roomName: "知识图谱研讨室",
            hostName: "MacBook Pro",
            inviteCode: codeA,
            transport: .lanQRCode,
            hostIP: "192.168.1.8",
            port: 54321
        )
        XCTAssertEqual(payload.wsURL, "ws://192.168.1.8:54321")
        let parsed = CollaborationInvitePayload.parse(uri: payload.uri)
        XCTAssertEqual(parsed, payload)
        XCTAssertEqual(parsed?.hostIP, "192.168.1.8")
        XCTAssertEqual(parsed?.port, 54321)

        // 异常路径：非法协议头与位数不足的配对码必须拒收
        XCTAssertNil(CollaborationInvitePayload.parse(uri: "https://example.com/join?code=ABCDEF&room=R&host=H"))
        XCTAssertNil(CollaborationInvitePayload.parse(uri: "zhiyu://collab/join?code=AB&room=R&host=H"))
    }

    // MARK: - UT-MAC-18: 端到端 AES-256-GCM 加解密与防爆破熔断鉴权守卫

    func testCollaborationCryptoBoxAndAuthGuardSecurity() {
        let keyMaterial = CollaborationCryptoBox.generateKeyMaterial()
        let wrongKeyMaterial = CollaborationCryptoBox.generateKeyMaterial()
        let plaintext = Data("{\"title\":\"机密知识卡片\"}".utf8)

        guard let sealed = CollaborationCryptoBox.seal(plaintext, usingKeyMaterial: keyMaterial) else {
            return XCTFail("AES-256-GCM 加密应当成功")
        }
        // 密文不得包含明文片段
        XCTAssertFalse((String(bytes: sealed, encoding: .utf8) ?? "").contains("机密知识卡片"))
        // 正确密钥解密还原
        XCTAssertEqual(CollaborationCryptoBox.open(sealed, usingKeyMaterial: keyMaterial), plaintext)
        // 错误密钥或篡改数据必须拒收
        XCTAssertNil(CollaborationCryptoBox.open(sealed, usingKeyMaterial: wrongKeyMaterial))
        XCTAssertNil(CollaborationCryptoBox.open(Data("tampered".utf8), usingKeyMaterial: keyMaterial))

        // 鉴权守卫：正常通过 / 过期拒收 / 连续 5 次错误触发熔断 / 轮换后旧码失效且新码通过
        let baseNow = Date(timeIntervalSince1970: 1_800_000_000)
        var guardState = CollaborationAuthGuard(activeCode: "AB23CD", expiresAt: baseNow.addingTimeInterval(300))

        let validPacket = CollaborationHandshakePacket(inviteCode: "ab23cd", userName: "Alice")
        XCTAssertEqual(guardState.evaluate(packet: validPacket, now: baseNow), .accepted(userName: "Alice"))
        XCTAssertEqual(guardState.evaluate(packet: validPacket, now: baseNow.addingTimeInterval(301)), .rejectedExpired)

        let badPacket = CollaborationHandshakePacket(inviteCode: "ZZZZZZ", userName: "Mallory")
        for _ in 0..<(CollaborationInviteProtocol.maxFailedAuthAttempts - 1) {
            XCTAssertEqual(guardState.evaluate(packet: badPacket, now: baseNow), .rejectedInvalidCode)
        }
        XCTAssertEqual(guardState.evaluate(packet: badPacket, now: baseNow), .trippedCircuitBreaker)

        // 轮换新码后旧码立即失效、新码立即生效
        guardState.rotate(newCode: "XY89ZW", expiresAt: baseNow.addingTimeInterval(600))
        XCTAssertEqual(guardState.evaluate(packet: validPacket, now: baseNow), .rejectedInvalidCode)
        let rotatedPacket = CollaborationHandshakePacket(inviteCode: "XY89ZW", userName: "Bob")
        XCTAssertEqual(guardState.evaluate(packet: rotatedPacket, now: baseNow), .accepted(userName: "Bob"))
    }
}
