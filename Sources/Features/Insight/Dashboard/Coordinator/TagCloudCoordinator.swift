//
//  TagCloudCoordinator.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层
//  核心职责：负责 TagCloud 业务流的导航路由与协作管理。
//
import SwiftUI
import UFPCore
import Observation
import Dependencies

@MainActor
@Observable
final class TagCloudCoordinator {
    // ── 状态属性 ──
    var tags: [(tag: String, count: Int)] = []
    var selectedTag: String?
    var searchText = ""
    var isEditMode = false
    var selectedTagsForBulk: Set<String> = []
    
    // 弹窗控制
    var showAddTagDialog = false
    var addTagName = ""
    var tagToRename: String?
    var newTagName = ""
    var showDeleteConfirm = false
    var tagToDelete: String?
    
    // ── 基础设施依赖 ──
    @ObservationIgnored @Dependency(\.appStore) private var store: AppStore
    @ObservationIgnored @Dependency(\.haptic) private var haptic: any HapticFeedbackProtocol

    init(initialTag: String? = nil) {
        self.selectedTag = initialTag
    }

    // ── 计算属性 ──

    /// 经过搜索过滤后的标签列表（忽略搜索词首尾空白，避免纯空格清空全量标签）
    var filteredTags: [(tag: String, count: Int)] {
        let trimmedQuery = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedQuery.isEmpty { return tags }
        return tags.filter { $0.tag.localizedCaseInsensitiveContains(trimmedQuery) }
    }

    /// 基于选中标签筛选的页面列表
    var filteredPages: [KnowledgePage] {
        guard let tag = selectedTag else { return store.pages }
        return store.pages.filter { $0.tags.contains(tag) }
    }

    // ── 业务动作 ──

    /// 执行数据抓取
    func fetchData() async {
        let allTags = store.getAllTags()
        self.tags = allTags.map { (tag: $0.key, count: $0.value) }.sorted { $0.tag < $1.tag }
    }

    /// 执行标签重命名逻辑（剥离首尾空白与换行、跳过同名无操作，并同步更新批量选中集合）
    func performRename() {
        guard let old = tagToRename else { return }
        let trimmed = newTagName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        tagToRename = nil
        guard trimmed != old else { return }

        // Bug 修复：同步更新 selectedTag 与 selectedTagsForBulk，避免异步 Task 延迟导致 UI 状态不一致
        if selectedTag == old { selectedTag = trimmed }
        if selectedTagsForBulk.remove(old) != nil {
            selectedTagsForBulk.insert(trimmed)
        }
        Task {
            await store.renameTag(old, to: trimmed)
            await fetchData()
        }
        haptic.trigger(.success)
    }

    /// 执行标签删除逻辑
    func performDelete() {
        if let tag = tagToDelete {
            selectedTagsForBulk.remove(tag)
            if selectedTag == tag { selectedTag = nil }
            Task {
                await store.deleteTag(tag)
                await fetchData()
            }
        }
        tagToDelete = nil
        haptic.trigger(.success)
    }

    /// 创建新标签并自动设为选中状态（剥离首尾空白与换行）
    func performAddTag() {
        let trimmed = addTagName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        
        Task {
            store.addNewTag(trimmed)
            await fetchData()
            // 体验优化：若新创建的标签尚未被任何页面使用，将其作为空闲预设插入内存列表，供用户选中并关联页面
            if !self.tags.contains(where: { $0.tag == trimmed }) {
                self.tags.append((tag: trimmed, count: 0))
                self.tags.sort { $0.tag < $1.tag }
            }
            self.selectedTag = trimmed
        }
        
        addTagName = ""
        showAddTagDialog = false
        haptic.trigger(.success)
    }
    
    /// 批量删除（同步快照待删集合防连击重入，并清理指向已删标签的 selectedTag）
    func performBulkDelete() {
        guard !selectedTagsForBulk.isEmpty else { return }
        let deletedSet = selectedTagsForBulk
        let tagsToDelete = Array(deletedSet)
        selectedTagsForBulk.removeAll()
        if let current = selectedTag, deletedSet.contains(current) {
            selectedTag = nil
        }
        isEditMode = false
        Task {
            await store.bulkDeleteTags(tagsToDelete)
            await fetchData()
        }
        haptic.trigger(.success)
    }
    
    /// 切换Selection
    /// - Parameter tag: tag
    func toggleSelection(_ tag: String) {
        if selectedTagsForBulk.contains(tag) {
            selectedTagsForBulk.remove(tag)
        } else {
            selectedTagsForBulk.insert(tag)
        }
        haptic.trigger(.selection)
    }
}
