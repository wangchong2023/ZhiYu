//
//  GraphClusteringServiceTests.swift
//  ZhiYuTests
//
//  系统层级：[L2] 业务功能测试 - Knowledge
//  核心职责：验证 GraphClusteringService 聚类算法在样本不足、维度不一致与边界欧氏距离时的鲁棒性。
//

import XCTest
@testable import ZhiYuUnitTestHost

final class GraphClusteringServiceTests: XCTestCase {

    /// 验证 embeddings 数量不足 k 时返回空数组而非崩溃
    func testCluster_insufficientEmbeddings_returnsEmpty() {
        let service = GraphClusteringService()
        let pages = (0..<10).map { i in
            KnowledgePage(id: UUID(), title: "Page\(i)", pageType: .concept, content: "content\(i)")
        }
        var embeddings: [UUID: [Float]] = [:]
        embeddings[pages[0].id] = [1.0, 2.0, 3.0]
        embeddings[pages[1].id] = [4.0, 5.0, 6.0]

        let clusters = service.cluster(pages: pages, embeddings: embeddings, k: 3)
        XCTAssertTrue(clusters.isEmpty, "embeddings 数量不足 k 时应返回空数组")
    }

    /// 验证 embeddings 数量充足时正常聚类
    func testCluster_sufficientEmbeddings_producesClusters() {
        let service = GraphClusteringService()
        let pages = (0..<10).map { i in
            KnowledgePage(id: UUID(), title: "Page\(i)", pageType: .concept, content: "content\(i)")
        }
        var embeddings: [UUID: [Float]] = [:]
        for (i, page) in pages.enumerated() {
            embeddings[page.id] = [Float(i), Float(i + 1), Float(i + 2)]
        }

        let clusters = service.cluster(pages: pages, embeddings: embeddings, k: 3)
        XCTAssertFalse(clusters.isEmpty, "embeddings 充足时应正常聚类")
    }

    /// 验证维度不一致的向量不会导致崩溃
    func testCluster_inconsistentDimensions_handlesGracefully() {
        let service = GraphClusteringService()
        let pages = (0..<10).map { i in
            KnowledgePage(id: UUID(), title: "Page\(i)", pageType: .concept, content: "content\(i)")
        }
        var embeddings: [UUID: [Float]] = [:]
        embeddings[pages[0].id] = [1.0, 2.0, 3.0]
        embeddings[pages[1].id] = [4.0, 5.0]
        embeddings[pages[2].id] = [7.0, 8.0, 9.0]
        for i in 3..<10 {
            embeddings[pages[i].id] = [Float(i), Float(i + 1), Float(i + 2)]
        }

        let clusters = service.cluster(pages: pages, embeddings: embeddings, k: 3)
        XCTAssertNotNil(clusters, "维度不一致不应崩溃")
    }

    /// 验证不同维度向量的欧氏距离计算不会崩溃
    func testCluster_differingDimensions_calculatesWithoutCrash() {
        let service = GraphClusteringService()
        let pages = (0..<6).map { i in
            KnowledgePage(id: UUID(), title: "P\(i)", pageType: .concept, content: "c\(i)")
        }
        var embeddings: [UUID: [Float]] = [:]
        embeddings[pages[0].id] = [1.0, 2.0]
        embeddings[pages[1].id] = [1.0, 2.0, 3.0]
        embeddings[pages[2].id] = [1.0, 2.0, 3.0]
        embeddings[pages[3].id] = [1.0, 2.0, 3.0]
        embeddings[pages[4].id] = [1.0, 2.0, 3.0]
        embeddings[pages[5].id] = [1.0, 2.0, 3.0]

        let clusters = service.cluster(pages: pages, embeddings: embeddings, k: 3)
        XCTAssertNotNil(clusters, "不同维度向量不应导致计算错误或崩溃")
    }

    // MARK: - 缺陷 #304 回归：过滤孤儿与 NaN/Infinity/空向量，且聚类结果确定性

    /// 验证 cluster 忽略不属于 pages 的孤儿向量及含 NaN/Infinity/空数组的损坏向量，且多次执行结果一致
    func testCluster_filtersOrphanAndNonFiniteVectorsAndIsDeterministic() {
        let service = GraphClusteringService()
        let pages = (0..<6).map { i in
            KnowledgePage(id: UUID(), title: "P\(i)", pageType: .concept, content: "c\(i)")
        }
        let orphanID = UUID()
        var embeddings: [UUID: [Float]] = [
            orphanID: [10.0, 10.0],
            pages[0].id: [1.0, 0.0],
            pages[1].id: [1.1, 0.1],
            pages[2].id: [0.0, 1.0],
            pages[3].id: [0.1, 1.1],
            pages[4].id: [Float.nan, 0.5],
            pages[5].id: []
        ]
        let clusters1 = service.cluster(pages: pages, embeddings: embeddings, k: 2)
        let clusters2 = service.cluster(pages: pages, embeddings: embeddings, k: 2)

        XCTAssertEqual(clusters1.count, 2, "4 个合法向量按 k=2 应稳定聚类为 2 簇")
        let allPageIDs = clusters1.reduce(into: Set<UUID>()) { $0.formUnion($1.pageIDs) }
        XCTAssertFalse(allPageIDs.contains(orphanID), "不属于输入 pages 的孤儿 embedding 不得进入聚类结果")
        XCTAssertFalse(allPageIDs.contains(pages[4].id), "含 NaN 的损坏向量必须被过滤")
        XCTAssertFalse(allPageIDs.contains(pages[5].id), "空向量必须被过滤")
        for cluster in clusters1 {
            XCTAssertTrue(cluster.centroid.allSatisfy(\.isFinite), "聚类质心必须全部为有限数值")
        }
        XCTAssertEqual(clusters1.map(\.pageIDs), clusters2.map(\.pageIDs), "相同输入多次聚类必须确定性一致")
        _ = embeddings
    }
}
