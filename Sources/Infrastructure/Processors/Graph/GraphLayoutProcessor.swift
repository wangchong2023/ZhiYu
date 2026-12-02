//
//  GraphLayoutProcessor.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1] 基础设施层
//  核心职责：文档处理器：Markdown 解析、文本分块、图谱布局、网页抓取。
//
import Foundation
import CoreGraphics

// MARK: - 图谱布局引擎
/// 力导向布局引擎，将 KnowledgePage 集合计算为带坐标的 GraphNode/GraphEdge。
struct GraphLayoutProcessor {

    /// 布局配置参数
    struct Config {
        var repulsion: CGFloat = GraphConstants.Physics.repulsionForce
        var attraction: CGFloat = GraphConstants.Physics.attractionForce
        var damping: CGFloat = GraphConstants.Physics.damping
        var centerGravity: CGFloat = GraphConstants.Physics.centerGravity
        var iterations: Int = GraphConstants.TwoD.simulationIterations
        var padding: CGFloat = GraphConstants.Layout.layoutPadding

        static let `default` = Config()
    }

    /// 对页面集合执行力导向布局，返回节点和边。
    static func layout(
        pages: [KnowledgePage],
        linkResolver: (String) -> KnowledgePage?,
        canvasSize: CGSize,
        config: Config = .default
    ) -> (nodes: [GraphNode], edges: [GraphEdge]) {
        guard !pages.isEmpty else { return ([], []) }

        // 按 page.id 保序去重，防止重复节点 ID 破坏 SwiftUI ForEach 与边索引映射
        var seenPageIDs = Set<UUID>()
        let uniquePages = pages.filter { seenPageIDs.insert($0.id).inserted }

        let safeCanvasSize = sanitizedCanvasSize(canvasSize)
        let canvas = computeCanvasDimensions(canvasSize: safeCanvasSize, nodeCount: uniquePages.count)
        var nodes = createInitialCircularLayout(pages: uniquePages, canvas: canvas)
        let edges = createEdges(pages: uniquePages, linkResolver: linkResolver)

        let safeIterations = max(0, config.iterations)
        for iteration in 0..<safeIterations {
            let progress = CGFloat(iteration) / CGFloat(safeIterations)
            let temperature = GraphConstants.Layout.temperatureBaseline - progress * GraphConstants.Layout.temperatureDecayFactor
            applyForces(nodes: &nodes, edges: edges, canvasWidth: canvas.width, canvasHeight: canvas.height, config: config, temperature: temperature)
        }

        applyLinkCounts(nodes: &nodes, edges: edges)
        resolveLabelOverlaps(nodes: &nodes)
        centerGraph(nodes: &nodes, canvasSize: safeCanvasSize)
        return (nodes, edges)
    }

    /// 清洗非法画布尺寸（零、负值或非有限浮点回退至安全正边长，防止全图坐标坍缩或 NaN 污染）
    private static func sanitizedCanvasSize(_ canvasSize: CGSize) -> CGSize {
        let safeWidth = (canvasSize.width.isFinite && canvasSize.width > 0)
            ? canvasSize.width
            : GraphConstants.Layout.fallbackCanvasDimension
        let safeHeight = (canvasSize.height.isFinite && canvasSize.height > 0)
            ? canvasSize.height
            : GraphConstants.Layout.fallbackCanvasDimension
        return CGSize(width: safeWidth, height: safeHeight)
    }

    private struct CanvasDimensions {
        let width: CGFloat
        let height: CGFloat
        let centerX: CGFloat
        let centerY: CGFloat
        let radius: CGFloat
    }

    private static func computeCanvasDimensions(canvasSize: CGSize, nodeCount: Int) -> CanvasDimensions {
        let baseExpansion = 1.0 + CGFloat(max(0, CGFloat(nodeCount) - GraphConstants.TwoD.baseExpansionOffset)) * GraphConstants.TwoD.expansionFactor
        let width = canvasSize.width * baseExpansion
        let height = canvasSize.height * baseExpansion
        return CanvasDimensions(width: width, height: height, centerX: width / 2, centerY: height / 2, radius: min(width, height) * GraphConstants.Layout.canvasRadiusRatio)
    }

    private static func createInitialCircularLayout(pages: [KnowledgePage], canvas: CanvasDimensions) -> [GraphNode] {
        pages.enumerated().map { index, page in
            let angle = Double(index) / Double(pages.count) * 2 * .pi - .pi / 2
            return GraphNode(id: page.id, title: page.title, pageType: page.pageType, position: CGPoint(x: canvas.centerX + canvas.radius * cos(angle), y: canvas.centerY + canvas.radius * sin(angle)))
        }
    }

    private struct DirectedEdge: Hashable {
        let source: UUID
        let target: UUID
    }

    private static func createEdges(pages: [KnowledgePage], linkResolver: (String) -> KnowledgePage?) -> [GraphEdge] {
        var edges: [GraphEdge] = []
        var edgeSet: Set<DirectedEdge> = []
        let pageIDSet = Set(pages.map { $0.id })

        for page in pages {
            for link in page.outgoingLinks {
                guard let targetPage = linkResolver(link), pageIDSet.contains(targetPage.id) else { continue }
                let directed = DirectedEdge(source: page.id, target: targetPage.id)
                if page.id != targetPage.id && edgeSet.insert(directed).inserted {
                    edges.append(GraphEdge(source: page.id, target: targetPage.id))
                }
            }
            for relatedID in page.relatedPageIDs where pageIDSet.contains(relatedID) {
                let directed = DirectedEdge(source: page.id, target: relatedID)
                if page.id != relatedID && edgeSet.insert(directed).inserted {
                    edges.append(GraphEdge(source: page.id, target: relatedID))
                }
            }
        }
        return edges
    }

    private static func applyLinkCounts(nodes: inout [GraphNode], edges: [GraphEdge]) {
        var linkCounts: [UUID: Int] = [:]
        for edge in edges {
            linkCounts[edge.source, default: 0] += 1
            linkCounts[edge.target, default: 0] += 1
        }
        for i in nodes.indices {
            nodes[i].linkCount = linkCounts[nodes[i].id] ?? 0
        }
    }

    private static func centerGraph(nodes: inout [GraphNode], canvasSize: CGSize) {
        guard !nodes.isEmpty else { return }
        let minX = nodes.map { $0.position.x }.min() ?? 0
        let maxX = nodes.map { $0.position.x }.max() ?? 0
        let minY = nodes.map { $0.position.y }.min() ?? 0
        let maxY = nodes.map { $0.position.y }.max() ?? 0
        let graphCenter = CGPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2)
        let canvasCenter = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
        let dx = canvasCenter.x - graphCenter.x
        let dy = canvasCenter.y - graphCenter.y
        for i in nodes.indices {
            nodes[i].position.x += dx
            nodes[i].position.y += dy
        }
    }

    // MARK: - 节点与标签矩形包络防重叠 (AABB Overlap Removal)

    /// 估算单个节点（图标 + 下方标题标签）的半宽与半高，供布局消重与单测复用。
    static func estimatedLabelHalfExtents(for title: String) -> (halfWidth: CGFloat, halfHeight: CGFloat) {
        var rawWidth: CGFloat = 0
        for scalar in title.unicodeScalars {
            rawWidth += scalar.value <= GraphConstants.LabelCollision.asciiScalarUpperBound
                ? GraphConstants.LabelCollision.asciiCharWidth
                : GraphConstants.LabelCollision.wideCharWidth
        }
        let clampedLabelWidth = min(
            GraphConstants.LabelCollision.maxLabelWidth,
            max(GraphConstants.LabelCollision.minLabelWidth, rawWidth)
        )
        let totalWidth = clampedLabelWidth + GraphConstants.LabelCollision.horizontalPadding
        return (totalWidth / 2, GraphConstants.LabelCollision.nodeBoxHeight / 2)
    }

    /// 对力导向收敛后的节点执行迭代式 AABB 矩形消重，彻底消除节点图标与文字标签的重叠。
    private static func resolveLabelOverlaps(nodes: inout [GraphNode]) {
        let count = nodes.count
        guard count > 1, count <= GraphConstants.LabelCollision.maxOverlapRemovalNodes else { return }

        let extents = nodes.map { estimatedLabelHalfExtents(for: $0.title) }
        let push = GraphConstants.LabelCollision.pushFactor
        let epsilon = GraphConstants.LabelCollision.overlapEpsilon

        for _ in 0..<GraphConstants.LabelCollision.maxIterations {
            var moved = false
            for i in 0..<(count - 1) {
                for j in (i + 1)..<count {
                    let dx = nodes[j].position.x - nodes[i].position.x
                    let dy = nodes[j].position.y - nodes[i].position.y
                    let overlapX = (extents[i].halfWidth + extents[j].halfWidth) - abs(dx)
                    let overlapY = (extents[i].halfHeight + extents[j].halfHeight) - abs(dy)
                    guard overlapX > epsilon, overlapY > epsilon else { continue }

                    moved = true
                    if overlapX < overlapY {
                        let sign: CGFloat = dx >= 0 ? 1 : -1
                        let shift = max(overlapX * push, GraphConstants.LabelCollision.coincidentNudge)
                        nodes[i].position.x -= sign * shift
                        nodes[j].position.x += sign * shift
                    } else {
                        let sign: CGFloat = dy >= 0 ? 1 : -1
                        let shift = max(overlapY * push, GraphConstants.LabelCollision.coincidentNudge)
                        nodes[i].position.y -= sign * shift
                        nodes[j].position.y += sign * shift
                    }
                }
            }
            if !moved { break }
        }
    }

    /// 单次力迭代。
    static func applyForces(
        nodes: inout [GraphNode],
        edges: [GraphEdge],
        canvasWidth: CGFloat,
        canvasHeight: CGFloat,
        config: Config,
        temperature: CGFloat = 1.0
    ) {
        let nodeCount = nodes.count
        guard nodeCount > 0 else { return }

        var forces = Array(repeating: CGPoint.zero, count: nodeCount)

        // 1. 斥力计算 (Grid-based O(N))
        computeRepulsionForces(nodes: nodes, forces: &forces, config: config)

        // 2. 引力计算 (Edge-based O(E))
        computeAttractionForces(nodes: nodes, edges: edges, forces: &forces, config: config)

        // 3. 向心力与社区引力计算
        computeCenterAndClusterForces(
            nodes: nodes,
            forces: &forces,
            canvasWidth: canvasWidth,
            canvasHeight: canvasHeight,
            temperature: temperature,
            config: config
        )

        // 4. 应用力、阻尼系数与边界约束
        applyForcesAndConstraints(
            nodes: &nodes,
            forces: forces,
            canvasWidth: canvasWidth,
            canvasHeight: canvasHeight,
            temperature: temperature,
            config: config
        )
    }

    // MARK: - 物理仿真子模块

    /// 计算节点间的网格斥力
    private static func computeRepulsionForces(nodes: [GraphNode], forces: inout [CGPoint], config: Config) {
        let gridSize = GraphConstants.Physics.gridSize
        var grid: [Int: [Int]] = [:]

        for i in nodes.indices {
            guard let (gx, gy) = gridCoordinates(for: nodes[i].position, gridSize: gridSize) else { continue }
            let key = (gx << GraphConstants.Layout.gridHashShift) | (gy & GraphConstants.Layout.gridHashMask)
            grid[key, default: []].append(i)
        }

        for i in nodes.indices {
            guard let (gx, gy) = gridCoordinates(for: nodes[i].position, gridSize: gridSize) else { continue }

            for ox in -1...1 {
                for oy in -1...1 {
                    let key = ((gx + ox) << GraphConstants.Layout.gridHashShift) | ((gy + oy) & GraphConstants.Layout.gridHashMask)
                    guard let neighbors = grid[key] else { continue }

                    for j in neighbors where i < j {
                        let delta = nodeDelta(nodes, i, j)
                        if delta.distSq > GraphConstants.Physics.maxRepulsionDistanceSq || delta.distSq < GraphConstants.Physics.minDistanceSq { continue }

                        let collisionForce: CGFloat = delta.dist < GraphConstants.Physics.collisionDistance ? GraphConstants.Physics.collisionForce : 0
                        let force = (config.repulsion / delta.distSq) + collisionForce

                        applySymmetricForce(dx: delta.dx, dy: delta.dy, dist: delta.dist, force: force, i: i, j: j, forces: &forces)
                    }
                }
            }
        }
    }

    /// 计算节点间的吸引力（边）
    private static func computeAttractionForces(nodes: [GraphNode], edges: [GraphEdge], forces: inout [CGPoint], config: Config) {
        let nodeIndexMap = Dictionary(
            nodes.enumerated().map { ($0.element.id, $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )

        for edge in edges {
            guard let i = nodeIndexMap[edge.source], let j = nodeIndexMap[edge.target] else { continue }
            let delta = nodeDelta(nodes, j, i)

            if delta.distSq < 1 { continue }

            let force = delta.dist * config.attraction
            applySymmetricForce(dx: delta.dx, dy: delta.dy, dist: delta.dist, force: force, i: i, j: j, forces: &forces)
        }
    }

    /// 对节点 i 与 j 施加对称力（i 累加 +fx/+fy，j 累加 -fx/-fy），内置 dist > 0 与有限性守卫防除零 NaN。
    private static func applySymmetricForce(dx: CGFloat, dy: CGFloat, dist: CGFloat, force: CGFloat, i: Int, j: Int, forces: inout [CGPoint]) {
        guard dist.isFinite, dist > 0, force.isFinite else { return }
        let fx = (dx / dist) * force
        let fy = (dy / dist) * force
        guard fx.isFinite, fy.isFinite else { return }
        forces[i].x += fx
        forces[i].y += fy
        forces[j].x -= fx
        forces[j].y -= fy
    }

    /// 节点间距元组：dx/dy/distSq/dist，消除排斥力与吸引力两处重复的坐标差 + 距离平方 + sqrt 计算。
    private struct NodeDelta {
        let dx: CGFloat
        let dy: CGFloat
        let distSq: CGFloat
        let dist: CGFloat
    }

    /// 计算 nodes[j] - nodes[i] 的坐标差与距离，消除排斥力 / 吸引力两处重复的 dx/dy/distSq/dist 样板。
    private static func nodeDelta(_ nodes: [GraphNode], _ j: Int, _ i: Int) -> NodeDelta {
        let dx = nodes[j].position.x - nodes[i].position.x
        let dy = nodes[j].position.y - nodes[i].position.y
        let distSq = dx * dx + dy * dy
        return NodeDelta(dx: dx, dy: dy, distSq: distSq, dist: sqrt(distSq))
    }

    /// 安全计算空间网格整型坐标，过滤非有限浮点避免 Int(NaN/Inf) 致命崩溃
    private static func gridCoordinates(for position: CGPoint, gridSize: CGFloat) -> (Int, Int)? {
        guard gridSize.isFinite, gridSize > 0, position.x.isFinite, position.y.isFinite else { return nil }
        let rawX = position.x / gridSize
        let rawY = position.y / gridSize
        guard rawX.isFinite, rawY.isFinite else { return nil }
        return (Int(rawX), Int(rawY))
    }

    /// 计算中心向心力与社区聚合力
    private static func computeCenterAndClusterForces(
        nodes: [GraphNode],
        forces: inout [CGPoint],
        canvasWidth: CGFloat,
        canvasHeight: CGFloat,
        temperature: CGFloat,
        config: Config
    ) {
        let centerX = canvasWidth / 2
        let centerY = canvasHeight / 2
        let effectiveGravity = config.centerGravity + (GraphConstants.Layout.temperatureBaseline - temperature) * GraphConstants.Layout.temperatureGravityCompensation

        var communityCenters: [Int: (sum: CGPoint, count: Int)] = [:]
        for node in nodes {
            if let commID = node.communityID {
                var current = communityCenters[commID, default: (.zero, 0)]
                current.sum.x += node.position.x
                current.sum.y += node.position.y
                current.count += 1
                communityCenters[commID] = current
            }
        }

        for i in nodes.indices {
            forces[i].x += (centerX - nodes[i].position.x) * effectiveGravity
            forces[i].y += (centerY - nodes[i].position.y) * effectiveGravity

            if let commID = nodes[i].communityID, let centerData = communityCenters[commID] {
                let center = CGPoint(x: centerData.sum.x / CGFloat(centerData.count), y: centerData.sum.y / CGFloat(centerData.count))
                let dx = center.x - nodes[i].position.x
                let dy = center.y - nodes[i].position.y
                let clusterAttraction = GraphConstants.Layout.clusterAttraction
                forces[i].x += dx * clusterAttraction
                forces[i].y += dy * clusterAttraction
            }
        }
    }

    /// 应用最终力、阻尼系数并执行画布边界检查
    private static func applyForcesAndConstraints(
        nodes: inout [GraphNode],
        forces: [CGPoint],
        canvasWidth: CGFloat,
        canvasHeight: CGFloat,
        temperature: CGFloat,
        config: Config
    ) {
        let safeWidth = (canvasWidth.isFinite && canvasWidth > 0)
            ? canvasWidth
            : GraphConstants.Layout.fallbackCanvasDimension
        let safeHeight = (canvasHeight.isFinite && canvasHeight > 0)
            ? canvasHeight
            : GraphConstants.Layout.fallbackCanvasDimension
        let safePaddingX = min(max(0, config.padding), safeWidth / 2)
        let safePaddingY = min(max(0, config.padding), safeHeight / 2)
        let rawDamping = config.damping * temperature
        let effectiveDamping = rawDamping.isFinite ? rawDamping : 0

        for i in nodes.indices {
            let baseX = nodes[i].position.x.isFinite ? nodes[i].position.x : safeWidth / 2
            let baseY = nodes[i].position.y.isFinite ? nodes[i].position.y : safeHeight / 2
            let deltaX = forces[i].x.isFinite ? forces[i].x * effectiveDamping : 0
            let deltaY = forces[i].y.isFinite ? forces[i].y * effectiveDamping : 0

            nodes[i].position.x = max(safePaddingX, min(safeWidth - safePaddingX, baseX + deltaX))
            nodes[i].position.y = max(safePaddingY, min(safeHeight - safePaddingY, baseY + deltaY))
        }
    }
}
