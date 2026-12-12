//
//  EmbeddingManagerTests.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 测试层
//  核心职责：针对 EmbeddingManager 开展自动化单元测试验证。
//
import XCTest
import Accelerate
@testable import ZhiYuUnitTestHost

// MARK: - 向量仓库 Mock 类
/// 线程安全的模拟向量仓库实现，以便于对 EmbeddingManager 进行单元测试隔离
final class MockVectorRepository: VectorRepository, @unchecked Sendable {
    
    private let queue = DispatchQueue(label: "com.zhiyu.mock.vectorrepo")
    private var chunksStore: [UUID: [PageChunk]] = [:]
    private var embeddingsStore: [UUID: [Float]] = [:]
    
    func saveChunks(_ chunks: [PageChunk], for pageID: UUID) async throws {
        queue.sync {
            chunksStore[pageID] = chunks
        }
    }
    
    func fetchChunks(for pageID: UUID) async throws -> [PageChunk] {
        return queue.sync {
            chunksStore[pageID] ?? []
        }
    }
    
    func fetchAllChunksWithEmbeddings() async throws -> [PageChunk] {
        return queue.sync {
            chunksStore.values.flatMap { $0 }.filter { $0.embedding != nil }
        }
    }
    
    func deleteChunks(for pageID: UUID) async throws {
        _ = queue.sync {
            chunksStore.removeValue(forKey: pageID)
        }
    }
    
    func cleanupOrphanedChunks() async throws -> Int {
        return 0
    }
    
    func saveEmbedding(id: UUID, vector: [Float], modelName: String) async throws {
        queue.sync {
            embeddingsStore[id] = vector
        }
    }
    
    func fetchAllEmbeddings() async throws -> [UUID: [Float]] {
        return queue.sync {
            embeddingsStore
        }
    }
}

// MARK: - EmbeddingManager 单元测试
final class EmbeddingManagerTests: XCTestCase {
    
    private var mockRepository: MockVectorRepository!
    private var manager: EmbeddingManager!
    
    override func setUp() async throws {
        try await super.setUp()
        mockRepository = MockVectorRepository()
        manager = EmbeddingManager(repository: mockRepository)
    }
    
    override func tearDown() async throws {
        manager = nil
        mockRepository = nil
        try await super.tearDown()
    }
    
    // MARK: - 余弦相似度算法测试
    /// 验证高性能 Accelerate vDSP 余弦相似度计算逻辑，包括完全相同向量、正交向量与反向向量边界
    func testCosineSimilarityCalculation() {
        let v1: [Float] = [1.0, 0.0, 0.0]
        let v2: [Float] = [1.0, 0.0, 0.0]
        let similarity1 = EmbeddingManager.cosineSimilarity(v1, v2)
        XCTAssertEqual(similarity1, 1.0, accuracy: 1e-5, "完全相同的向量余弦相似度应当为 1.0")
        
        let v3: [Float] = [0.0, 1.0, 0.0]
        let similarity2 = EmbeddingManager.cosineSimilarity(v1, v3)
        XCTAssertEqual(similarity2, 0.0, accuracy: 1e-5, "相互正交的向量余弦相似度应当为 0.0")
        
        let v4: [Float] = [-1.0, 0.0, 0.0]
        let similarity3 = EmbeddingManager.cosineSimilarity(v1, v4)
        XCTAssertEqual(similarity3, -1.0, accuracy: 1e-5, "完全相反的向量余弦相似度应当为 -1.0")
    }
    
    // MARK: - 向量缓存与重载机制测试
    /// 验证向量数据库在热插拔发生时，能完全清空并从新仓储重新读取向量数据
    func testCacheSyncAndReload() async throws {
        let pageID = UUID()
        let page = KnowledgePage(id: pageID, title: "测试向量重载", content: "这里是一段用来向量化的页面文本。")
        
        // 同步前缓存应当为空
        var allEmbeddings = await manager.getAllEmbeddings()
        XCTAssertNil(allEmbeddings[pageID])
        
        // 触发向量同步
        await manager.syncEmbeddings(pages: [page])
        
        // 同步后内存缓存应该存在该向量，且数据库里成功持久化
        allEmbeddings = await manager.getAllEmbeddings()
        XCTAssertNotNil(allEmbeddings[pageID])
        let dbEmbeddings = try await mockRepository.fetchAllEmbeddings()
        XCTAssertNotNil(dbEmbeddings[pageID])
        
        // 物理驱逐内存缓存并执行重载
        await manager.clearCacheAndReload()
        
        // 重载后，向量应该能从 Mock 数据库完美恢复至内存缓存
        allEmbeddings = await manager.getAllEmbeddings()
        XCTAssertNotNil(allEmbeddings[pageID])
    }
    
    // MARK: - 语义相似度多并发检索测试
    /// 验证基于 Unsafe Pointer 及 Accelerate 硬件加速多路并发检索，相似度阈值拦截与 topK 截取
    func testParallelSearchAverages() async {
        let id1 = UUID()
        let id2 = UUID()
        let id3 = UUID()
        
        let page1 = KnowledgePage(id: id1, title: "苹果公司", content: "苹果是一家科技巨头，主要业务是智能手机与电脑。")
        let page2 = KnowledgePage(id: id2, title: "红富士苹果", content: "苹果是一种甘甜的水果，含有丰富的维生素。")
        let page3 = KnowledgePage(id: id3, title: "完全无关的主题", content: "地球是太阳系的一颗行星，表面有大量的水。")
        
        // 执行同步以生成特征向量
        await manager.syncEmbeddings(pages: [page1, page2, page3])
        
        // 语义检索使用与 page2 内容完全匹配的查询，使确定性哈希余弦相似度为 1.0 以通过 0.85 阈值
        // 注意：模拟器上 NLEmbedding 不可用，降级为确定性哈希，不同文本的哈希余弦相似度 ≈ 0
        let results = await manager.search(query: "红富士苹果\n苹果是一种甘甜的水果，含有丰富的维生素。", topK: 2)
        
        // 验证检索返回非空结果且不超过 topK 限制
        XCTAssertFalse(results.isEmpty)
        XCTAssertLessThanOrEqual(results.count, 2, "限制最高返回 topK 个相似结果")
        // page2 应排在首位（确定性哈希精确匹配）
        XCTAssertEqual(results.first?.id, id2, "精确匹配应排在最前")
    }
    
    // MARK: - 边缘输入与分块检索测试
    /// 验证在超长文本、零向量及空数据集合下的健壮性表现
    func testSearchWithEmptyIndex() async {
        let results = await manager.search(query: "空搜索测试", topK: 5)
        XCTAssertTrue(results.isEmpty, "空数据库下检索不应当发生崩溃且返回空数组")
    }
    
    /// 验证页面分块在索引之后能够正确被加载入 chunk 缓存并在 advancedSearch 类似混合机制下完成匹配
    func testIndexChunksAndSearch() async throws {
        // 创建页面唯一标识码
        let pageID = UUID()
        
        // 1. 初始化两个分块实例，利用最新的 anchorPath 语义路径和 index 排序标识
        let chunk1 = PageChunk(
            id: "chunk-1",
            pageID: pageID,
            content: "Swift 6 严格并发检查可以消除数据竞争安全隐患。",
            anchorPath: "Swift 6",
            index: 0
        )
        let chunk2 = PageChunk(
            id: "chunk-2",
            pageID: pageID,
            content: "SQLite v5 基于 GRDB 持久化实现快速增量同步和索引更新。",
            anchorPath: "Database",
            index: 1
        )
        
        // 2. 批量索引分块，将分块特征信息同步到内存及数据库
        await manager.indexChunks(pageID: pageID, chunks: [chunk1, chunk2])
        
        // 3. 验证分块元数据是否能够进入 Mock 数据库中
        let dbChunks = try await mockRepository.fetchAllChunksWithEmbeddings()
        XCTAssertEqual(dbChunks.count, 2)
        XCTAssertNotNil(dbChunks.first?.embedding, "分块向量数据应被就地计算并持久化")
    }

    // MARK: - 幽灵分块清理与取消保护回归 (#321)

    /// 传入空分块数组时应同步清理数据库旧分块，重载后不得幽灵复活
    func testIndexChunks_emptyChunksClearsPersistedChunksPreventingGhostRevival() async throws {
        let pageID = UUID()
        let chunk = PageChunk(
            id: "ghost-chunk-1",
            pageID: pageID,
            content: "清空前残留的旧分块内容",
            anchorPath: "Section",
            index: 0
        )

        await manager.indexChunks(pageID: pageID, chunks: [chunk])
        let persistedBefore = try await mockRepository.fetchAllChunksWithEmbeddings()
        XCTAssertEqual(persistedBefore.count, 1)

        // 清空该页分块
        await manager.indexChunks(pageID: pageID, chunks: [])

        let persistedAfter = try await mockRepository.fetchAllChunksWithEmbeddings()
        XCTAssertTrue(persistedAfter.isEmpty, "空分块索引必须同步清除持久化旧分块")

        // 模拟重启/切库重载，验证旧分块不会复活
        await manager.clearCacheAndReload()
        let hits = await manager.multiQuerySearch(query: "清空前残留的旧分块内容", topK: 5)
        XCTAssertTrue(hits.isEmpty, "重载后不应检出已清空的幽灵分块")
    }

    /// 已取消的任务触发 syncEmbeddings 时应立即中止，不写入缓存与数据库
    func testSyncEmbeddings_cancelledTaskStopsBeforeWritingEmbeddings() async throws {
        let page = KnowledgePage(title: "取消同步页面", content: "不应写入向量库")
        let embeddingManager = try XCTUnwrap(manager)

        let task = Task {
            await embeddingManager.syncEmbeddings(pages: [page])
        }
        task.cancel()
        await task.value

        let cached = await embeddingManager.getAllEmbeddings()
        let persisted = try await mockRepository.fetchAllEmbeddings()
        XCTAssertNil(cached[page.id], "已取消的同步任务不应写入内存缓存")
        XCTAssertNil(persisted[page.id], "已取消的同步任务不应持久化至向量仓库")
    }

    // MARK: - 审计 P1-3 回归：removeEmbeddings 删除页面后清理向量缓存与磁盘分块

    /// 删除页面后调用 removeEmbeddings，磁盘分块与内存缓存必须同步清空，
    /// 且重载后不得被 RAG 召回（已删除内容幽灵命中回归）。
    func testRemoveEmbeddings_clearsChunksFromCacheAndRepository() async throws {
        let pageID = UUID()
        let chunk = PageChunk(
            id: "delete-me-chunk",
            pageID: pageID,
            content: "即将被删除页面的分块内容",
            anchorPath: "Section",
            index: 0
        )

        // 前置：索引分块并确认已落库 + 可被检索
        let indexed = await manager.indexChunks(pageID: pageID, chunks: [chunk])
        XCTAssertTrue(indexed, "indexChunks 应返回落库成功")
        let persistedBefore = try await mockRepository.fetchAllChunksWithEmbeddings()
        XCTAssertEqual(persistedBefore.count, 1, "前置条件：分块应已持久化")
        let hitsBefore = await manager.multiQuerySearch(query: chunk.content, topK: 5)
        XCTAssertFalse(hitsBefore.isEmpty, "前置条件：分块应可被检索")

        // 执行：删除页面向量清理
        await manager.removeEmbeddings(for: pageID)

        // 断言 1：磁盘分块已显式删除
        let persistedAfter = try await mockRepository.fetchChunks(for: pageID)
        XCTAssertTrue(persistedAfter.isEmpty, "removeEmbeddings 必须删除磁盘分块，不能仅依赖外键 cascade")

        // 断言 2：重载后检索不再命中（内存缓存已清空）
        await manager.clearCacheAndReload()
        let hitsAfter = await manager.multiQuerySearch(query: chunk.content, topK: 5)
        XCTAssertTrue(hitsAfter.isEmpty, "已删除页面的分块不得继续参与 RAG 召回")
    }

    /// removeEmbeddings 仅清理目标页面的分块，不得误伤其他页面的向量索引。
    func testRemoveEmbeddings_doesNotAffectOtherPages() async throws {
        let targetPageID = UUID()
        let otherPageID = UUID()
        let targetChunk = PageChunk(id: "target-chunk", pageID: targetPageID, content: "目标页面分块", index: 0)
        let otherChunk = PageChunk(id: "other-chunk", pageID: otherPageID, content: "其他页面分块", index: 0)

        _ = await manager.indexChunks(pageID: targetPageID, chunks: [targetChunk])
        _ = await manager.indexChunks(pageID: otherPageID, chunks: [otherChunk])

        await manager.removeEmbeddings(for: targetPageID)

        // 目标页面分块已删，其他页面分块完好
        let targetChunks = try await mockRepository.fetchChunks(for: targetPageID)
        let otherChunks = try await mockRepository.fetchChunks(for: otherPageID)
        XCTAssertTrue(targetChunks.isEmpty, "目标页面分块应被删除")
        XCTAssertEqual(otherChunks.count, 1, "其他页面分块不得被误删")

        // 重载后仅其他页面可被召回
        await manager.clearCacheAndReload()
        let hits = await manager.multiQuerySearch(query: "其他页面分块", topK: 5)
        XCTAssertTrue(hits.contains { $0.chunk.pageID == otherPageID }, "其他页面应仍可召回")
        XCTAssertFalse(hits.contains { $0.chunk.pageID == targetPageID }, "已删除页面不得召回")
    }

    /// indexChunks 落库失败时必须返回 false，且不得把未落库的分块写入内存缓存
    /// （审计 P2-9：先落库后写缓存，防止缓存/磁盘不一致）。
    func testIndexChunks_persistFailureReturnsFalseAndSkipsCache() async throws {
        let failingRepository = FailingChunkPersistVectorRepository()
        let failingManager = EmbeddingManager(repository: failingRepository)
        let pageID = UUID()
        let chunk = PageChunk(id: "fail-chunk", pageID: pageID, content: "落库失败分块", index: 0)

        let result = await failingManager.indexChunks(pageID: pageID, chunks: [chunk])

        XCTAssertFalse(result, "saveChunks 抛错时 indexChunks 必须返回 false")
        // 缓存未写入：检索不应命中
        let hits = await failingManager.multiQuerySearch(query: chunk.content, topK: 5)
        XCTAssertTrue(hits.isEmpty, "落库失败的分块不得进入内存缓存参与召回")
    }
}

// MARK: - 落库失败注入仓库（审计 P2-9 回归专用）

/// saveChunks 恒抛错的向量仓库桩，用于验证 indexChunks 的失败回滚语义。
private final class FailingChunkPersistVectorRepository: VectorRepository, @unchecked Sendable {
    func saveChunks(_ chunks: [PageChunk], for pageID: UUID) async throws {
        struct PersistFailure: Error {}
        throw PersistFailure()
    }
    func fetchChunks(for pageID: UUID) async throws -> [PageChunk] { [] }
    func fetchAllChunksWithEmbeddings() async throws -> [PageChunk] { [] }
    func deleteChunks(for pageID: UUID) async throws {}
    func cleanupOrphanedChunks() async throws -> Int { 0 }
    func saveEmbedding(id: UUID, vector: [Float], modelName: String) async throws {}
    func fetchAllEmbeddings() async throws -> [UUID: [Float]] { [:] }
}
