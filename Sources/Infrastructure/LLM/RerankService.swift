//
//  RerankService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1] 基础设施层
//  核心职责：实现 Rerank 模块的核心业务逻辑服务。
//
import Foundation

/// RerankService 提供了对检索候选文档的二次重排服务
public final class RerankService: Sendable {
    /// 共享单例实例
    public static let shared = RerankService()
    
    /// 私有化初始化方法，防止外部直接实例化
    private init() {}
    
    /// 对检索出的候选文档列表进行重排（支持取消传播、大小写不敏感词频统计与 O(N) 预计算稳定排序）
    /// - Parameters:
    ///   - query: 用户输入的原始查询关键词
    ///   - candidates: 待重排的候选知识文档列表
    /// - Returns: 经过重排排序后的文档列表，相关性高者在前
    public func rerank(query: String, candidates: [KnowledgePage]) async throws -> [KnowledgePage] {
        try Task.checkCancellation()
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty, candidates.count > 1 else {
            return candidates
        }

        struct ScoredCandidate {
            let page: KnowledgePage
            let occurrences: Int
            let titleHit: Bool
            let originalIndex: Int
        }

        let normalizedQuery = trimmedQuery.lowercased()
        let scored: [ScoredCandidate] = candidates.enumerated().map { index, page in
            let occurrences = Self.countCaseInsensitiveOccurrences(of: normalizedQuery, in: page.content)
            let titleHit = page.title.localizedCaseInsensitiveContains(trimmedQuery)
            return ScoredCandidate(page: page, occurrences: occurrences, titleHit: titleHit, originalIndex: index)
        }

        try Task.checkCancellation()
        return scored.sorted { lhs, rhs in
            if lhs.occurrences != rhs.occurrences {
                return lhs.occurrences > rhs.occurrences
            }
            if lhs.titleHit != rhs.titleHit {
                return lhs.titleHit && !rhs.titleHit
            }
            return lhs.originalIndex < rhs.originalIndex
        }.map(\.page)
    }

    /// 统计目标子串在正文中的大小写不敏感出现次数（单次顺序扫描，避免 O(N log N) 重复数组切片分配）
    private static func countCaseInsensitiveOccurrences(of normalizedQuery: String, in text: String) -> Int {
        guard !normalizedQuery.isEmpty, !text.isEmpty else { return 0 }
        var count = 0
        var searchStart = text.startIndex
        while let range = text.range(
            of: normalizedQuery,
            options: [.caseInsensitive],
            range: searchStart..<text.endIndex
        ) {
            count += 1
            searchStart = range.upperBound
        }
        return count
    }
}
