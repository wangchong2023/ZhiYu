//
//  KnowledgeInsightServiceTests.swift
//  ZhiYuTests
//
//  系统层级：[L2] 业务功能测试 - Insight
//  核心职责：验证 KnowledgeInsightService 实例生命周期与基础功能配置。
//

import XCTest
@testable import ZhiYuUnitTestHost

final class KnowledgeInsightServiceTests: XCTestCase {

    /// 验证 KnowledgeInsightService 可正常实例化
    func testKnowledgeInsightService_defaultInit_isInstantiable() async {
        let insightService = KnowledgeInsightService()
        XCTAssertNotNil(insightService, "KnowledgeInsightService 应可被成功实例化")
    }

    // MARK: - 缺陷 #203 回归：洞察缓存按 Vault 隔离

    func testCacheKeys_isolatedAcrossDifferentVaultScopes() {
        let dailyA = KnowledgeInsightService.buildDailyCacheKey(dateString: "20261127", language: "zh-Hans", vaultScope: "vault-A")
        let dailyB = KnowledgeInsightService.buildDailyCacheKey(dateString: "20261127", language: "zh-Hans", vaultScope: "vault-B")
        XCTAssertNotEqual(dailyA, dailyB, "不同 Vault 的每日见解缓存键必须物理隔离")

        let weeklyA = KnowledgeInsightService.buildWeeklyCacheKey(year: 2026, week: 48, language: "zh-Hans", vaultScope: "vault-A")
        let weeklyB = KnowledgeInsightService.buildWeeklyCacheKey(year: 2026, week: 48, language: "zh-Hans", vaultScope: "vault-B")
        XCTAssertNotEqual(weeklyA, weeklyB, "不同 Vault 的每周洞察缓存键必须物理隔离")
    }

    // MARK: - 缺陷 #308 回归：周报关键词空白过滤与同频确定性排序

    /// 验证 extractTopKeywords 过滤纯空白标签并按频次降序 + 名称升序稳定输出
    func testExtractTopKeywords_filtersBlankTagsAndSortsDeterministically() {
        let pages = [
            KnowledgePage(title: "P1", content: "c1", tags: ["  ", "\n", "Zeta", "Alpha", "Beta"]),
            KnowledgePage(title: "P2", content: "c2", tags: ["Beta", "Alpha", "  "])
        ]
        let keywords = KnowledgeInsightService.extractTopKeywords(from: pages, limit: 5)
        XCTAssertEqual(keywords, ["Alpha", "Beta", "Zeta"], "空白标签必须被过滤，同频标签必须按名称升序确定性排列")
        XCTAssertTrue(KnowledgeInsightService.extractTopKeywords(from: pages, limit: 0).isEmpty, "limit <= 0 应返回空数组")
    }
}
