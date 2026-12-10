//
//  Graph3DRenderModels.swift
//  UFPDesignSystem
//
//  Created by Antigravity on 2026/12/10.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[UFPDesignSystem] 开源渲染适配层
//  核心职责：定义渲染器公开的节点、边、渲染选项与相机指令。
//

import Foundation

// MARK: - Swift → JS 传输模型

/// 3D 图谱节点 DTO
public struct Graph3DNodePayload: Codable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let colorHex: String
    public let degree: Int
    public let isPinned: Bool

    /// 创建渲染节点，节点 ID 用于连线和双向选中。
    public init(id: UUID, title: String, colorHex: String, degree: Int, isPinned: Bool) {
        self.id = id
        self.title = title
        self.colorHex = colorHex
        self.degree = degree
        self.isPinned = isPinned
    }
}

/// 3D 图谱有向边 DTO
public struct Graph3DLinkPayload: Codable, Equatable, Sendable {
    public let source: UUID
    public let target: UUID

    /// 创建从 source 指向 target 的连线。
    public init(source: UUID, target: UUID) {
        self.source = source
        self.target = target
    }
}

/// 3D 图谱全量快照载荷
public struct Graph3DPayload: Codable, Equatable, Sendable {
    public let nodes: [Graph3DNodePayload]
    public let links: [Graph3DLinkPayload]

    public static let empty = Graph3DPayload(nodes: [], links: [])

    /// 创建图谱快照，连线端点应属于该快照。
    public init(nodes: [Graph3DNodePayload], links: [Graph3DLinkPayload]) {
        self.nodes = nodes
        self.links = links
    }
}

/// 3D 图谱交互与特效开关配置
public struct Graph3DRenderOptions: Codable, Equatable, Sendable {
    public let autoRotate: Bool
    public let showParticles: Bool
    public let showLabels: Bool

    /// 组合可独立控制的渲染选项。
    public init(autoRotate: Bool, showParticles: Bool, showLabels: Bool) {
        self.autoRotate = autoRotate
        self.showParticles = showParticles
        self.showLabels = showLabels
    }
}

/// 3D 相机快捷控制指令
public enum Graph3DCameraCommand: String, Codable, Sendable {
    case reset
    case zoomIn
    case zoomOut
}

/// 带唯一触发 ID 的相机操作令牌，确保连续点击同一按钮仍能稳定响应
public struct Graph3DCameraAction: Equatable, Sendable {
    public let id: UUID
    public let command: Graph3DCameraCommand

    public init(id: UUID = UUID(), command: Graph3DCameraCommand) {
        self.id = id
        self.command = command
    }
}
