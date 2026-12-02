//
//  LWWSyncConflictResolver.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/06/01.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1.5] 领域层
//  核心职责：实现基于 LWW (Last-Writer-Wins) 策略的冲突合并算法。
//

import Foundation

/// 贯彻 智宇 数据最终一致性规约的冲突解决器。
public struct LWWSyncConflictResolver: SyncConflictResolver {
    
    public init() {}
    
    private func normalizedTitle(_ title: String) -> String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// 页面列表的 LWW 合并实现。
    /// 规则：
    /// 1. 本地自去重：若 local 自身包含重复 UUID，按较新 updatedAt 归并。
    /// 2. 物理对撞：UUID 相同，比较 updatedAt，取较新者。
    /// 3. 重名防止：UUID 不同但规范化标题（去首尾空白且忽略大小写）相同，跳过追加以保护数据库索引。
    /// 4. 无冲突：直接追加。
    public func mergePages(local: [KnowledgePage], remote: [KnowledgePage]) -> [KnowledgePage] {
        var merged: [KnowledgePage] = []
        var indexByID: [UUID: Int] = [:]
        var normalizedTitles = Set<String>()

        for localPage in local {
            if let existingIndex = indexByID[localPage.id] {
                if localPage.updatedAt >= merged[existingIndex].updatedAt {
                    merged[existingIndex] = localPage
                }
            } else {
                indexByID[localPage.id] = merged.count
                merged.append(localPage)
            }
            normalizedTitles.insert(normalizedTitle(localPage.title))
        }

        for remotePage in remote {
            if let localIndex = indexByID[remotePage.id] {
                // 1. 物理对撞：UUID 一致，取最近更新版本
                let localPage = merged[localIndex]
                if remotePage.updatedAt >= localPage.updatedAt {
                    merged[localIndex] = remotePage
                    normalizedTitles.insert(normalizedTitle(remotePage.title))
                }
            } else {
                let remoteKey = normalizedTitle(remotePage.title)
                if !normalizedTitles.contains(remoteKey) {
                    // 2. 远程新增：UUID 与规范化标题均无冲突，安全追加
                    indexByID[remotePage.id] = merged.count
                    merged.append(remotePage)
                    normalizedTitles.insert(remoteKey)
                }
            }
        }

        return merged
    }
    
    /// 审计日志的 LWW 去重合并实现。
    /// 规则：
    /// 1. 对本地与远程双方按 ID 去重（同 ID 保留较新时间戳）。
    /// 2. 按产生的物理时刻降序（由新到旧）+ ID 升序稳定排列。
    /// 3. 严格限制物理容量上限（滑动窗口 200 条），超限物理驱逐旧日志。
    public func mergeLogs(local: [LogEntry], remote: [LogEntry]) -> [LogEntry] {
        var byID: [UUID: LogEntry] = [:]
        for entry in local + remote {
            if let existing = byID[entry.id] {
                if entry.timestamp > existing.timestamp {
                    byID[entry.id] = entry
                }
            } else {
                byID[entry.id] = entry
            }
        }

        // 按时间戳降序、同时间戳按 UUID 升序确保跨运行结果完全确定
        var merged = Array(byID.values).sorted { lhs, rhs in
            if lhs.timestamp != rhs.timestamp {
                return lhs.timestamp > rhs.timestamp
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        // 触发容量削减阀值限制，强行裁剪保留最近条数
        let limit = SyncConstants.auditLogWindowLimit
        if merged.count > limit {
            merged = Array(merged.prefix(limit))
        }

        return merged
    }
}
