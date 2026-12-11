//
//  MacGraph3DWebView.swift
//  UFPDesignSystem
//
//  Created by Antigravity on 2026/12/10.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[UFPDesignSystem] 平台适配层
//  核心职责：macOS 原生端 3d-force-graph WKWebView 宿主容器（NSViewRepresentable），
//           复用 Graph3DWebViewCoordinator 处理透明背景、桥接通信与进程异常恢复。
//

#if canImport(WebKit) && canImport(AppKit) && !canImport(UIKit)
import SwiftUI
import WebKit

private enum Graph3DMacHostSpec {
    static let drawsBackgroundKey = "drawsBackground"
}

/// macOS 平台 3D 图谱 WebGL 容器
struct Graph3DPlatformWebView: NSViewRepresentable {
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

    func makeNSView(context: Context) -> WKWebView {
        let webView = context.coordinator.makeConfiguredWebView { view in
            view.setValue(false, forKey: Graph3DMacHostSpec.drawsBackgroundKey)
        }
        context.coordinator.syncState(
            payload: payload,
            options: options,
            selectedNodeID: selectedNodeID,
            cameraAction: cameraAction
        )
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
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

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Graph3DWebViewCoordinator) {
        Graph3DWebViewCoordinator.cleanup(webView: nsView)
    }
}
#endif
