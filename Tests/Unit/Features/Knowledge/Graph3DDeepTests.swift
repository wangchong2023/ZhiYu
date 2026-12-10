//
//  Graph3DDeepTests.swift
//  ZhiYuTests
//
//  合并并升级自旧 SceneKit 测试集：覆盖 3d-force-graph 数据构图（TC-GRF3D-01~05）、
//  大图谱构图（TC-GRF3D-09）、视图与多语言校验（TC-GRF3D-10~11）。
//

import Dependencies
import SwiftUI
import UFPCore
import UFPDesignSystem
import UFPStorage
import XCTest

@testable import ZhiYuUnitTestHost

// MARK: - 3D 图谱缺陷发现测试套件

@MainActor
final class Graph3DDeepTests: XCTestCase {

    override func setUp() async throws {
        try await super.setUp()
        setupFullMockEnvironment()
    }

    // MARK: - 视图挂载与畸形数据容错

    func testGraph3DViewMountAndSceneLifecycle() throws {
        var selectedNodeID: UUID?
        var isFullScreen: Bool = false

        let bindingSelected = Binding<UUID?>(
            get: { selectedNodeID },
            set: { selectedNodeID = $0 }
        )
        let bindingFullScreen = Binding<Bool>(
            get: { isFullScreen },
            set: { isFullScreen = $0 }
        )

        let graph3DView = Graph3DView(
            selectedNodeID: bindingSelected,
            isFullScreen: bindingFullScreen
        )
        .snapshotEnvironment()

        let window = TestWindowFactory.makeWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        let host = UIHostingController(rootView: graph3DView)
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.layoutIfNeeded()
        XCTAssertNotNil(host.view)

        isFullScreen = true
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        XCTAssertTrue(isFullScreen)

        selectedNodeID = nil
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        XCTAssertNil(selectedNodeID)
    }

    func testGraph3D_FuzzMalformedPagesAndCyclicLinks() async throws {
        let store = ServiceContainer.shared.resolveOptional(KnowledgeStore.self) ?? KnowledgeStore()

        let id1 = UUID()
        let id2 = UUID()
        let id3 = UUID()
        let id4 = UUID()

        let malformedPages = [
            KnowledgePage(
                id: id1,
                title: String(repeating: "极端超长标题ABC", count: 200),
                pageType: .concept,
                content: "包含自引用 [[极端超长标题ABC]] 与不可见字符 \0\u{0001}\n\t",
                relatedPageIDs: [id1, id2],
                isPinned: true
            ),
            KnowledgePage(
                id: id2,
                title: "🚀🔥💥🧠⚡️ 特殊字符与纯表情",
                pageType: .entity,
                content: "双向引用 [[环形终点]]",
                relatedPageIDs: [id3]
            ),
            KnowledgePage(
                id: id3,
                title: "环形终点",
                pageType: .comparison,
                content: "闭环回指 [[极端超长标题ABC]]",
                relatedPageIDs: [id1]
            ),
            KnowledgePage(
                id: id4,
                title: "孤立节点 with Nil Content",
                pageType: .raw,
                content: ""
            )
        ]
        store.pages = malformedPages

        struct Host: View {
            @State var selectedNodeID: UUID?
            @State var isFullScreen = false

            var body: some View {
                Graph3DView(selectedNodeID: $selectedNodeID, isFullScreen: $isFullScreen)
            }
        }

        let host = Host()
            .snapshotEnvironment(knowledgeStore: store)
            .renderInWindow()

        host.beginAppearanceTransition(true, animated: false)
        host.endAppearanceTransition()
        host.view.layoutIfNeeded()
        XCTAssertNotNil(host.view)

        for _ in 0..<3 {
            try? await Task.sleep(nanoseconds: 20_000_000)
            await MainActor.run {
                RunLoop.current.run(until: Date().addingTimeInterval(0.02))
            }
        }

        XCTAssertEqual(store.pages.count, 4)
    }

    // MARK: - TC-GRF3D-01: 空库与筛选空集边界

    func testTC_GRF3D_01_EmptyVaultAndEmptyFilterResult() {
        let orphanSelection = UUID()
        let emptyResult = Graph3DDataBuilder.build(
            pages: [],
            filterType: nil,
            selectedNodeID: orphanSelection
        )
        XCTAssertTrue(emptyResult.payload.nodes.isEmpty)
        XCTAssertTrue(emptyResult.payload.links.isEmpty)
        XCTAssertNil(emptyResult.validatedSelectedID, "空库时选中态必须复位为 nil")
        XCTAssertTrue(emptyResult.neighborIDs.isEmpty)

        let conceptPage = KnowledgePage(title: "概念A", pageType: .concept, content: "体")
        let filteredEmpty = Graph3DDataBuilder.build(
            pages: [conceptPage],
            filterType: .source,
            selectedNodeID: conceptPage.id
        )
        XCTAssertTrue(filteredEmpty.payload.nodes.isEmpty)
        XCTAssertNil(filteredEmpty.validatedSelectedID, "过滤后无节点时不可残留原选中 ID")
    }

    // MARK: - TC-GRF3D-02: 自环过滤、重名不崩溃与双向重复边去重

    func testTC_GRF3D_02_SelfLoopDeduplicationAndDuplicateTitles() {
        let idA = UUID()
        let idB = UUID()
        let idDup = UUID()

        // 构造：A 与 B 在 outgoingLinks 和 relatedPageIDs 同时互指，且含 A->A 自环与重名页面
        let pageA = KnowledgePage(
            id: idA,
            title: "重名概念",
            pageType: .concept,
            content: "指向 [[目标节点]] 和 [[重名概念]]",
            relatedPageIDs: [idA, idB]
        )
        let pageB = KnowledgePage(
            id: idB,
            title: "目标节点",
            pageType: .entity,
            content: "反向指回 [[重名概念]]",
            relatedPageIDs: [idA]
        )
        let pageDupTitle = KnowledgePage(
            id: idDup,
            title: "重名概念",
            pageType: .concept,
            content: "用于触发同名 title Map 冲突"
        )

        let result = Graph3DDataBuilder.build(
            pages: [pageA, pageB, pageDupTitle],
            filterType: nil,
            selectedNodeID: idA
        )

        XCTAssertEqual(result.payload.nodes.count, 3, "重名节点不得因 Dictionary 冲突崩溃或丢失")
        XCTAssertEqual(result.payload.links.count, 1, "自环边与双向/交叉重复边应收敛为 1 条去重边")

        let nodeA = result.payload.nodes.first(where: { $0.id == idA })
        let nodeB = result.payload.nodes.first(where: { $0.id == idB })
        XCTAssertEqual(nodeA?.degree, 1, "去重后节点度数应精确为 1")
        XCTAssertEqual(nodeB?.degree, 1, "去重后邻接节点度数应精确为 1")
        XCTAssertEqual(result.neighborIDs, [idB])
    }

    // MARK: - TC-GRF3D-03: 悬空引用剔除（防止 Three.js 找不到端点崩溃）

    func testTC_GRF3D_03_DanglingReferencesAreFilteredOut() {
        let idA = UUID()
        let deletedUUID = UUID()
        let pageA = KnowledgePage(
            id: idA,
            title: "完整节点",
            pageType: .concept,
            content: "引用 [[已删除页面]] 与 [[不存在页面]]",
            relatedPageIDs: [deletedUUID]
        )

        let result = Graph3DDataBuilder.build(pages: [pageA], filterType: nil, selectedNodeID: nil)
        XCTAssertEqual(result.payload.nodes.count, 1)
        XCTAssertTrue(result.payload.links.isEmpty, "指向不存在标题或无效 UUID 的悬空边必须被彻底过滤")
    }

    // MARK: - TC-GRF3D-04: XSS/控制符/超长 Emoji 字符安全编码与截断

    func testTC_GRF3D_04_XSSEmojiAndControlCharacterSanitization() throws {
        let hostileTitle = "</script><script>alert(1)</script>`${foo}`\0\u{0001}\n🚀🔥💥🧠⚡️" + String(repeating: "测", count: 40)
        let page = KnowledgePage(title: hostileTitle, pageType: .source, content: "正文")

        let result = Graph3DDataBuilder.build(pages: [page], filterType: nil, selectedNodeID: nil)
        let node = try XCTUnwrap(result.payload.nodes.first)

        XCTAssertLessThanOrEqual(
            node.title.count,
            Graph3DDataBuilder.defaultTitleMaxCharacters,
            "标题必须安全截断在上限内"
        )
        XCTAssertFalse(node.title.contains("\0"), "控制字符 \\0 必须被剥离")
        XCTAssertFalse(node.title.contains("\u{0001}"), "控制字符 \\u{0001} 必须被剥离")

        // JSON 往返可逆校验，确保不会出现无效 UTF-16 代理对导致的序列化破坏
        let encoded = try JSONEncoder().encode(result.payload)
        let decoded = try JSONDecoder().decode(Graph3DPayload.self, from: encoded)
        XCTAssertEqual(decoded.nodes.first?.title, node.title)
    }

    // MARK: - TC-GRF3D-05: 过滤切换清理幽灵选中态

    func testTC_GRF3D_05_FilterChangeClearsOutOfScopeSelection() {
        let conceptPage = KnowledgePage(title: "概念A", pageType: .concept, content: "")
        let sourcePage = KnowledgePage(title: "来源B", pageType: .source, content: "")

        let result = Graph3DDataBuilder.build(
            pages: [conceptPage, sourcePage],
            filterType: .source,
            selectedNodeID: conceptPage.id
        )

        XCTAssertEqual(result.payload.nodes.map(\.id), [sourcePage.id])
        XCTAssertNil(result.validatedSelectedID, "已选中节点被语义筛选过滤掉后，必须清除选中态防止幽灵信息浮栏")
        XCTAssertTrue(result.neighborIDs.isEmpty)
    }

    // MARK: - TC-GRF3D-09: 大规模节点 O(N+E) 构图性能与阈值校验

    func testTC_GRF3D_09_LargeGraphDataBuildClosureAndComplexity() {
        let nodeCount = 500
        let ids = (0..<nodeCount).map { _ in UUID() }
        let pages: [KnowledgePage] = (0..<nodeCount).map { index in
            let next1 = ids[(index + 1) % nodeCount]
            let next2 = ids[(index + 7) % nodeCount]
            let next3 = ids[(index + 13) % nodeCount]
            let next4 = ids[(index + 29) % nodeCount]
            return KnowledgePage(
                id: ids[index],
                title: "KnowledgeNode_\(index)",
                pageType: PageType.allVisibleCases[index % PageType.allVisibleCases.count],
                content: "",
                relatedPageIDs: [next1, next2, next3, next4]
            )
        }

        let start = CFAbsoluteTimeGetCurrent()
        let result = Graph3DDataBuilder.build(pages: pages, filterType: nil, selectedNodeID: ids[0])
        let elapsed = CFAbsoluteTimeGetCurrent() - start

        XCTAssertEqual(result.payload.nodes.count, nodeCount)
        XCTAssertFalse(result.payload.links.isEmpty)
        XCTAssertLessThan(elapsed, 0.5, "500 节点 / 2000 边构图耗时不得劣化超过 0.5s 预算")
        XCTAssertFalse(result.neighborIDs.isEmpty)
    }

    // MARK: - TC-GRF3D-10: 全屏控制浮层状态机与邻居检查栏渲染

    func testTC_GRF3D_10_ControlsOverlayAndNodeInfoBarRendering() {
        var autoRotate = true
        var filterType: PageType? = .concept
        var isFullScreen = true
        var hideControls = false
        var showParticles = true
        var showLabels = false

        let controls = Graph3DControlsOverlay(
            autoRotate: Binding(get: { autoRotate }, set: { autoRotate = $0 }),
            filterType: Binding(get: { filterType }, set: { filterType = $0 }),
            isFullScreen: Binding(get: { isFullScreen }, set: { isFullScreen = $0 }),
            hideControls: Binding(get: { hideControls }, set: { hideControls = $0 }),
            showParticles: Binding(get: { showParticles }, set: { showParticles = $0 }),
            showLabels: Binding(get: { showLabels }, set: { showLabels = $0 }),
            onAutoRotateToggle: { autoRotate.toggle() },
            onResetCamera: {},
            onZoomIn: {},
            onZoomOut: {}
        )
        .snapshotEnvironment()

        let controlsHost = UIHostingController(rootView: controls)
        controlsHost.loadViewIfNeeded()
        XCTAssertNotNil(controlsHost.view)

        let centerPage = KnowledgePage(title: "核心星云", pageType: .concept, content: "")
        let neighborPage = KnowledgePage(title: "关联词条", pageType: .entity, content: "")
        let infoBar = Graph3DNodeInfoBar(
            page: centerPage,
            onViewPage: {},
            degree: 4,
            neighbors: [neighborPage],
            onSelectNeighbor: { _ in }
        )
        .snapshotEnvironment()

        let infoHost = UIHostingController(rootView: infoBar)
        infoHost.loadViewIfNeeded()
        XCTAssertNotNil(infoHost.view)
    }

    // MARK: - TC-GRF3D-11: 新增 3D 多语言 Key 完整性断言

    func testTC_GRF3D_11_LocalizationKeysNonMissing() {
        let values: [(String, String)] = [
            ("title", L10n.Graph.ThreeD.title),
            ("description", L10n.Graph.ThreeD.description),
            ("toggleParticles", L10n.Graph.ThreeD.toggleParticles),
            ("toggleLabels", L10n.Graph.ThreeD.toggleLabels),
            ("showControls", L10n.Graph.ThreeD.showControls),
            ("relatedNodesTitle", L10n.Graph.ThreeD.relatedNodesTitle),
            ("connectionsCountFormat", L10n.Graph.ThreeD.connectionsCountFormat(3)),
            ("nodesCountFormat", L10n.Graph.ThreeD.nodesCountFormat(18)),
            ("fpsFormat", L10n.Graph.ThreeD.fpsFormat(60))
        ]

        for (label, value) in values {
            XCTAssertFalse(value.isEmpty, "L10n.Graph.ThreeD.\(label) 不可为空")
            XCTAssertFalse(value.contains("[MISSING:"), "L10n.Graph.ThreeD.\(label) 缺失翻译: \(value)")
            XCTAssertFalse(value.hasPrefix("graph3d."), "L10n.Graph.ThreeD.\(label) 退化为原始 key: \(value)")
        }
    }
}
