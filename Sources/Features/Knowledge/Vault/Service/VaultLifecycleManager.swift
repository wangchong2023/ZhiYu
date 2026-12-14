//
//  VaultLifecycleManager.swift
//  ZhiYu
//
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层
//  核心职责：Vault 生命周期管理 — 创建/删除/重命名/选择/退出笔记本，含物理数据库级联切换与沙盒销毁。
//
import Foundation
import UFPCore

// MARK: - Vault 生命周期管理

extension VaultService {

    /// 取消挂起的异步切库任务并推进切库代次，防止过时切库任务回写覆盖新状态
    private func advanceSwitchGeneration() -> UInt64 {
        activeSwitchTask?.cancel()
        activeSwitchTask = nil
        switchGeneration &+= 1
        return switchGeneration
    }

    /// 校验当前切库上下文是否仍为最新活跃选择
    private func isActiveSwitch(vaultID: UUID, generation: UInt64) -> Bool {
        !Task.isCancelled && selectedVaultID == vaultID && switchGeneration == generation
    }

    /// 异步选择并等待数据库切换完成（用于批量数据操作等需要确保切换完成的场景）
    public func selectVaultAndWait(_ vault: Vault) async throws {
        let generation = advanceSwitchGeneration()
        persistVaultSelection(vault)

        guard let vaultRepository = vaultRepository,
              databaseSwitcher != nil else {
            Logger.shared.warning(" [VaultService] selectVaultAndWait 被跳过，因为相关数据库依赖未在 DI 注册")
            return
        }

        try? await vaultRepository.saveSetting(key: AppConstants.Keys.Storage.vaultsSelectedID, value: vault.id.uuidString)
        guard isActiveSwitch(vaultID: vault.id, generation: generation) else { return }
        NotificationCenter.default.post(name: .vaultWillSwitch, object: vault.id)

        try await performVaultDatabaseSwitch(for: vault.id, generation: generation)
    }

    /// 选择并激活目标笔记本，同时触发底层的专属物理数据库 WAL 切换。
    public func selectVault(_ vault: Vault) {
        let generation = advanceSwitchGeneration()
        persistVaultSelection(vault)
        NotificationCenter.default.post(name: .vaultWillSwitch, object: vault.id)

        activeSwitchTask = Task { [weak self] in
            guard let self else { return }
            guard let vaultRepository = self.vaultRepository else {
                Logger.shared.warning(" [VaultService] selectVault 物理切换被跳过，因为底层依赖未在 DI 注册")
                return
            }
            try? await vaultRepository.saveSetting(key: AppConstants.Keys.Storage.vaultsSelectedID, value: vault.id.uuidString)
            guard self.isActiveSwitch(vaultID: vault.id, generation: generation) else { return }

            guard self.databaseSwitcher != nil else {
                Logger.shared.warning(" [VaultService] selectVault 物理切换被跳过，因为底层依赖未在 DI 注册")
                return
            }
            do {
                try await self.performVaultDatabaseSwitch(for: vault.id, generation: generation)
            } catch {
                Logger.shared.error("[VaultService] selectVault switch failed: \(error.localizedDescription)", error: error)
            }
        }
    }

    /// 持久化笔记本选择状态，消除 selectVaultAndWait 与 selectVault 的重复 keyStore 设置
    private func persistVaultSelection(_ vault: Vault) {
        self.selectedVaultID = vault.id
        keyStore?.set(vault.id.uuidString, forKey: AppConstants.Keys.Storage.vaultsSelectedID)
        keyStore?.set(vault.englishName, forKey: AppConstants.Keys.Storage.vaultSelectedEnglishName)
    }

    /// 清空笔记本选择状态，消除 exitVault 与 deleteVault 的重复清理逻辑
    private func clearVaultSelectionState() {
        _ = advanceSwitchGeneration()
        self.selectedVaultID = nil
        keyStore?.removeObject(forKey: AppConstants.Keys.Storage.vaultsSelectedID)
        keyStore?.removeObject(forKey: AppConstants.Keys.Storage.vaultSelectedEnglishName)
        databaseSwitcher?.releaseDatabaseConnection()
    }

    /// 按 ID 查找并更新笔记本字段，消除 updateVault 与 renameVault 的重复 firstIndex + saveVaultToDatabase 模式
    private func updateVaultField(id: UUID, updater: (inout Vault) -> Void) {
        if let index = vaults.firstIndex(where: { $0.id == id }) {
            updater(&vaults[index])
            vaults[index].updatedAt = Date()
            saveVaultToDatabase(vaults[index])
        }
    }

    /// 统一执行保险库专属物理数据库切换与元数据更新
    private func performVaultDatabaseSwitch(for vaultID: UUID, generation: UInt64) async throws {
        guard isActiveSwitch(vaultID: vaultID, generation: generation),
              let databaseSwitcher = databaseSwitcher else { return }
        let dbURL = getVaultDatabaseURL(for: vaultID)
        try await databaseSwitcher.switchDatabaseRecoveringLegacySignature(to: vaultID, at: dbURL) {
            isActiveSwitch(vaultID: vaultID, generation: generation)
        }
        guard isActiveSwitch(vaultID: vaultID, generation: generation) else { return }
        try? await vaultRepository?.updateLastAccessed(id: vaultID)
        guard isActiveSwitch(vaultID: vaultID, generation: generation) else { return }
        await refreshPageCount(for: vaultID)
    }

    /// 退出当前选中的笔记本笔记本。
    public func exitVault() {
        NotificationCenter.default.post(name: .vaultWillSwitch, object: nil)

        clearVaultSelectionState()
    }

    /// 创建全新的笔记本。
    public func createVault(name: String, icon: String? = nil, description: String? = nil) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeName = trimmedName.isEmpty ? L10n.Vault.defaultName : trimmedName
        let newVault = Vault(
            id: UUID(),
            name: safeName,
            createdAt: Date(),
            updatedAt: Date(),
            pageCount: 0,
            themePayload: nil,
            icon: icon,
            description: description
        )
        saveVaultToDatabase(newVault)
        vaults.append(newVault)
        keyStore?.set(true, forKey: "\(AppConstants.Keys.Storage.seededVaultPrefix)\(newVault.id.uuidString)")
    }

    /// 更新已存在笔记本的配置元数据。
    public func updateVault(id: UUID, name: String, icon: String?, description: String?) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        updateVaultField(id: id) { vault in
            if !trimmedName.isEmpty {
                vault.name = trimmedName
            }
            vault.icon = icon
            vault.description = description
        }
    }

    /// 重命名特定的笔记本。
    public func renameVault(id: UUID, newName: String) {
        let trimmedName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        updateVaultField(id: id) { vault in
            vault.name = trimmedName
        }
    }

    /// 物理删除特定的笔记本（敏感操作，物理擦除物理磁盘文件）。
    public func deleteVault(id: UUID) {
        vaults.removeAll { $0.id == id }
        if selectedVaultID == id {
            NotificationCenter.default.post(name: .vaultWillSwitch, object: nil)
            clearVaultSelectionState()
        }

        Task {
            guard let vaultRepository = vaultRepository else {
                Logger.shared.warning(" [VaultService] deleteVault 中的元数据删除被跳过，因为 vaultRepository 未在 DI 注册")
                return
            }
            do {
                try await vaultRepository.deleteVault(id: id)
            } catch {
                Logger.shared.error(" [VaultService] Failed to delete notebook record from global metadata database: \(error)", error: error)
            }

            let dbURL = getVaultDatabaseURL(for: id)
            let folderURL = dbURL.deletingLastPathComponent()
            if FileManager.default.fileExists(atPath: folderURL.path) {
                try? FileManager.default.removeItem(at: folderURL)
                Logger.shared.info(" [VaultService] Physically erased notebook sandbox storage: \(id.uuidString)")
            }
        }
    }
}
