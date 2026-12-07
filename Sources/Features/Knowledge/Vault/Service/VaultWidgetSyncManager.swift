//
//  VaultWidgetSyncManager.swift
//  ZhiYu
//
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层
//  核心职责：Vault 的 Widget/Watch 同步 — 页面计数刷新、App Group JSON 快照写入与主库兜底统计。
//
import Foundation

// MARK: - Widget / Watch 同步管理

extension VaultService {

    /// 从当前活跃数据库查询实际页面数并写回全局元数据 + App Group JSON 快照（阻断跨库错写）
    public func refreshPageCount(for vaultID: UUID) async {
        guard let databaseSwitcher = databaseSwitcher,
              let vaultRepository = vaultRepository else {
            Logger.shared.warning(" [VaultService] refreshPageCount 被跳过，因为数据库相关依赖未在 DI 注册")
            return
        }
        if let activeID = selectedVaultID, activeID != vaultID {
            Logger.shared.warning("[VaultService] refreshPageCount 跳过非活跃库请求，防止跨库错写页数")
            return
        }
        do {
            let count = try await databaseSwitcher.countPagesInCurrentVault()
            if let activeID = selectedVaultID, activeID != vaultID {
                return
            }
            Logger.shared.info("[VaultService] refreshPageCount: vault=\(vaultID.uuidString.prefix(AppConstants.Keys.ImportLimits.uuidPrefixLength)) count=\(count)")
            if let index = vaults.firstIndex(where: { $0.id == vaultID }) {
                vaults[index].pageCount = count
                try await vaultRepository.saveVault(vaults[index])
            }
            await writeWidgetStatsSnapshot(pageCount: count, linkCount: WidgetSnapshotKey.minValidCount, tagCount: WidgetSnapshotKey.minValidCount)
        } catch {
            Logger.shared.warning("[VaultService] refreshPageCount failed: \(error.localizedDescription)")
        }
    }

    /// 构造安全可序列化的 Widget 统计快照 JSON（钳位负数并过滤 NaN/Infinity 防止 ObjC NSException 崩溃）
    internal static func buildWidgetStatsSnapshotData(
        pageCount: Int,
        linkCount: Int = 0,
        tagCount: Int = 0,
        dailyInsightTitle: String = L10n.Widget.llmWikiChunking,
        dailyInsightContent: String = L10n.Widget.llmWikiDescription,
        flashThoughtSummary: String = L10n.Widget.flashThoughtSub,
        distribution: [String: Double] = FeatureConstants.SourceType.defaultWidgetDistribution
    ) -> Data? {
        let safeDistribution = distribution.mapValues { value -> Double in
            (value.isFinite && value >= WidgetSnapshotKey.minValidWeight) ? value : WidgetSnapshotKey.minValidWeight
        }
        let snapshot: [String: Any] = [
            WidgetSnapshotKey.pageCount: max(pageCount, WidgetSnapshotKey.minValidCount),
            WidgetSnapshotKey.linkCount: max(linkCount, WidgetSnapshotKey.minValidCount),
            WidgetSnapshotKey.tagCount: max(tagCount, WidgetSnapshotKey.minValidCount),
            WidgetSnapshotKey.dailyInsightTitle: dailyInsightTitle,
            WidgetSnapshotKey.dailyInsightContent: dailyInsightContent,
            WidgetSnapshotKey.flashThoughtSummary: flashThoughtSummary,
            WidgetSnapshotKey.distribution: safeDistribution,
            WidgetSnapshotKey.recentPages: []
        ]
        guard JSONSerialization.isValidJSONObject(snapshot) else { return nil }
        return try? JSONSerialization.data(withJSONObject: snapshot)
    }

    /// 将当前 vault 的统计与每日洞察快照写入 App Group JSON（供 Widget Extension & Watch 读取）
    func writeWidgetStatsSnapshot(
        pageCount: Int,
        linkCount: Int = 0,
        tagCount: Int = 0,
        dailyInsightTitle: String = L10n.Widget.llmWikiChunking,
        dailyInsightContent: String = L10n.Widget.llmWikiDescription,
        flashThoughtSummary: String = L10n.Widget.flashThoughtSub,
        distribution: [String: Double] = FeatureConstants.SourceType.defaultWidgetDistribution
    ) async {
        guard let groupURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: AppConstants.Storage.appGroupIdentifier
        ) else { return }

        guard let data = Self.buildWidgetStatsSnapshotData(
            pageCount: pageCount,
            linkCount: linkCount,
            tagCount: tagCount,
            dailyInsightTitle: dailyInsightTitle,
            dailyInsightContent: dailyInsightContent,
            flashThoughtSummary: flashThoughtSummary,
            distribution: distribution
        ) else {
            Logger.shared.warning("[VaultService] Widget snapshot serialization skipped due to invalid JSON payload")
            return
        }
        let url = groupURL.appendingPathComponent(AppConstants.Storage.widgetStatsFileName)
        do {
            try data.write(to: url, options: .atomic)
            Logger.shared.info("[VaultService] Widget & Watch snapshot written: pageCount=\(max(pageCount, WidgetSnapshotKey.minValidCount)) to \(url.lastPathComponent)")
        } catch {
            Logger.shared.warning("[VaultService] Widget snapshot write failed: \(error.localizedDescription)")
        }
    }

    /// 启动后刷新全部笔记本的页面计数（直接读取各 vault 数据库 file，支持取消早退）
    public func refreshAllPageCounts() async {
        guard let databaseSwitcher = databaseSwitcher,
              let vaultRepository = vaultRepository else {
            Logger.shared.warning(" [VaultService] refreshAllPageCounts 被跳过，因为数据库依赖未在 DI 注册")
            return
        }
        var anyVaultHasDB = false
        for vault in vaults {
            guard !Task.isCancelled else { return }
            let dbURL = getVaultDatabaseURL(for: vault.id)
            guard FileManager.default.fileExists(atPath: dbURL.path) else { continue }
            anyVaultHasDB = true
            do {
                let count = try await databaseSwitcher.countPages(at: dbURL)
                guard !Task.isCancelled else { return }
                if let index = vaults.firstIndex(where: { $0.id == vault.id }) {
                    vaults[index].pageCount = count
                    try? await vaultRepository.saveVault(vaults[index])
                }
            } catch {
                Logger.shared.warning("[VaultService] refreshPageCount failed for \(vault.name): \(error.localizedDescription)")
            }
        }
        if !anyVaultHasDB, let activeID = selectedVaultID, !Task.isCancelled {
            await refreshPageCountFromMainDB(for: activeID)
        }
    }

    /// 从主数据库（App.sqlite）读取页面计数，仅赋值给指定活跃 vault。
    func refreshPageCountFromMainDB(for vaultID: UUID) async {
        guard let databaseSwitcher = databaseSwitcher else {
            Logger.shared.warning(" [VaultService] refreshPageCountFromMainDB 被跳过，因为 databaseSwitcher 未在 DI 注册")
            return
        }
        guard let vaultRepository = vaultRepository else {
            Logger.shared.warning(" [VaultService] refreshPageCountFromMainDB 被跳过，因为 vaultRepository 未在 DI 注册")
            return
        }
        if let activeID = selectedVaultID, activeID != vaultID {
            return
        }
        do {
            let count = try await databaseSwitcher.countPagesInCurrentVault()
            if let activeID = selectedVaultID, activeID != vaultID {
                return
            }
            if let index = vaults.firstIndex(where: { $0.id == vaultID }) {
                vaults[index].pageCount = count
                try? await vaultRepository.saveVault(vaults[index])
            }
            Logger.shared.info("[VaultService] Fallback: set pageCount=\(count) from main DB for active vault")
        } catch {
            Logger.shared.error("[VaultService] refreshPageCountFromMainDB failed", error: error)
        }
    }
}

// MARK: - Widget 快照 JSON Key

/// Widget 统计快照 JSON 序列化 key 常量
enum WidgetSnapshotKey {
    static let minValidCount: Int = 0
    static let minValidWeight: Double = 0.0
    static let pageCount = "pageCount"
    static let linkCount = "linkCount"
    static let tagCount = "tagCount"
    static let dailyInsightTitle = "dailyInsightTitle"
    static let dailyInsightContent = "dailyInsightContent"
    static let flashThoughtSummary = "flashThoughtSummary"
    static let distribution = "distribution"
    static let recentPages = "recentPages"
}
