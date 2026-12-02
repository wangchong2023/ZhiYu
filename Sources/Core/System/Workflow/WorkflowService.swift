//
//  WorkflowService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L0.5] 系统集成层
//  核心职责：实现 Workflow 模块的核心业务逻辑服务。
//
import Foundation
import UFPCore
import Dependencies

/// 工作流服务：连接知识与外部系统（如提醒事项、日历）
@MainActor
final class WorkflowService: ObservableObject {
    static let shared = WorkflowService()

    private let injectedReminderService: (any ReminderServiceProtocol)?
    @Dependency(\.toastService) private var toastManager

    init(reminderService: (any ReminderServiceProtocol)? = nil) {
        self.injectedReminderService = reminderService
    }

    private var reminderService: any ReminderServiceProtocol {
        if let injected = injectedReminderService {
            return injected
        }
        return ServiceContainer.shared.resolve((any ReminderServiceProtocol).self)
    }
    
    enum WorkflowError: Error {
        case accessDenied
    }
    
    /// 请求提醒事项权限
    func requestAccess() async -> Bool {
        await reminderService.requestAccess()
    }
    
    private enum TaskParserConstants {
        static let asteriskTaskOpen = "* [ ] "
        static let asteriskTaskDone = "* [x]"
        static let asteriskTaskDoneUpper = "* [X]"
        static let taskPrefixLength: Int = 6
        static let bulletPrefixLength: Int = 2
        static let orderedListDot: Character = "."
        static let orderedListSpace: Character = " "
        static let asteriskToken = "*"
        static let underscoreToken = "_"
        static let backtickToken = "`"
    }

    /// 从 Markdown 文本提取未完成待办事项：严格匹配列表前缀，排除 `---`/`***` 分割线、`**粗体**`、`2026.05` 日期及已完成任务
    internal static func extractActionItems(from text: String) -> [String] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .compactMap { stripTaskPrefixIfActionable($0) }
            .map { stripInlineMarkdownFormatting($0) }
            .filter { !$0.isEmpty }
    }

    private static func stripTaskPrefixIfActionable(_ line: String) -> String? {
        let isCompletedTask = line.hasPrefix(CoreConstants.MarkdownSyntax.taskDone)
            || line.hasPrefix(CoreConstants.MarkdownSyntax.taskDoneUpper)
            || line.hasPrefix(TaskParserConstants.asteriskTaskDone)
            || line.hasPrefix(TaskParserConstants.asteriskTaskDoneUpper)
        guard !isCompletedTask else { return nil }

        if line.hasPrefix(CoreConstants.MarkdownSyntax.taskOpen) || line.hasPrefix(TaskParserConstants.asteriskTaskOpen) {
            return String(line.dropFirst(TaskParserConstants.taskPrefixLength))
        }
        if line.hasPrefix(CoreConstants.MarkdownSyntax.dashSpace) || line.hasPrefix(CoreConstants.MarkdownSyntax.asteriskSpace) {
            return String(line.dropFirst(TaskParserConstants.bulletPrefixLength))
        }
        let digits = line.prefix(while: { $0.isASCII && $0.isNumber })
        if !digits.isEmpty {
            let afterDigits = line.dropFirst(digits.count)
            if afterDigits.first == TaskParserConstants.orderedListDot,
               afterDigits.dropFirst().first == TaskParserConstants.orderedListSpace {
                return String(afterDigits.dropFirst(TaskParserConstants.bulletPrefixLength))
            }
        }
        return nil
    }

    private static func stripInlineMarkdownFormatting(_ raw: String) -> String {
        raw.replacingOccurrences(of: CoreConstants.MarkdownSyntax.boldItalic, with: "")
            .replacingOccurrences(of: CoreConstants.MarkdownSyntax.bold, with: "")
            .replacingOccurrences(of: CoreConstants.MarkdownSyntax.italic, with: "")
            .replacingOccurrences(of: TaskParserConstants.asteriskToken, with: "")
            .replacingOccurrences(of: TaskParserConstants.underscoreToken, with: "")
            .replacingOccurrences(of: CoreConstants.MarkdownSyntax.strikethrough, with: "")
            .replacingOccurrences(of: TaskParserConstants.backtickToken, with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    /// 将 AI 提取的行动项同步至系统提醒事项
    func syncToReminders(text: String, title: String) async throws {
        try Task.checkCancellation()
        let hasAccess = await requestAccess()
        guard hasAccess else {
            // 重构：将 Toast 硬编码文字替换为 L10n 强类型多语言接口
            toastManager.show(type: .error, message: L10n.Workflow.accessDeniedMessage)
            throw WorkflowError.accessDenied 
        }
        
        let tasks = Self.extractActionItems(from: text)
        Logger.shared.info(" [Workflow] Extracted to-do items: \(tasks.count) items")
        
        guard !tasks.isEmpty else {
            Logger.shared.warning(" [Workflow] Failed to parse to-do items from text")
            // 重构：将 Toast 硬编码文字替换为 L10n 强类型多语言接口
            toastManager.show(type: .info, message: L10n.Workflow.noTasksFoundMessage)
            return
        }
        
        // 重构：将带有插值的 Toast 消息转换为强类型格式化本地化输出
        toastManager.show(type: .processing, message: L10n.Workflow.syncingMessage(tasks.count), duration: 0)
        
        do {
            for task in tasks {
                try Task.checkCancellation()
                try await reminderService.createReminder(
                    title: task,
                    // 重构：将外部同步标签备注信息格式化为多语言引用
                    notes: L10n.Workflow.sourceNotes(title)
                )
            }
            
            Logger.shared.info(" [Workflow] Successfully synchronized \(tasks.count) items to Reminders")
            toastManager.dismiss()
            // 重构：将成功同步的 Toast 提示转换为多语言强类型输出
            toastManager.show(type: .success, message: L10n.Workflow.syncSuccessMessage(tasks.count))
            HapticFeedback.shared.trigger(.success)
        } catch is CancellationError {
            toastManager.dismiss()
            throw CancellationError()
        } catch {
            Logger.shared.error(" [Workflow] Sync failed: \(error.localizedDescription)", error: error)
            toastManager.dismiss()
            // 重构：将失败同步的 Toast 错误描述转换为多语言强类型输出
            toastManager.show(type: .error, message: L10n.Workflow.syncErrorMessage(error.localizedDescription))
            throw error
        }
    }
}

// MARK: - DependencyKey

enum WorkflowServiceKey: DependencyKey {
    nonisolated static var liveValue: WorkflowService {
        ServiceContainer.shared.resolveOptional(WorkflowService.self)
            ?? runOnMainSync { WorkflowService() }
    }
    nonisolated static var testValue: WorkflowService { liveValue }
    nonisolated static var previewValue: WorkflowService { liveValue }
}

extension DependencyValues {
    nonisolated var workflowService: WorkflowService {
        get { self[WorkflowServiceKey.self] }
        set { self[WorkflowServiceKey.self] = newValue }
    }
}
