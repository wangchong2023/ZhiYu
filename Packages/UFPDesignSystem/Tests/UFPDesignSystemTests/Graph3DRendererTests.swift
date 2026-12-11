//
//  Graph3DRendererTests.swift
//  UFPDesignSystemTests
//
//  系统层级：[UFPDesignSystem] 适配层测试
//  核心职责：验证图谱离线资源、桥接消息与引擎恢复。
//

#if os(iOS) || os(macOS)
import XCTest

@testable import UFPDesignSystem

// MARK: - 脚本求值测试替身

@MainActor
private final class SpyGraph3DWebEvaluator: Graph3DWebEvaluating {
    var evaluatedScripts: [String] = []
    var reloadCount = 0

    func evaluateGraphJavaScript(_ script: String) {
        evaluatedScripts.append(script)
    }

    func reloadGraphHost() {
        reloadCount += 1
    }
}

@MainActor
final class Graph3DRendererTests: XCTestCase {
    // MARK: - TC-GRF3D-06: 恶意/畸形 JS 入站报文校验

    func testTC_GRF3D_06_MalformedHostEventsRejectedOrClamped() {
        // 1. 缺 type 或非字典
        XCTAssertNil(Graph3DHostEvent.parse(from: "invalid"))
        XCTAssertNil(Graph3DHostEvent.parse(from: [:]))
        XCTAssertNil(Graph3DHostEvent.parse(from: [Graph3DBridgeConfig.MessageKey.type: "unknownEvent"]))

        // 2. 非法 UUID 字符串：必须返回 nil，不能退化为 nodeTap(nil) 误清有效选态
        XCTAssertNil(Graph3DHostEvent.parse(from: [
            Graph3DBridgeConfig.MessageKey.type: Graph3DBridgeConfig.EventType.nodeTap,
            Graph3DBridgeConfig.MessageKey.nodeId: "not-a-valid-uuid"
        ]))

        // 3. NSNull 与合法 UUID
        XCTAssertEqual(
            Graph3DHostEvent.parse(from: [
                Graph3DBridgeConfig.MessageKey.type: Graph3DBridgeConfig.EventType.nodeTap,
                Graph3DBridgeConfig.MessageKey.nodeId: NSNull()
            ]),
            .nodeTap(nil)
        )
        let expectedUUID = UUID()
        XCTAssertEqual(
            Graph3DHostEvent.parse(from: [
                Graph3DBridgeConfig.MessageKey.type: Graph3DBridgeConfig.EventType.nodeTap,
                Graph3DBridgeConfig.MessageKey.nodeId: expectedUUID.uuidString
            ]),
            .nodeTap(expectedUUID)
        )

        // 4. FPS 拦截布尔伪装、NaN/Infinity 与极值钳位
        XCTAssertNil(Graph3DHostEvent.parse(from: [
            Graph3DBridgeConfig.MessageKey.type: Graph3DBridgeConfig.EventType.fps,
            Graph3DBridgeConfig.MessageKey.value: NSNumber(value: true)
        ]))
        XCTAssertNil(Graph3DHostEvent.parse(from: [
            Graph3DBridgeConfig.MessageKey.type: Graph3DBridgeConfig.EventType.fps,
            Graph3DBridgeConfig.MessageKey.value: Double.nan
        ]))
        XCTAssertNil(Graph3DHostEvent.parse(from: [
            Graph3DBridgeConfig.MessageKey.type: Graph3DBridgeConfig.EventType.fps,
            Graph3DBridgeConfig.MessageKey.value: Double.infinity
        ]))
        XCTAssertEqual(
            Graph3DHostEvent.parse(from: [
                Graph3DBridgeConfig.MessageKey.type: Graph3DBridgeConfig.EventType.fps,
                Graph3DBridgeConfig.MessageKey.value: -42
            ]),
            .fps(Graph3DBridgeConfig.FPSBounds.min)
        )
        XCTAssertEqual(
            Graph3DHostEvent.parse(from: [
                Graph3DBridgeConfig.MessageKey.type: Graph3DBridgeConfig.EventType.fps,
                Graph3DBridgeConfig.MessageKey.value: 9999
            ]),
            .fps(Graph3DBridgeConfig.FPSBounds.max)
        )
    }

    // MARK: - TC-GRF3D-07: 首屏 ready 前竞态缓冲与冲洗顺序

    func testTC_GRF3D_07_PreReadyBufferingAndOrderedFlush() {
        let spy = SpyGraph3DWebEvaluator()
        let coordinator = Graph3DWebViewCoordinator(onNodeTap: { _ in }, onFPSUpdate: { _ in })
        coordinator.attach(evaluator: spy)

        let id1 = UUID()
        let node1 = Graph3DNodePayload(
            id: id1,
            title: "Node1",
            colorHex: "#c084fc",
            degree: 0,
            isPinned: false
        )
        let payload1 = Graph3DPayload(nodes: [node1], links: [])
        let options1 = Graph3DRenderOptions(autoRotate: false, showParticles: true, showLabels: true)
        let options2 = Graph3DRenderOptions(autoRotate: true, showParticles: false, showLabels: true)

        coordinator.syncState(payload: payload1, options: options1, selectedNodeID: nil, cameraAction: nil)
        coordinator.syncState(payload: payload1, options: options2, selectedNodeID: id1, cameraAction: nil)

        XCTAssertFalse(coordinator.isReady)
        XCTAssertTrue(spy.evaluatedScripts.isEmpty, "ready 回传前绝不可向未就绪页面盲目派发 JS 脚本")

        coordinator.handleIncomingMessageBody([Graph3DBridgeConfig.MessageKey.type: Graph3DBridgeConfig.EventType.ready])
        XCTAssertTrue(coordinator.isReady)
        XCTAssertEqual(spy.evaluatedScripts.count, 3, "就绪后应将去重收敛的末态一次性按序冲洗（data/options/selectNode）")
        XCTAssertTrue(spy.evaluatedScripts[0].hasPrefix(Graph3DBridgeConfig.JSMethod.setGraphDataPrefix))
        XCTAssertTrue(spy.evaluatedScripts[1].hasPrefix(Graph3DBridgeConfig.JSMethod.setOptionsPrefix))
        XCTAssertTrue(spy.evaluatedScripts[2].hasPrefix(Graph3DBridgeConfig.JSMethod.selectNodePrefix))

        // 同一状态重复 syncState 不应重发无意义的全量刷新，但新的相机动作应立即派发
        spy.evaluatedScripts.removeAll()
        let action = Graph3DCameraAction(command: .reset)
        coordinator.syncState(payload: payload1, options: options2, selectedNodeID: id1, cameraAction: action)
        XCTAssertEqual(spy.evaluatedScripts.count, 1)
        XCTAssertTrue(spy.evaluatedScripts[0].hasPrefix(Graph3DBridgeConfig.JSMethod.cameraControlPrefix))
    }

    // MARK: - TC-GRF3D-08: 弱引用防内存泄漏与 WebContent 进程异常终止自动恢复

    func testTC_GRF3D_08_WeakScriptHandlerDeallocationAndProcessTerminationRecovery() {
        weak var weakCoordinator: Graph3DWebViewCoordinator?
        var strongHandler: Graph3DWeakScriptMessageHandler?

        autoreleasepool {
            let coordinator = Graph3DWebViewCoordinator(onNodeTap: { _ in }, onFPSUpdate: { _ in })
            weakCoordinator = coordinator
            strongHandler = Graph3DWeakScriptMessageHandler(delegate: coordinator)
            XCTAssertNotNil(strongHandler?.delegate)
        }

        XCTAssertNil(weakCoordinator, "Graph3DWeakScriptMessageHandler 绝不可形成阻止 Coordinator 释放的强引用环")
        XCTAssertNil(strongHandler?.delegate)

        // 验证进程终止后的自动重加载与状态恢复
        let spy = SpyGraph3DWebEvaluator()
        let coordinator = Graph3DWebViewCoordinator(onNodeTap: { _ in }, onFPSUpdate: { _ in })
        coordinator.attach(evaluator: spy)

        let idA = UUID()
        let payload = Graph3DPayload(
            nodes: [
                Graph3DNodePayload(
                    id: idA,
                    title: "A",
                    colorHex: "#60a5fa",
                    degree: 0,
                    isPinned: false
                )
            ],
            links: []
        )
        let options = Graph3DRenderOptions(autoRotate: true, showParticles: true, showLabels: false)
        coordinator.syncState(payload: payload, options: options, selectedNodeID: idA, cameraAction: nil)
        coordinator.handleIncomingMessageBody([Graph3DBridgeConfig.MessageKey.type: Graph3DBridgeConfig.EventType.ready])
        spy.evaluatedScripts.removeAll()

        coordinator.handleProcessTermination()
        XCTAssertFalse(coordinator.isReady, "进程异常终止后必须复位 isReady 状态")
        XCTAssertEqual(spy.reloadCount, 1, "进程终止回调必须自动触发宿主页面重加载")
        XCTAssertNotNil(coordinator.pendingPayload, "必须保留最近有效载荷以供恢复后自动重放")

        coordinator.handleIncomingMessageBody([Graph3DBridgeConfig.MessageKey.type: Graph3DBridgeConfig.EventType.ready])
        XCTAssertEqual(spy.evaluatedScripts.count, 3, "重加载 ready 后必须自动恢复数据、开关与选态")
    }

    func testGraph3DWebViewCoordinator_LifecycleAndSelectionSync() {
        var tappedNodeID: UUID?
        var reportedFPS: Int?
        let coordinator = Graph3DWebViewCoordinator(
            onNodeTap: { uuid in tappedNodeID = uuid },
            onFPSUpdate: { fps in reportedFPS = fps }
        )

        coordinator.handleIncomingMessageBody([
            Graph3DBridgeConfig.MessageKey.type: Graph3DBridgeConfig.EventType.nodeTap,
            Graph3DBridgeConfig.MessageKey.nodeId: NSNull()
        ])
        XCTAssertNil(tappedNodeID)

        let targetID = UUID()
        coordinator.handleIncomingMessageBody([
            Graph3DBridgeConfig.MessageKey.type: Graph3DBridgeConfig.EventType.nodeTap,
            Graph3DBridgeConfig.MessageKey.nodeId: targetID.uuidString
        ])
        XCTAssertEqual(tappedNodeID, targetID)

        coordinator.handleIncomingMessageBody([
            Graph3DBridgeConfig.MessageKey.type: Graph3DBridgeConfig.EventType.fps,
            Graph3DBridgeConfig.MessageKey.value: 58
        ])
        XCTAssertEqual(reportedFPS, 58)
    }

    // MARK: - TC-GRF3D-13: 首帧渲染完成事件契约（JS → Swift → SwiftUI）

    /// 覆盖：宿主页派发字符串与桥接常量一致、事件解析、协调器回调，防止单侧改名导致加载占位永不收起。
    func testTC_GRF3D_13_FirstFrameRenderedEventContract() throws {
        // 1. 宿主页实际派发的字符串必须引用同一桥接常量
        let hostURL = try XCTUnwrap(Graph3DBridgeConfig.hostURL)
        let html = try String(contentsOf: hostURL, encoding: .utf8)
        XCTAssertTrue(
            html.contains("postEvent({ type: \"\(Graph3DBridgeConfig.EventType.rendered)\" })"),
            "宿主页必须使用 Graph3DBridgeConfig.EventType.rendered 派发首帧事件"
        )

        // 2. 仅携带正确 type 的报文才映射为 .rendered
        XCTAssertEqual(
            Graph3DHostEvent.parse(from: [
                Graph3DBridgeConfig.MessageKey.type: Graph3DBridgeConfig.EventType.rendered
            ]),
            .rendered
        )

        // 3. 每次首帧绘制完成都回传原生层，由 SwiftUI 侧幂等收起占位
        var renderedCount = 0
        let coordinator = Graph3DWebViewCoordinator(
            onNodeTap: { _ in },
            onFPSUpdate: { _ in },
            onRendered: { renderedCount += 1 }
        )
        let renderedMessage = [Graph3DBridgeConfig.MessageKey.type: Graph3DBridgeConfig.EventType.rendered]
        coordinator.handleIncomingMessageBody(renderedMessage)
        coordinator.handleIncomingMessageBody(renderedMessage)
        XCTAssertEqual(renderedCount, 2)
    }

    // MARK: - TC-GRF3D-14: 首帧预算与渲染守卫

    /// 覆盖：几何细分与预热成本常量化、粒子首帧后启用、材质分帧刷新与辉光层已移除。
    func testTC_GRF3D_14_FirstFrameBudgetGuards() throws {
        let hostURL = try XCTUnwrap(Graph3DBridgeConfig.hostURL)
        let html = try String(contentsOf: hostURL, encoding: .utf8)

        // 首帧几何与物理预热必须走常量，并保留大图降级阈值
        XCTAssertTrue(html.contains("const NODE_RESOLUTION_DETAILED = 16"))
        XCTAssertTrue(html.contains("const NODE_RESOLUTION_PERFORMANCE = 10"))
        XCTAssertTrue(html.contains("const NODE_RESOLUTION_DETAILED_LIMIT = 200"))
        XCTAssertTrue(html.contains(".nodeResolution(NODE_RESOLUTION_DETAILED)"))

        // 球体首帧低分段快速出图，首帧可见后升级到高分段消除多边形棱角
        XCTAssertTrue(html.contains("const NODE_RESOLUTION_REFINED = 32"))
        XCTAssertTrue(html.contains("const NODE_RESOLUTION_REFINED_LARGE = 20"))
        XCTAssertTrue(html.contains("refineNodeResolution()"))
        XCTAssertTrue(html.contains("function targetResolution()"))
        XCTAssertTrue(html.contains("isResolutionRefined"))
        XCTAssertTrue(html.contains(".warmupTicks(WARMUP_TICKS)"))
        XCTAssertFalse(html.contains("GLOW_MAX_NODE_COUNT"), "辉光层已移除，宿主页不得残留辉光开关常量")

        // 粒子在首次构图后延后启用，用户手动切换时才立即生效
        XCTAssertTrue(html.contains("if (!state.options.showParticles || !particlesReady) return 0;"))
        XCTAssertTrue(html.contains("scheduleParticlesAfterFirstFrame()"))
        XCTAssertTrue(html.contains("particlesReady = Boolean(state.options.showParticles);"))

        // 材质刷新分摊到连续动画帧
        XCTAssertTrue(html.contains("decorationPassesRemaining -= 1;"))

        // 节点按度数形成尺寸层级；辉光会干扰阅读，宿主页不得再引入辉光层
        XCTAssertTrue(html.contains("const NODE_VAL_EXPONENT = 1.4"))
        XCTAssertTrue(html.contains("const NODE_VAL_FACTOR = 1.6"))
        XCTAssertFalse(html.contains("glow-layer"))
        XCTAssertFalse(html.contains("node-glow"))
        XCTAssertFalse(html.contains("__ufpHalo"), "球壳光晕已移除，宿主页不得重新挂载 halo Mesh")
        XCTAssertTrue(html.contains(".linkCurvature(LINK_CURVATURE)"))
    }

    func testReloadUsesLatestStateAndDeliversPendingCameraActionOnce() {
        let spy = SpyGraph3DWebEvaluator()
        let coordinator = Graph3DWebViewCoordinator(onNodeTap: { _ in }, onFPSUpdate: { _ in })
        coordinator.attach(evaluator: spy)
        let original = Graph3DRenderOptions(autoRotate: false, showParticles: true, showLabels: true)
        let transient = Graph3DRenderOptions(autoRotate: true, showParticles: true, showLabels: true)
        let ready = [Graph3DBridgeConfig.MessageKey.type: Graph3DBridgeConfig.EventType.ready]
        let action = Graph3DCameraAction(command: .zoomIn)
        coordinator.syncState(payload: .empty, options: original, selectedNodeID: nil, cameraAction: nil)
        coordinator.handleIncomingMessageBody(ready)
        let originalScripts = spy.evaluatedScripts
        spy.evaluatedScripts.removeAll()

        coordinator.handleProcessTermination()
        coordinator.syncState(payload: .empty, options: transient, selectedNodeID: UUID(), cameraAction: action)
        coordinator.syncState(payload: .empty, options: original, selectedNodeID: nil, cameraAction: action)
        coordinator.handleIncomingMessageBody(ready)
        coordinator.syncState(payload: .empty, options: original, selectedNodeID: nil, cameraAction: action)

        XCTAssertEqual(spy.evaluatedScripts.count, originalScripts.count + 1)
        XCTAssertTrue(spy.evaluatedScripts.contains { $0.contains(#""autoRotate":false"#) })
        XCTAssertTrue(spy.evaluatedScripts.contains { $0.contains("selectNode(null)") })
        XCTAssertTrue(spy.evaluatedScripts.last?.contains(#"cameraControl("zoomIn")"#) == true)
    }

    func testOfflineHostAndScriptArePackagedTogether() throws {
        let hostURL = try XCTUnwrap(Graph3DBridgeConfig.hostURL)
        let scriptURL = hostURL.deletingLastPathComponent()
            .appendingPathComponent("3d-force-graph.min.js")
        let html = try String(contentsOf: hostURL, encoding: .utf8)
        let script = try String(contentsOf: scriptURL, encoding: .utf8)
        XCTAssertTrue(html.contains("<script src=\"3d-force-graph.min.js\">"))
        XCTAssertTrue(script.hasPrefix("// Version 1.80.3 3d-force-graph"))
    }
}
#endif
