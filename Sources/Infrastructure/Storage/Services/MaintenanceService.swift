//
//  MaintenanceService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1] 基础设施层
//  核心职责：实现 Maintenance 模块的核心业务逻辑服务。
//
import Foundation
import UFPCore
import Dependencies
import Observation
import UFPStorage
import UFPDesignSystem

/// 系统维护服务 (L1-Infra)
/// 负责处理非核心业务的系统级管理任务。
@MainActor
public final class MaintenanceService {
    
    @ObservationIgnored @Dependency(\.pageStoreCapabilities) private var pageStore: any AnyPageStoreCapabilities
    @ObservationIgnored @Dependency(\.vaultService) private var vaultService: any VaultServiceProtocol
    @ObservationIgnored @Dependency(\.backupService) private var backupService: BackupService
    @ObservationIgnored @Dependency(\.logger) private var logger: any LoggerProtocol
    @ObservationIgnored @Dependency(\.undoService) private var undoService: UndoService?
    @ObservationIgnored @Dependency(\.keyStore) private var keyStore: (any KeyStoreProtocol)?

    /// 防重入标志：防止并发重复触发初始笔记本生成导致多 Vault 交替切库串写
    private var isGeneratingInitialNotebooks = false

    private var activeLogger: any LoggerProtocol {
        logger
    }

    public init() {}
    
    // MARK: - 演示数据与种子

    private enum PreseedConfig {
        static let maxVaultLoadWaitAttempts = 20
        static let vaultLoadPollIntervalMs = 50
    }

    /// 冷启动后台预播种内置演示笔记本，使笔记本广场首屏直接显示真实页数而非 0 页
    public func preseedBuiltInDemoVaultsIfNeeded() async {
        guard !isGeneratingInitialNotebooks else { return }
        await waitForVaultsIfNeeded()
        let builtInNames: Set<String> = [
            BuiltinVaultEnglishName.personalKM,
            BuiltinVaultEnglishName.projectResearch
        ]
        let targets = vaultService.vaults.filter { builtInNames.contains($0.englishName) && $0.pageCount == 0 }
        guard !targets.isEmpty else { return }

        isGeneratingInitialNotebooks = true
        defer { isGeneratingInitialNotebooks = false }

        let previousSelectedVaultID = vaultService.selectedVaultID
        let previousDBURL = DatabaseManager.shared.dbURL
        var didSwitchDatabase = false

        for vault in targets where !Task.isCancelled {
            if await preseedSingleDemoVault(vault) {
                didSwitchDatabase = true
            }
        }

        if didSwitchDatabase,
           let previousSelectedVaultID,
           let previousDBURL,
           vaultService.selectedVaultID == previousSelectedVaultID {
            do {
                try await DatabaseManager.shared.switchDatabaseRecoveringLegacySignature(to: previousSelectedVaultID, at: previousDBURL)
            } catch {
                // 审计 P1-4 配套：恢复用户原笔记本失败时必须显式告警。
                // 引擎此时已降级到内存库并广播 .databaseSwitchDegraded（SQLiteStore 等
                // 消费者会清空缓存），但若无本日志，排障者无法区分「主动降级」与「恢复失败」。
                Logger.shared.error(
                    "[MaintenanceService] 预播种后恢复用户原笔记本失败，引擎已降级内存模式: \(error.localizedDescription)",
                    error: error
                )
                // 同步写入结构化日志流，便于 Insight 排障面板检索
                activeLogger.addLog(
                    action: .error,
                    target: vaultService.selectedVaultID?.uuidString ?? "unknown",
                    details: StorageConstants.LogDetails.vaultRestoreFailed,
                    module: StorageConstants.LogModule.maintenance
                )
            }
        }
        await vaultService.refreshAllPageCounts()
    }

    private func waitForVaultsIfNeeded() async {
        for _ in 0..<PreseedConfig.maxVaultLoadWaitAttempts where vaultService.vaults.isEmpty {
            guard !Task.isCancelled else { return }
            try? await Task.sleep(for: .milliseconds(PreseedConfig.vaultLoadPollIntervalMs))
        }
    }

    private func preseedSingleDemoVault(_ vault: Vault) async -> Bool {
        let seedKey = "\(AppConstants.Keys.Storage.seededVaultPrefix)\(vault.id.uuidString)"
        guard keyStore?.bool(forKey: seedKey) != true else { return false }

        let dbURL = ApplicationStorageLocation.applicationSupport
            .appendingPathComponent(AppConstants.Storage.vaultsDirectoryName)
            .appendingPathComponent(vault.id.uuidString)
            .appendingPathComponent(AppConstants.Storage.vaultDatabaseName)

        do {
            keyStore?.set(true, forKey: seedKey)
            try await DatabaseManager.shared.switchDatabaseRecoveringLegacySignature(to: vault.id, at: dbURL)
            guard !Task.isCancelled else { return true }
            _ = try await generateDemoPages(for: vault)
            return true
        } catch {
            activeLogger.addLog(action: .error, target: vault.name, details: StorageConstants.LogDetails.initialNotebookFailed, module: StorageConstants.LogModule.maintenance)
            return false
        }
    }

    /// 生成演示数据，返回总数和每个笔记本的注入详情（带并发重入守卫、取消检查与原选中 Vault 恢复）
    public func generateInitialNotebooks() async -> (total: Int, details: [(name: String, count: Int)]) {
        guard !isGeneratingInitialNotebooks else {
            return (total: 0, details: [])
        }
        isGeneratingInitialNotebooks = true
        defer { isGeneratingInitialNotebooks = false }

        let originalVault = vaultService.currentVault
        ensureDemoVaultsExist()

        let existingVaults = vaultService.vaults
        guard !existingVaults.isEmpty else {
            do {
                let count = try await InitialNotebookGenerator.generate(in: pageStore)
                return (total: count, details: [(L10n.Vault.defaultName, count)])
            } catch {
                return (total: 0, details: [])
            }
        }

        var totalCount = 0
        var vaultDetails: [(name: String, count: Int)] = []
        for vault in existingVaults {
            if Task.isCancelled { break }
            do {
                try await vaultService.selectVaultAndWait(vault)
                if Task.isCancelled { break }

                let count = try await generateDemoPages(for: vault)
                totalCount += count
                vaultDetails.append((name: vault.name, count: count))
                await vaultService.refreshPageCount(for: vault.id)
                activeLogger.addLog(action: .create, target: vault.name, details: StorageConstants.LogDetails.initialNotebookPageCountRefreshed, module: StorageConstants.LogModule.maintenance)
            } catch {
                activeLogger.addLog(action: .error, target: vault.name, details: StorageConstants.LogDetails.initialNotebookFailed, module: StorageConstants.LogModule.maintenance)
            }
        }

        if let originalVault, vaultService.currentVault?.id != originalVault.id {
            try? await vaultService.selectVaultAndWait(originalVault)
        }
        return (total: totalCount, details: vaultDetails)
    }

    private func ensureDemoVaultsExist() {
        struct VaultConfig { let name: String; let icon: String; let description: String }
        let demoVaultConfigs: [VaultConfig] = [
            VaultConfig(name: L10n.Vault.defaultName, icon: DesignTokens.Icons.Notebook.defaultBook, description: L10n.Vault.defaultDescription),
            VaultConfig(name: L10n.Vault.researchName, icon: DesignTokens.Icons.Notebook.defaultResearch, description: L10n.Vault.researchDescription)
        ]

        let existingVaults = vaultService.vaults
        for config in demoVaultConfigs {
            let targetEnglishName = Vault(name: config.name).englishName
            if !existingVaults.contains(where: { $0.englishName == targetEnglishName }) {
                vaultService.createVault(name: config.name, icon: config.icon, description: config.description)
                activeLogger.addLog(action: .create, target: config.name, details: StorageConstants.LogDetails.initialNotebookVaultCreated, module: StorageConstants.LogModule.maintenance)
            }
        }
    }

    private func generateDemoPages(for vault: Vault) async throws -> Int {
        if vault.englishName == BuiltinVaultEnglishName.projectResearch
            || vault.name == L10n.Vault.researchName
            || vault.name == L10n.Vault.researchNameZh
            || vault.name == L10n.Vault.researchNameEn
            || vault.name == L10n.InitialNotebook.Log.projectResearch {
            return try await InitialNotebookGenerator.generateResearchNotebook(in: pageStore)
        }
        return try await InitialNotebookGenerator.generate(in: pageStore)
    }

    /// 填充默认引导内容
    public func seedDefaultContent(pages: [KnowledgePage], vaultName: String? = nil) async {
        guard pages.isEmpty else { return }

        let rawName = vaultName ?? vaultService.currentVault?.name
        let trimmedName = rawName?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let resolvedName = trimmedName, !resolvedName.isEmpty else { return }

        do {
            if resolvedName == L10n.Vault.defaultName || resolvedName == L10n.Vault.defaultNameZh || resolvedName == L10n.Vault.defaultNameEn {
                // 默认知识管理笔记本 — 注入 AI 概念与 API 日志演示数据
                try await seedNotebook(generator: { _ = try await InitialNotebookGenerator.generate(in: pageStore) },
                                      logTarget: L10n.InitialNotebook.Log.defaultDemoData,
                                      logDetails: StorageConstants.LogDetails.seededDefaultContent)
            } else if resolvedName == L10n.Vault.researchName || resolvedName == L10n.Vault.researchNameZh || resolvedName == L10n.Vault.researchNameEn || resolvedName == L10n.InitialNotebook.Log.projectResearch {
                // 项目调研笔记本 — 注入行业分析演示数据
                try await seedNotebook(generator: { _ = try await InitialNotebookGenerator.generateResearchNotebook(in: pageStore) },
                                      logTarget: L10n.InitialNotebook.Log.researchDemoData,
                                      logDetails: StorageConstants.LogDetails.seededResearchContent)
            } else {
                // 兜底：非空白笔记本注入默认演示数据
                try await seedNotebook(generator: { _ = try await InitialNotebookGenerator.generate(in: pageStore) },
                                      logTarget: L10n.InitialNotebook.Log.fallbackDemoData,
                                      logDetails: StorageConstants.LogDetails.seededFallbackContent)
            }
        } catch {
            activeLogger.addLog(action: .error, target: vaultName ?? L10n.InitialNotebook.Log.unknownVault, details: StorageConstants.LogDetails.seedFailedPrefix + "\(error)", module: StorageConstants.LogModule.maintenance)
        }
    }

    /// 执行笔记本种子注入并记录成功日志（消除三处 generate + addLog 重复）。
    private func seedNotebook(generator: () async throws -> Void, logTarget: String, logDetails: String) async throws {
        try await generator()
        activeLogger.addLog(action: .create, target: logTarget, details: logDetails, module: StorageConstants.LogModule.maintenance)
    }

    // MARK: - 系统重置

    /// 清除所有开发者数据 (重置系统)
    /// - Returns: 是否重置成功。迁移失败时数据库处于空壳状态（审计 P2-13），
    ///   此方法记录错误日志并返回 false，绝不发布 `.pagesCleared` 事件误导 UI。
    @discardableResult
    public func clearAllDeveloperData() async -> Bool {
        undoService?.clear()
        do {
            try await pageStore.resetDatabase()
        } catch {
            activeLogger.addLog(
                action: .error,
                target: StorageConstants.LogModule.maintenance,
                details: "resetDatabase 失败，数据库可能处于空壳 schema 状态：\(error)",
                module: StorageConstants.LogModule.maintenance
            )
            return false
        }
        AppEventBus.shared.publish(.pagesCleared)
        return true
    }

    // MARK: - 磁盘与日志

    /// 保存关键状态至磁盘并触发备份
    public func saveToDisk(pages: [KnowledgePage]) async {
        await activeLogger.saveToDisk()
        backupService.createBackup(pages: pages)
    }

    /// 从磁盘重新加载数据
    public func loadFromDisk() async {
        await pageStore.reloadFromDisk()
        await activeLogger.loadFromDisk()
    }

    /// 清理所有日志
    public func clearLogs() async {
        await activeLogger.clearAllLogs()
    }
}

// MARK: - DependencyKey

public enum MaintenanceServiceKey: DependencyKey {
    nonisolated public static var liveValue: MaintenanceService { ServiceContainer.shared.resolve(MaintenanceService.self) }

    nonisolated public static var testValue: MaintenanceService {
        ServiceContainer.shared.resolveOptional(MaintenanceService.self)
            ?? runOnMainSync { MaintenanceService() }
    }
    nonisolated public static var previewValue: MaintenanceService { testValue }
}

extension DependencyValues {
    nonisolated public var maintenanceService: MaintenanceService {
        get { self[MaintenanceServiceKey.self] }
        set { self[MaintenanceServiceKey.self] = newValue }
    }

    /// 可选 MaintenanceService 依赖（DI 未就绪时返回 nil）
    nonisolated public var maintenanceServiceOptional: MaintenanceService? {
        get { ServiceContainer.shared.resolveOptional(MaintenanceService.self) } // inject_exempt: DependencyValues getter
        set { /* 只读，setter 保留以符合 DependencyValues 协议 */ }
    }
}
