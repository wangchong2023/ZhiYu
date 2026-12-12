//
//  Graph3DBridgeModels.swift
//  UFPDesignSystem
//
//  Created by Antigravity on 2026/12/10.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[UFPDesignSystem] 开源渲染适配层
//  核心职责：定义 Swift 与离线 3d-force-graph WebGL 容器之间的强类型通信载荷、配置常量与入站报文安全解析器。
//

import CoreFoundation
import Foundation

// MARK: - 3D 图谱桥接常量配置

/// Swift ↔ 3d-force-graph 双向通信协议与渲染参数常量集
enum Graph3DBridgeConfig {
    /// WKScriptMessageHandler 注册频道名
    static let messageHandlerName = "ufpGraph"
    /// 离线 WebGL 资源目录及宿主页文件名
    static let resourceDirectory = "Graph3D"
    static let hostHTMLFileName = "graph3d"
    static let hostHTMLFileExtension = "html"

    static var hostURL: URL? {
        Bundle.module.url(
            forResource: hostHTMLFileName,
            withExtension: hostHTMLFileExtension,
            subdirectory: resourceDirectory
        )
    }

    /// WebGL 真实 FPS 采样安全边界
    enum FPSBounds {
        static let min = 0
        static let max = 120
    }

    /// 节点入站/出站 JS 事件字段与类型名
    enum MessageKey {
        static let type = "type"
        static let nodeId = "nodeId"
        static let value = "value"
    }

    /// JS → Swift 事件类型标识
    enum EventType {
        static let ready = "ready"
        /// 首帧真正绘制出节点后回传，用于收起原生加载占位
        static let rendered = "rendered"
        static let nodeTap = "nodeTap"
        static let fps = "fps"
    }

    /// Swift → JS 调用函数模板
    enum JSMethod {
        static let setGraphDataPrefix = "window.UFPGraph && window.UFPGraph.setGraphData("
        static let selectNodePrefix = "window.UFPGraph && window.UFPGraph.selectNode("
        static let setOptionsPrefix = "window.UFPGraph && window.UFPGraph.setOptions("
        static let cameraControlPrefix = "window.UFPGraph && window.UFPGraph.cameraControl("
        static let callSuffix = ");"
        static let nullLiteral = "null"
    }
}

// MARK: - JS → Swift 入站事件模型

/// WebGL 容器回传给 Swift 层的强类型事件
enum Graph3DHostEvent: Equatable, Sendable {
    case ready
    case rendered
    case nodeTap(UUID?)
    case fps(Int)

    /// 安全解析来自 WKScriptMessage.body 的不可信字典报文，拒绝畸形、非有限数值与布尔伪装数值
    static func parse(from body: Any) -> Graph3DHostEvent? {
        guard let dict = body as? [String: Any],
              let eventType = dict[Graph3DBridgeConfig.MessageKey.type] as? String else {
            return nil
        }

        switch eventType {
        case Graph3DBridgeConfig.EventType.ready:
            return .ready

        case Graph3DBridgeConfig.EventType.rendered:
            return .rendered

        case Graph3DBridgeConfig.EventType.nodeTap:
            let rawNodeID = dict[Graph3DBridgeConfig.MessageKey.nodeId]
            if rawNodeID == nil || rawNodeID is NSNull {
                return .nodeTap(nil)
            }
            guard let idString = rawNodeID as? String,
                  let uuid = UUID(uuidString: idString) else {
                // 非法非空 nodeId 字符串直接丢弃，防止错误清除当前有效选态
                return nil
            }
            return .nodeTap(uuid)

        case Graph3DBridgeConfig.EventType.fps:
            guard let num = dict[Graph3DBridgeConfig.MessageKey.value] as? NSNumber,
                  CFGetTypeID(num) != CFBooleanGetTypeID() else {
                return nil
            }
            let rawFPS = num.doubleValue
            guard rawFPS.isFinite else {
                return nil
            }
            let clamped = min(
                Double(Graph3DBridgeConfig.FPSBounds.max),
                max(Double(Graph3DBridgeConfig.FPSBounds.min), rawFPS.rounded())
            )
            return .fps(Int(clamped))

        default:
            return nil
        }
    }
}
