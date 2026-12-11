//
//  AppGraph3DView.swift
//  UFPDesignSystem
//
//  系统层级：[UFPDesignSystem] 开源渲染适配层
//  核心职责：提供不依赖 WebKit 类型的 SwiftUI 3D 图谱组件。
//

import SwiftUI

/// 展示离线 3D 图谱，并将选中操作和帧率回传给调用方。
@MainActor
public struct AppGraph3DView: View {
    private let payload: Graph3DPayload
    private let options: Graph3DRenderOptions
    private let selectedNodeID: UUID?
    private let cameraAction: Graph3DCameraAction?
    private let onNodeTap: (UUID?) -> Void
    private let onFPSUpdate: (Int) -> Void
    private let onRendered: () -> Void

    /// 接收当前渲染状态，由适配层维护离线引擎和原生宿主的生命周期。
    public init(
        payload: Graph3DPayload,
        options: Graph3DRenderOptions,
        selectedNodeID: UUID?,
        cameraAction: Graph3DCameraAction?,
        onNodeTap: @escaping (UUID?) -> Void,
        onFPSUpdate: @escaping (Int) -> Void,
        onRendered: @escaping () -> Void = {}
    ) {
        self.payload = payload
        self.options = options
        self.selectedNodeID = selectedNodeID
        self.cameraAction = cameraAction
        self.onNodeTap = onNodeTap
        self.onFPSUpdate = onFPSUpdate
        self.onRendered = onRendered
    }

    public var body: some View {
        #if canImport(WebKit) && (canImport(UIKit) || canImport(AppKit))
        Graph3DPlatformWebView(
            payload: payload,
            options: options,
            selectedNodeID: selectedNodeID,
            cameraAction: cameraAction,
            onNodeTap: onNodeTap,
            onFPSUpdate: onFPSUpdate,
            onRendered: onRendered
        )
        #else
        EmptyView()
        #endif
    }
}
