//
//  TagStore.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层
//  核心职责：数据模型与状态管理，定义数据结构与 @Observable 状态。
//
import Foundation
import UFPCore
import Observation

/// 标签领域状态中心 (L2-Store)
@Observable
@MainActor
public final class TagStore {
    
    // ── 核心依赖 ──
    @ObservationIgnored @Inject private var store: any AnyPageStore  // inject_exempt: DI 就绪后由 AppEnvironment 实例化
    @ObservationIgnored @Inject private var logger: any LoggerProtocol  // inject_exempt: DI 就绪后由 AppEnvironment 实例化

    public init() {}

    // MARK: - 状态访问

    /// 归一化标签名称（裁剪首尾空白，纯空白返回 nil）
    private static func normalizedTag(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// 获取所有去重后的标签及其频率 (基于外部页面镜像，过滤纯空白脏标签)
    public func getAllTags(from pages: [KnowledgePage]) -> [String: Int] {
        var counts: [String: Int] = [:]
        for page in pages {
            for rawTag in page.tags {
                guard let tag = Self.normalizedTag(rawTag) else { continue }
                counts[tag, default: 0] += 1
            }
        }
        return counts
    }

    /// 获取排序后的标签列表（过滤纯空白脏标签并去重排序）
    public func sortedTags(from pages: [KnowledgePage]) -> [String] {
        var allTags = Set<String>()
        for page in pages {
            for rawTag in page.tags {
                guard let tag = Self.normalizedTag(rawTag) else { continue }
                allTags.insert(tag)
            }
        }
        return Array(allTags).sorted()
    }

    // MARK: - 业务操作

    /// 在全库范围内重命名标签（拦截空白名称与同名无意义重命名）
    public func renameTag(old: String, to new: String) async {
        guard let normalizedOld = Self.normalizedTag(old),
              let normalizedNew = Self.normalizedTag(new),
              normalizedOld != normalizedNew else {
            return
        }
        await store.renameTag(normalizedOld, to: normalizedNew)
        logger.addLog(
            action: .update,
            target: normalizedOld,
            details: FeatureConstants.LogDetails.renamedTag + FeatureConstants.LogDetails.toSpace + normalizedNew,
            module: FeatureConstants.ModuleName.tagStore
        )
    }

    /// 物理删除特定标签引用（忽略纯空白标签）
    public func deleteTag(_ tag: String) async {
        guard let normalized = Self.normalizedTag(tag) else { return }
        await store.deleteTag(normalized)
        logger.addLog(
            action: .delete,
            target: normalized,
            details: FeatureConstants.LogDetails.tagRemovedFromAllPages,
            module: FeatureConstants.ModuleName.tagStore
        )
    }

    /// 批量删除标签（过滤空白、去重并支持协作取消）
    public func bulkDeleteTags(_ tags: [String]) async {
        var seen: Set<String> = []
        let uniqueValidTags = tags.compactMap { raw -> String? in
            guard let normalized = Self.normalizedTag(raw),
                  seen.insert(normalized).inserted else {
                return nil
            }
            return normalized
        }
        guard !uniqueValidTags.isEmpty else { return }

        var deletedCount = 0
        for tag in uniqueValidTags {
            if Task.isCancelled { break }
            await store.deleteTag(tag)
            deletedCount += 1
        }
        guard deletedCount > 0 else { return }
        logger.addLog(
            action: .delete,
            target: FeatureConstants.DefaultValue.multipleTags,
            details: "\(FeatureConstants.LogDetails.tagRemovedFromAllPages) (\(deletedCount))",
            module: FeatureConstants.ModuleName.tagStore
        )
    }

    /// 注册新标签 (用于预设，忽略纯空白标签)
    public func addNewTag(_ tag: String) {
        guard let normalized = Self.normalizedTag(tag) else { return }
        logger.addLog(
            action: .update,
            target: normalized,
            details: FeatureConstants.LogDetails.newTagRegistered,
            module: FeatureConstants.ModuleName.tagStore
        )
    }
}

// MARK: - DependencyKey
import Dependencies

/// TagStore 依赖注入键
public enum TagStoreKey: DependencyKey {
    nonisolated public static var liveValue: TagStore { ServiceContainer.shared.resolve(TagStore.self) }

    nonisolated public static var testValue: TagStore {
        ServiceContainer.shared.resolveOptional(TagStore.self)
            ?? runOnMainSync { TagStore() }
    }
    nonisolated public static var previewValue: TagStore { testValue }
}

extension DependencyValues {
    nonisolated public var tagStore: TagStore {
        get { self[TagStoreKey.self] }
        set { self[TagStoreKey.self] = newValue }
    }
}
