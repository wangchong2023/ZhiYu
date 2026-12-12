//
//  Graph3DWebViewCoordinator.swift
//  UFPDesignSystem
//
//  Created by Antigravity on 2026/12/10.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[UFPDesignSystem] 3D 图谱 WebKit 适配器
//  核心职责：封装 iOS 与 macOS 共用的 WKWebView 配置、Graph3DWeakScriptMessageHandler 弱引用防泄漏代理、
//           首屏 ready 前指令队列缓冲、状态增量下发及 WebContent 进程崩溃自动恢复逻辑。
//

#if canImport(WebKit) && (canImport(UIKit) || canImport(AppKit))
import Foundation
import WebKit

// MARK: - 弱引用脚本消息代理

/// 解除 WKUserContentController 对 Coordinator 的强引用循环
final class Graph3DWeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    private(set) weak var delegate: WKScriptMessageHandler?

    init(delegate: WKScriptMessageHandler) {
        self.delegate = delegate
        super.init()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

// MARK: - 脚本求值器抽象（用于核心协调逻辑与测试解耦）

/// WebView JS 执行与重加载接口，允许单测注入替身验证竞态缓冲与崩溃恢复
@MainActor
protocol Graph3DWebEvaluating: AnyObject {
    func evaluateGraphJavaScript(_ script: String)
    func reloadGraphHost()
}

extension WKWebView: Graph3DWebEvaluating {
    func evaluateGraphJavaScript(_ script: String) {
        evaluateJavaScript(script, completionHandler: nil)
    }

    func reloadGraphHost() {
        loadHostPageIfAvailable()
    }

    /// 从包资源离线加载渲染宿主页，读取权限限于图谱资源目录。
    func loadHostPageIfAvailable() {
        guard let hostURL = Graph3DBridgeConfig.hostURL else {
            return
        }
        loadFileURL(hostURL, allowingReadAccessTo: hostURL.deletingLastPathComponent())
    }
}

// MARK: - 跨平台共享协调器

/// 管理 Swift ↔ JS 状态同步、防竞态缓冲与进程中断恢复的共享协调器
@MainActor
final class Graph3DWebViewCoordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    var onNodeTap: (UUID?) -> Void
    var onFPSUpdate: (Int) -> Void
    var onRendered: () -> Void

    private(set) var isReady = false
    private(set) var pendingPayload: Graph3DPayload?
    private(set) var pendingOptions: Graph3DRenderOptions?
    private(set) var pendingSelectedID: UUID??

    private var lastAppliedPayload: Graph3DPayload?
    private var lastAppliedOptions: Graph3DRenderOptions?
    private var lastAppliedSelectedID: UUID??
    private var pendingCameraAction: Graph3DCameraAction?
    private var lastHandledCameraActionID: UUID?

    private weak var evaluator: (any Graph3DWebEvaluating)?
    private let encoder = JSONEncoder()

    init(
        onNodeTap: @escaping (UUID?) -> Void,
        onFPSUpdate: @escaping (Int) -> Void,
        onRendered: @escaping () -> Void = {}
    ) {
        self.onNodeTap = onNodeTap
        self.onFPSUpdate = onFPSUpdate
        self.onRendered = onRendered
        super.init()
    }

    /// 绑定执行器（生产环境为 WKWebView，单测为轻量替身）
    func attach(evaluator: any Graph3DWebEvaluating) {
        self.evaluator = evaluator
    }

    /// 创建统一配置的跨平台 WKWebView 并加载离线 3D 图谱宿主页
    func makeConfiguredWebView(platformSetup: (WKWebView) -> Void) -> WKWebView {
        let config = WKWebViewConfiguration()
        let contentController = WKUserContentController()
        contentController.add(
            Graph3DWeakScriptMessageHandler(delegate: self),
            name: Graph3DBridgeConfig.messageHandlerName
        )
        config.userContentController = contentController

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        platformSetup(webView)
        attach(evaluator: webView)
        webView.loadHostPageIfAvailable()
        return webView
    }

    /// 视图拆卸时移除消息处理器与代理，杜绝资源残留
    static func cleanup(webView: WKWebView) {
        webView.configuration.userContentController.removeScriptMessageHandler(
            forName: Graph3DBridgeConfig.messageHandlerName
        )
        webView.navigationDelegate = nil
    }

    /// 同步最新业务状态到 WebGL 引擎；未 ready 时先缓冲并在首帧就绪后自动冲洗
    func syncState(
        payload: Graph3DPayload,
        options: Graph3DRenderOptions,
        selectedNodeID: UUID?,
        cameraAction: Graph3DCameraAction?
    ) {
        if !isReady || lastAppliedPayload != payload {
            pendingPayload = payload
        }
        if !isReady || lastAppliedOptions != options {
            pendingOptions = options
        }
        if !isReady || lastAppliedSelectedID != .some(selectedNodeID) {
            pendingSelectedID = .some(selectedNodeID)
        }

        if let cameraAction, cameraAction.id != lastHandledCameraActionID {
            pendingCameraAction = cameraAction
        }
        if isReady {
            flushPendingUpdates()
        }
    }

    /// 将缓冲的末态一次性按序下发给 JS 引擎
    private func flushPendingUpdates() {
        guard let evaluator else { return }

        if let payload = pendingPayload {
            pendingPayload = nil
            lastAppliedPayload = payload
            if let json = encodeJSONString(payload) {
                evaluator.evaluateGraphJavaScript(
                    Graph3DBridgeConfig.JSMethod.setGraphDataPrefix + json + Graph3DBridgeConfig.JSMethod.callSuffix
                )
            }
        }

        if let options = pendingOptions {
            pendingOptions = nil
            lastAppliedOptions = options
            if let json = encodeJSONString(options) {
                evaluator.evaluateGraphJavaScript(
                    Graph3DBridgeConfig.JSMethod.setOptionsPrefix + json + Graph3DBridgeConfig.JSMethod.callSuffix
                )
            }
        }

        if let selectedWrapped = pendingSelectedID {
            pendingSelectedID = nil
            lastAppliedSelectedID = .some(selectedWrapped)
            let arg = selectedWrapped.flatMap { encodeJSONString($0.uuidString) } ?? Graph3DBridgeConfig.JSMethod.nullLiteral
            evaluator.evaluateGraphJavaScript(
                Graph3DBridgeConfig.JSMethod.selectNodePrefix + arg + Graph3DBridgeConfig.JSMethod.callSuffix
            )
        }
        if let action = pendingCameraAction {
            pendingCameraAction = nil
            lastHandledCameraActionID = action.id
            dispatchCameraCommand(action.command)
        }
    }

    private func dispatchCameraCommand(_ command: Graph3DCameraCommand) {
        guard let evaluator, let arg = encodeJSONString(command.rawValue) else { return }
        evaluator.evaluateGraphJavaScript(
            Graph3DBridgeConfig.JSMethod.cameraControlPrefix + arg + Graph3DBridgeConfig.JSMethod.callSuffix
        )
    }

    private func encodeJSONString<T: Encodable>(_ value: T) -> String? {
        guard let data = try? encoder.encode(value) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - 入站消息处理

    /// 供 WKScriptMessageHandler 与测试替身复用的统一报文分发入口
    func handleIncomingMessageBody(_ body: Any) {
        guard let event = Graph3DHostEvent.parse(from: body) else { return }
        switch event {
        case .ready:
            isReady = true
            flushPendingUpdates()
        case .rendered:
            onRendered()
        case .nodeTap(let uuid):
            // 同步更新本地已应用缓存，避免 Swift 回写同一选中态导致冗余聚焦动画
            lastAppliedSelectedID = .some(uuid)
            onNodeTap(uuid)
        case .fps(let fps):
            onFPSUpdate(fps)
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        handleIncomingMessageBody(message.body)
    }

    // MARK: - WebContent 进程异常终止自动恢复

    /// 供 WKNavigationDelegate 与单测复用的进程中断恢复入口
    func handleProcessTermination() {
        isReady = false
        if pendingPayload == nil {
            pendingPayload = lastAppliedPayload
        }
        if pendingOptions == nil {
            pendingOptions = lastAppliedOptions
        }
        if pendingSelectedID == nil, let lastSelected = lastAppliedSelectedID {
            pendingSelectedID = .some(lastSelected)
        }
        evaluator?.reloadGraphHost()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        handleProcessTermination()
    }
}
#endif
