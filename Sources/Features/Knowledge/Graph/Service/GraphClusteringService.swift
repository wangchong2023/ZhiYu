//
//  GraphClusteringService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层
//  核心职责：实现 GraphClustering 模块的核心业务逻辑服务。
//
import Foundation
import UFPDesignSystem

/// 图谱聚类服务 (Architect 视角：知识涌现)
/// 负责对知识库中的页面进行语义聚类。
public final class GraphClusteringService {

    public struct Cluster: Identifiable {
        public let id = UUID()
        public let name: String
        public let pageIDs: Set<UUID>
        public let centroid: [Float]
        public let colorName: String
    }

    private enum ClusteringConstants {
        static let clusterColors: [String] = ["blue", "purple", "orange", "green", "pink", "teal", "indigo"]
        static let zeroValue: Float = 0
        static let squareExponent: Float = 2
        static let minValidDimension: Int = 1
    }

    /// 执行 K-Means 聚类（过滤孤儿与非有限/空向量，按页面顺序确定性初始化质心并收敛早退）
    func cluster(pages: [KnowledgePage], embeddings: [UUID: [Float]], k: Int = FeatureConstants.GraphClustering.defaultK) -> [Cluster] {
        // 缺陷 #125 修复：guard k > 0，防止 k <= 0 触发负数组长度或空 centroids 越界崩溃
        guard k > 0, pages.count > k else { return [] }

        // 仅保留属于当前 pages 且全分量为有限值的合法非空向量，按 pages 顺序保证确定性
        var orderedValidEntries: [(id: UUID, vector: [Float])] = []
        var validEmbeddings: [UUID: [Float]] = [:]
        for page in pages {
            guard validEmbeddings[page.id] == nil,
                  let vector = embeddings[page.id],
                  vector.count >= ClusteringConstants.minValidDimension,
                  vector.allSatisfy(\.isFinite) else {
                continue
            }
            validEmbeddings[page.id] = vector
            orderedValidEntries.append((id: page.id, vector: vector))
        }
        guard orderedValidEntries.count >= k else { return [] }

        // 1. 确定性初始化质心（按输入页面顺序取前 K 个合法向量）
        var centroids: [[Float]] = Array(orderedValidEntries.prefix(k).map(\.vector))
        var clusters: [[UUID]] = Array(repeating: [], count: k)

        // 2. 迭代（检测收敛提前退出）
        for _ in 0..<FeatureConstants.GraphClustering.maxIterations {
            var nextClusters: [[UUID]] = Array(repeating: [], count: k)

            // 指派阶段
            for entry in orderedValidEntries {
                let nearestIndex = findNearestCentroid(vector: entry.vector, centroids: centroids)
                nextClusters[nearestIndex].append(entry.id)
            }

            let converged = nextClusters == clusters
            clusters = nextClusters
            if converged { break }

            // 更新阶段
            for i in 0..<k {
                if let newCentroid = calculateMean(vectors: clusters[i].compactMap { validEmbeddings[$0] }) {
                    centroids[i] = newCentroid
                }
            }
        }

        // 3. 包装结果
        return (0..<k).compactMap { i in
            if clusters[i].isEmpty { return nil }
            return Cluster(
                name: L10n.Graph.clusterName(i + 1),
                pageIDs: Set(clusters[i]),
                centroid: centroids[i],
                colorName: ClusteringConstants.clusterColors[i % ClusteringConstants.clusterColors.count]
            )
        }
    }

    private func findNearestCentroid(vector: [Float], centroids: [[Float]]) -> Int {
        var minDistance = Float.infinity
        var nearestIndex = 0
        for (i, centroid) in centroids.enumerated() {
            let dist = euclideanDistance(vector, centroid)
            if dist < minDistance {
                minDistance = dist
                nearestIndex = i
            }
        }
        return nearestIndex
    }

    private func euclideanDistance(_ v1: [Float], _ v2: [Float]) -> Float {
        // Bug #125 修复：维度不一致时按缺失维度补 0 计算，而非截断
        let maxLen = max(v1.count, v2.count)
        var sum: Float = 0
        for i in 0..<maxLen {
            let a = i < v1.count ? v1[i] : 0
            let b = i < v2.count ? v2[i] : 0
            sum += pow(a - b, 2)
        }
        return sqrt(sum)
    }

    private func calculateMean(vectors: [[Float]]) -> [Float]? {
        guard !vectors.isEmpty else { return nil }
        // Bug #124 修复：取所有向量的最小维度，避免维度不一致时越界
        let count = Float(vectors.count)
        let length = vectors.map(\.count).min() ?? 0
        guard length > 0 else { return nil }
        var mean = [Float](repeating: 0, count: length)
        for vector in vectors {
            for i in 0..<length {
                mean[i] += vector[i]
            }
        }
        return mean.map { $0 / count }
    }
}
