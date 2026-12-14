//
//  VaultDataCoordinator.swift
//  ZhiYu
//
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层
//  核心职责：Vault 数据协调器 — 笔记本元数据加载/初始化、演示库构建与自动热恢复活跃笔记本连接。
//
import Foundation
import UFPDesignSystem

// MARK: - 数据迁移与统计

extension VaultService {

    /// 加载所有笔记本元数据。
    /// 确保系统预置的初始笔记本（"知识图谱"与"项目调研"）始终存在，
    /// 同时保留用户已创建的旧版笔记本数据不丢失。
    func loadVaults() {
        Task {
            guard let vaultRepository = vaultRepository else {
                Logger.shared.warning(" [VaultService] loadVaults 被跳过，因为 vaultRepository 未在 DI 注册")
                // 降级兜底：即使持久化仓储不可用，也要确保 UI 至少有内存级演示笔记本可展示
                self.vaults = buildFallbackDemoVaults()
                return
            }
            do {
                var loadedVaults = try await vaultRepository.fetchAllVaults()

                // 1. 针对历史语言切换可能产生的重复内置笔记本（如简体"知识图谱"与繁体"知識圖譜"）进行物理去重合并
                var seenDemoEnglishNames = Set<String>()
                var cleanedVaults: [Vault] = []
                var vaultsToDelete: [UUID] = []
                for vault in loadedVaults {
                    if vault.englishName == BuiltinVaultEnglishName.personalKM || vault.englishName == BuiltinVaultEnglishName.projectResearch {
                        if seenDemoEnglishNames.contains(vault.englishName) {
                            // 收集待删除的冗余笔记本 ID，遍历结束后串行删除避免竞态
                            vaultsToDelete.append(vault.id)
                            continue
                        }
                        seenDemoEnglishNames.insert(vault.englishName)
                    }
                    cleanedVaults.append(vault)
                }
                loadedVaults = cleanedVaults

                // 串行删除冗余的脏笔记本数据：同步物理擦除专属库目录，避免仅删元数据留下不可达页面
                for vaultID in vaultsToDelete {
                    do {
                        let dbURL = getVaultDatabaseURL(for: vaultID)
                        let folderURL = dbURL.deletingLastPathComponent()
                        if FileManager.default.fileExists(atPath: folderURL.path) {
                            try FileManager.default.removeItem(at: folderURL)
                        }
                        try await vaultRepository.deleteVault(id: vaultID)
                    } catch {
                        Logger.shared.error(" [VaultService] 冗余笔记本清理失败，保留元数据避免孤儿数据：\(vaultID.uuidString)", error: error)
                    }
                }

                // 2. 通过 englishName（locale-independent）确保 2 个内置笔记本始终存在，
                // 避免因 locale 变更或旧版命名差异导致内置笔记本缺失
                let demoVaults = buildDefaultDemoVaults()
                for demo in demoVaults {
                    let expectedName = demo.englishName
                    if !loadedVaults.contains(where: { $0.englishName == expectedName }) {
                        loadedVaults.append(demo)
                        try await vaultRepository.saveVault(demo)
                    }
                }

                self.vaults = loadedVaults
                await refreshAllPageCounts()
                autoRestoreActiveVault()
                applyDefaultVaultSelectionPolicy()
            } catch {
                Logger.shared.error(" [VaultService] Failed to asynchronously load notebook metadata: \(error)", error: error)
                self.vaults = buildFallbackDemoVaults()
                autoRestoreActiveVault()
                applyDefaultVaultSelectionPolicy()
            }
        }
    }

    /// 构建初始化的默认演示笔记本
    func buildDefaultDemoVaults() -> [Vault] {
        buildDemoVaultPair(id1: UUID(), id2: UUID())
    }

    /// 极端降级兜底：建立支持多语言本地化的内存级缓存笔记本
    /// 注意：pageCount 设为 0，实际页面数需在数据库可用后调用 refreshAllPageCounts 更新
    func buildFallbackDemoVaults() -> [Vault] {
        buildDemoVaultPair(id1: UUID(), id2: UUID())
    }

    /// 构建一对演示笔记本（知识图谱 + 项目调研），消除 buildDefaultDemoVaults 与 buildFallbackDemoVaults 的重复
    private func buildDemoVaultPair(id1: UUID, id2: UUID) -> [Vault] {
        let now = Date()
        return [
            makeDemoVault(id: id1, name: L10n.Vault.defaultName, icon: DesignTokens.Icons.Notebook.defaultBook, description: L10n.Vault.defaultDescription, now: now),
            makeDemoVault(id: id2, name: L10n.Vault.researchName, icon: DesignTokens.Icons.Notebook.defaultResearch, description: L10n.Vault.researchDescription, now: now)
        ]
    }

    /// 构建演示笔记本，消除 buildDefaultDemoVaults 与 buildFallbackDemoVaults 的重复 Vault 初始化
    private func makeDemoVault(id: UUID, name: String, icon: String, description: String, now: Date) -> Vault {
        Vault(
            id: id,
            name: name,
            createdAt: now,
            updatedAt: now,
            pageCount: 0,
            themePayload: nil,
            icon: icon,
            description: description
        )
    }

    /// 自动从持久化偏好中恢复最近一次使用的笔记本并执行底层 SQLite 物理热重载联接；
    /// 若持久化 ID 已失效或指向已删除笔记本，则清理脏持久化键并重置失效选中态以便默认策略接管。
    func autoRestoreActiveVault() {
        if let idString = keyStore?.string(forKey: AppConstants.Keys.Storage.vaultsSelectedID),
           let id = UUID(uuidString: idString),
           let vault = vaults.first(where: { $0.id == id }) {
            self.selectedVaultID = id
            keyStore?.set(vault.englishName, forKey: AppConstants.Keys.Storage.vaultSelectedEnglishName)
            Task {
                guard let databaseSwitcher = databaseSwitcher else {
                    Logger.shared.warning(" [VaultService] autoRestoreActiveVault 被跳过，因为 databaseSwitcher 未在 DI 注册")
                    return
                }
                do {
                    let dbURL = getVaultDatabaseURL(for: id)
                    try await databaseSwitcher.switchDatabaseRecoveringLegacySignature(to: id, at: dbURL)
                } catch {
                    Logger.shared.error(" [VaultService] Failed to auto-connect to the recently used physical database: \(error)", error: error)
                }
            }
            return
        }

        // 持久化键指向不存在或非法的笔记本 ID：清理脏键并复位失效的 selectedVaultID，确保默认选择策略可平滑兜底
        if keyStore?.string(forKey: AppConstants.Keys.Storage.vaultsSelectedID) != nil {
            keyStore?.removeObject(forKey: AppConstants.Keys.Storage.vaultsSelectedID)
            keyStore?.removeObject(forKey: AppConstants.Keys.Storage.vaultSelectedEnglishName)
        }
        if let currentSelected = selectedVaultID, !vaults.contains(where: { $0.id == currentSelected }) {
            self.selectedVaultID = nil
        }
    }

    // MARK: - 笔记本策略决策
    
    /// 应用默认笔记本自动选择策略（若注入策略要求自动选择，则选中首个笔记本以平滑过渡）
    func applyDefaultVaultSelectionPolicy() {
        guard selectionPolicy.shouldAutoSelectFirstVault,
              selectedVaultID == nil,
              let firstVault = vaults.first else { return }
        selectedVaultID = firstVault.id
        keyStore?.set(firstVault.englishName, forKey: AppConstants.Keys.Storage.vaultSelectedEnglishName)
        keyStore?.set(firstVault.id.uuidString, forKey: AppConstants.Keys.Storage.vaultsSelectedID)
        Task { [weak self] in
            guard let self, let databaseSwitcher = self.databaseSwitcher else { return }
            let dbURL = self.getVaultDatabaseURL(for: firstVault.id)
            try? await databaseSwitcher.switchDatabaseRecoveringLegacySignature(to: firstVault.id, at: dbURL)
        }
    }
}
