//
//  NotebookHubViewModel.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层
//  核心职责：管理 NotebookHub 视图的状态绑定与数据交互逻辑。
//
import Foundation
import Observation
import SwiftUI
import UFPDesignSystem

/// 笔记本工作台视图模型
@Observable
@MainActor
public final class NotebookHubViewModel {
    
    // MARK: - 状态属性
    
    /// 显示模式
    public enum DisplayMode {
        case grid, list
        
        var icon: String {
            self == .grid ? DesignTokens.Icons.gridOutline : DesignTokens.Icons.list
        }
    }
    
    /// 排序方式
    public enum SortOption {
        case date, name
    }
    
    /// 当前显示模式
    public var displayMode: DisplayMode = .grid
    
    /// 当前排序方式
    public var sortOption: SortOption = .date
    
    /// 是否正在显示创建笔记本的弹窗
    public var isShowingCreateSheet: Bool = false
    
    /// 新笔记本名称
    public var newNotebookName: String = "" {
        didSet {
            let limit = DesignTokens.Metrics.maxNotebookNameLength
            if newNotebookName.count > limit {
                newNotebookName = String(newNotebookName.prefix(limit))
            }
        }
    }
    
    /// 新笔记本图标 (Emoji)
    public var newNotebookIcon: String = DesignTokens.Icons.Notebook.options.first ?? DesignTokens.Icons.Notebook.fallback
    
    /// 新笔记本描述
    public var newNotebookDescription: String = ""
    
    /// 是否正在处理加载
    public var isLoading: Bool = false
    
    /// 搜索文本
    public var searchText: String = ""
    
    // ── 编辑/重命名相关状态 ──
    public var isShowingRenameAlert: Bool = false
    public var isShowingEditSheet: Bool = false
    public var editingVault: Vault?
    public var editingName: String = "" {
        didSet {
            let limit = DesignTokens.Metrics.maxNotebookNameLength
            if editingName.count > limit {
                editingName = String(editingName.prefix(limit))
            }
        }
    }
    public var editingIcon: String = ""
    public var editingDescription: String = ""
    
    // MARK: - 依赖
    
    private let vaultService = VaultService.shared
    
    // MARK: - 初始化
    
    public init() {}
    
    // MARK: - 业务逻辑
    
    /// 所有笔记本列表
    /// 过滤后的笔记本列表
    /// 过滤且排序后的笔记本列表
    public var notebooks: [Vault] {
        var result = vaultService.vaults
        
        // 1. 过滤（忽略纯空白搜索词，避免用户输入空格把全部笔记本误过滤为空）
        let trimmedQuery = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty {
            result = result.filter {
                $0.name.localizedCaseInsensitiveContains(trimmedQuery)
            }
        }
        
        // 2. 排序
        switch sortOption {
        case .date:
            // 默认按创建时间倒序排列 (最新创建的在前)
            result.sort { $0.createdAt > $1.createdAt }
        case .name:
            result.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        
        return result
    }
    
    /// 切换显示模式
    public func toggleDisplayMode() {
        displayMode = (displayMode == .grid) ? .list : .grid
    }
    
    /// 选择Notebook
    /// - Parameter notebook: notebook
    public func selectNotebook(_ notebook: Vault) {
        Router.shared.openNotebook(notebook, using: vaultService)
    }
    
    /// 创建新笔记本
    public func createNotebook() {
        let trimmedName = newNotebookName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }

        let trimmedIcon = newNotebookIcon.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDescription = newNotebookDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        let icon = trimmedIcon.isEmpty ? nil : trimmedIcon
        let description = trimmedDescription.isEmpty ? nil : trimmedDescription

        vaultService.createVault(
            name: trimmedName,
            icon: icon,
            description: description
        )

        // 重置状态
        newNotebookName = ""
        newNotebookIcon = DesignTokens.Icons.Notebook.options.first ?? DesignTokens.Icons.Notebook.fallback
        newNotebookDescription = ""
        isShowingCreateSheet = false
    }
    
    /// 删除笔记本
    /// - Parameter id: 笔记本 ID
    public func deleteNotebook(id: UUID) {
        vaultService.deleteVault(id: id)
    }
    
    /// 准备编辑 (全量属性)
    public func prepareEdit(_ vault: Vault) {
        editingVault = vault
        editingName = vault.name
        editingIcon = vault.icon ?? ""
        editingDescription = vault.description ?? ""
        isShowingEditSheet = true
    }
    
    /// 执行编辑保存（拒绝空或纯空白名称，并规范化裁剪名称/图标/描述首尾空白）
    public func confirmEdit() {
        guard let vault = editingVault else { return }
        let trimmedName = editingName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }

        let trimmedIcon = editingIcon.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDescription = editingDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        vaultService.updateVault(
            id: vault.id,
            name: trimmedName,
            icon: trimmedIcon.isEmpty ? nil : trimmedIcon,
            description: trimmedDescription.isEmpty ? nil : trimmedDescription
        )
        editingVault = nil
        isShowingEditSheet = false
    }
    
    /// 准备重命名 (仅名称，用于 Alert 场景)
    public func prepareRename(_ vault: Vault) {
        editingVault = vault
        editingName = vault.name
        isShowingRenameAlert = true
    }
    
    /// 执行重命名保存
    public func confirmRename() {
        guard let vault = editingVault else { return }
        let trimmed = editingName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        renameNotebook(id: vault.id, newName: trimmed)
        editingVault = nil
        editingName = ""
        isShowingRenameAlert = false
    }
    
    /// 重命名笔记本
    /// - Parameters:
    ///   - id: 笔记本 ID
    ///   - newName: 新名称
    public func renameNotebook(id: UUID, newName: String) {
        vaultService.renameVault(id: id, newName: newName)
    }
}
