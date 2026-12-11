//
//  iOSGraph3DWebView.swift
//  UFPDesignSystem
//
//  Created by Antigravity on 2026/12/10.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[UFPDesignSystem] 平台适配层
//  核心职责：iOS/iPadOS 平台 3d-force-graph WKWebView 宿主容器（UIViewRepresentable），
//           保持纯正表现层解耦并复用 Graph3DWebViewCoordinator 处理桥接通信与生命周期恢复。
//

#if canImport(WebKit) && canImport(UIKit)
import SwiftUI
import WebKit

/// iOS / iPadOS 平台 3D 图谱 WebGL 容器
struct Graph3DPlatformWebView: UIViewRepresentable {
    let payload: Graph3DPayload
    let options: Graph3DRenderOptions
    let selectedNodeID: UUID?
    let cameraAction: Graph3DCameraAction?
    let onNodeTap: (UUID?) -> Void
    let onFPSUpdate: (Int) -> Void
    let onRendered: () -> Void

    func makeCoordinator() -> Graph3DWebViewCoordinator {
        Graph3DWebViewCoordinator(onNodeTap: onNodeTap, onFPSUpdate: onFPSUpdate, onRendered: onRendered)
    }

    func makeUIView(context: Context) -> WKWebView {
        let webView = context.coordinator.makeConfiguredWebView { view in
            view.isOpaque = false
            view.backgroundColor = .clear
            view.scrollView.backgroundColor = .clear
            view.scrollView.isScrollEnabled = false
            view.scrollView.bounces = false
            view.scrollView.contentInsetAdjustmentBehavior = .never
        }
        context.coordinator.syncState(
            payload: payload,
            options: options,
            selectedNodeID: selectedNodeID,
            cameraAction: cameraAction
        )
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.onNodeTap = onNodeTap
        context.coordinator.onFPSUpdate = onFPSUpdate
        context.coordinator.onRendered = onRendered
        context.coordinator.syncState(
            payload: payload,
            options: options,
            selectedNodeID: selectedNodeID,
            cameraAction: cameraAction
        )
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Graph3DWebViewCoordinator) {
        Graph3DWebViewCoordinator.cleanup(webView: uiView)
    }
}
#endif
