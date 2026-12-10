//
//  Graph3DDataBuilder.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/12/10.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层 / 3D 图谱数据适配
//  核心职责：将 KnowledgePage 领域模型高效（O(N+E)）映射为 通用 3D 渲染载荷，
//           执行自环过滤、悬空边剔除、无向去重、控制符清洗与 Emoji 安全截断。
//

import Foundation
import UFPDesignSystem

/// 3D 图谱数据构图结果
struct Graph3DBuildResult: Equatable, Sendable {
    let payload: Graph3DPayload
    /// 经当前可见集校验后的选中节点 ID（若原选态已被过滤则自动置空，避免幽灵浮栏）
    let validatedSelectedID: UUID?
    /// 当前选中节点的一阶邻居有序 ID 列表
    let neighborIDs: [UUID]
}

/// 3D 图谱纯数据构图器
enum Graph3DDataBuilder {
    static let defaultTitleMaxCharacters = 36
    private static let ellipsisSuffix = "…"
    private static let zeroCount = 0
    private static let degreeIncrement = 1
    private static let edgeKeySeparator = "|"
    private static let whitespaceReplacement = " "

    /// 3D 节点语义色板（匹配宇宙深海夜景对比度）
    private enum SemanticColorHex {
        static let concept = "#c084fc"
        static let comparison = "#fbbf24"
        static let entity = "#38bdf8"
        static let source = "#34d399"
        static let raw = "#94a3b8"
    }

    /// 将知识页面列表构建为去重、闭合且 XSS/超长字符安全的 3D 图谱载荷
    static func build(
        pages: [KnowledgePage],
        filterType: PageType?,
        selectedNodeID: UUID?
    ) -> Graph3DBuildResult {
        let visiblePages = filterType == nil ? pages : pages.filter { $0.pageType == filterType }
        guard !visiblePages.isEmpty else {
            return Graph3DBuildResult(payload: .empty, validatedSelectedID: nil, neighborIDs: [])
        }

        let visibleIDs = Set(visiblePages.map(\.id))
        // 遇到同名页面时保留首条记录，避免 Dictionary(uniqueKeysWithValues:) 致命崩溃
        let titleToID = Dictionary(
            visiblePages.map { ($0.title, $0.id) },
            uniquingKeysWith: { first, _ in first }
        )

        var seenEdgeKeys = Set<String>()
        var links: [Graph3DLinkPayload] = []
        var inDegrees: [UUID: Int] = [:]
        var outDegrees: [UUID: Int] = [:]

        for page in visiblePages {
            for linkTitle in page.outgoingLinks {
                guard let targetID = titleToID[linkTitle] else { continue }
                appendEdgeIfValid(
                    sourceID: page.id,
                    targetID: targetID,
                    visibleIDs: visibleIDs,
                    seenEdgeKeys: &seenEdgeKeys,
                    links: &links,
                    inDegrees: &inDegrees,
                    outDegrees: &outDegrees
                )
            }
            for relatedID in page.relatedPageIDs {
                appendEdgeIfValid(
                    sourceID: page.id,
                    targetID: relatedID,
                    visibleIDs: visibleIDs,
                    seenEdgeKeys: &seenEdgeKeys,
                    links: &links,
                    inDegrees: &inDegrees,
                    outDegrees: &outDegrees
                )
            }
        }

        let nodes = visiblePages.map { page in
            let inDeg = inDegrees[page.id] ?? zeroCount
            let outDeg = outDegrees[page.id] ?? zeroCount
            return Graph3DNodePayload(
                id: page.id,
                title: sanitizeAndTruncate(page.title, maxCharacters: defaultTitleMaxCharacters),
                colorHex: semanticHex(for: page.pageType),
                degree: inDeg + outDeg,
                isPinned: page.isPinned
            )
        }

        let validatedSelectedID = selectedNodeID.flatMap { visibleIDs.contains($0) ? $0 : nil }
        let payload = Graph3DPayload(nodes: nodes, links: links)
        let neighborIDs = validatedSelectedID.map { neighbors(of: $0, in: payload) } ?? []

        return Graph3DBuildResult(
            payload: payload,
            validatedSelectedID: validatedSelectedID,
            neighborIDs: neighborIDs
        )
    }

    /// 查询某节点的一阶邻接节点（保持去重且稳定顺序）
    static func neighbors(of nodeID: UUID, in payload: Graph3DPayload) -> [UUID] {
        var result: [UUID] = []
        var visited = Set<UUID>()

        for link in payload.links {
            let candidate: UUID?
            if link.source == nodeID {
                candidate = link.target
            } else if link.target == nodeID {
                candidate = link.source
            } else {
                candidate = nil
            }
            if let candidate, candidate != nodeID, visited.insert(candidate).inserted {
                result.append(candidate)
            }
        }
        return result
    }

    /// 过滤自环与悬空引用，并使用无向规范化键防止双向或重复边重复累计度数
    private static func appendEdgeIfValid(
        sourceID: UUID,
        targetID: UUID,
        visibleIDs: Set<UUID>,
        seenEdgeKeys: inout Set<String>,
        links: inout [Graph3DLinkPayload],
        inDegrees: inout [UUID: Int],
        outDegrees: inout [UUID: Int]
    ) {
        guard sourceID != targetID,
              visibleIDs.contains(sourceID),
              visibleIDs.contains(targetID) else {
            return
        }

        let srcStr = sourceID.uuidString
        let dstStr = targetID.uuidString
        let canonicalKey = srcStr < dstStr
            ? srcStr + edgeKeySeparator + dstStr
            : dstStr + edgeKeySeparator + srcStr

        guard seenEdgeKeys.insert(canonicalKey).inserted else { return }

        links.append(Graph3DLinkPayload(source: sourceID, target: targetID))
        outDegrees[sourceID, default: zeroCount] += degreeIncrement
        inDegrees[targetID, default: zeroCount] += degreeIncrement
    }

    /// 清洗 C0 控制符并按 Swift `Character` 簇安全截断超长文本
    static func sanitizeAndTruncate(_ raw: String, maxCharacters: Int) -> String {
        let cleanedScalars = raw.unicodeScalars.compactMap { scalar -> UnicodeScalar? in
            if CharacterSet.newlines.contains(scalar) {
                return UnicodeScalar(whitespaceReplacement)
            }
            if CharacterSet.controlCharacters.contains(scalar) {
                return nil
            }
            return scalar
        }
        let collapsed = String(String.UnicodeScalarView(cleanedScalars))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard maxCharacters > zeroCount, collapsed.count > maxCharacters else {
            return collapsed
        }

        let prefixCount = max(zeroCount, maxCharacters - ellipsisSuffix.count)
        return String(collapsed.prefix(prefixCount)) + ellipsisSuffix
    }

    private static func semanticHex(for type: PageType) -> String {
        switch type {
        case .concept: return SemanticColorHex.concept
        case .comparison: return SemanticColorHex.comparison
        case .entity: return SemanticColorHex.entity
        case .source: return SemanticColorHex.source
        case .raw: return SemanticColorHex.raw
        }
    }
}
