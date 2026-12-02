//
//  AccessibilityService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L0.5] 系统集成层
//  核心职责：实现 Accessibility 模块的核心业务逻辑服务。
//
import Foundation
import UFPCore
import Combine
import Dependencies

// MARK: - Accessibility Service
/// Provides accessibility enhancements, VoiceOver support, and dynamic type scaling.
@MainActor
final class AccessibilityService: ObservableObject {
    @Published var isVoiceOverRunning: Bool = false
    @Published var isReduceMotionEnabled: Bool = false
    @Published var isHighContrastEnabled: Bool = false
    
    // MARK: - Animation Control
    var shouldAnimate: Bool {
        !isReduceMotionEnabled
    }
    
    // MARK: - VoiceOver Helpers
    /// pageAnnouncement
    /// - Parameter title: 页面标题
    /// - Parameter pageTypeDisplay: 页面类型显示名
    /// - Parameter statusDisplay: 页面状态显示名
    /// - Parameter tags: 标签列表
    /// - Parameter wordCount: 字数
    /// - Returns: 字符串
    static func pageAnnouncement(
        title: String,
        pageTypeDisplay: String,
        statusDisplay: String,
        tags: [String],
        wordCount: Int
    ) -> String {
        var parts: [String] = []
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty {
            parts.append(trimmedTitle)
        }
        parts.append(pageTypeDisplay)
        parts.append(statusDisplay)
        let validTags = tags
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !validTags.isEmpty {
            parts.append(L10n.Accessibility.tags + ": " + validTags.joined(separator: ", "))
        }
        let safeWordCount = max(0, wordCount)
        let wordStr = "\(safeWordCount) " + L10n.Accessibility.words
        parts.append(wordStr)
        return parts.joined(separator: ", ")
    }
    
    /// graphNodeAnnouncement
    /// - Parameter node: node
    /// - Parameter linkCount: 链接计数
    /// - Returns: 字符串
    static func graphNodeAnnouncement(_ node: GraphNode, linkCount: Int) -> String {
        let safeLinkCount = max(0, linkCount)
        return "\(node.title), \(node.pageType.displayName), \(safeLinkCount) " + L10n.Accessibility.links
    }
    
    // MARK: - Post Announcement
    /// 主动向 VoiceOver 系统发送语音公告（拦截纯空白文案防止打断视障用户朗读焦点）
    /// - Parameter text: 公告文案
    public static func postAnnouncement(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        @Dependency(\.accessibility) var platformService: any AccessibilityServiceProtocol
        platformService.postAnnouncement(trimmed)
    }
}
