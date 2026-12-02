//
//  PromptService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1] 基础设施层
//  核心职责：实现 Prompt 模块的核心业务逻辑服务。
//
import Foundation
import Combine
import Dependencies

/// [L2] 领域服务：统一 Prompt 资产管理中心
/// 实现提示词与逻辑代码的解耦，便于后续调优与多语言适配。
@Observable
public final class PromptService: @unchecked Sendable {
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()
    @ObservationIgnored private var defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        reload()
        setupObservers()
    }

    private func setupObservers() {
        NotificationCenter.default.publisher(for: .languageChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateLocalizables()
            }
            .store(in: &cancellables)
    }

    private enum PromptStorageKeys {
        static let mindmap = "prompt_mindmap"
        static let quiz = "prompt_quiz"
        static let slides = "prompt_slides"
        static let report = "prompt_report"
        static let expansion = "prompt_expansion"
        static let userShortcuts = "prompt_user_shortcuts"
    }

    private func nonBlankSavedPrompt(forKey key: String) -> String? {
        guard let raw = defaults.string(forKey: key),
              !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return raw
    }

    private func load() {
        if let savedMindmap = nonBlankSavedPrompt(forKey: PromptStorageKeys.mindmap) { self.mindmapPrompt = savedMindmap }
        if let savedQuiz = nonBlankSavedPrompt(forKey: PromptStorageKeys.quiz) { self.quizPrompt = savedQuiz }
        if let savedSlides = nonBlankSavedPrompt(forKey: PromptStorageKeys.slides) { self.slidesPrompt = savedSlides }
        if let savedReport = nonBlankSavedPrompt(forKey: PromptStorageKeys.report) { self.reportPrompt = savedReport }
        if let expansion = nonBlankSavedPrompt(forKey: PromptStorageKeys.expansion) { self.expansionPrompt = expansion }
        
        if let data = defaults.data(forKey: PromptStorageKeys.userShortcuts),
           let decoded = try? JSONDecoder().decode([ShortcutItem].self, from: data) {
            self.userShortcuts = decoded
        }
    }

    // MARK: - 检索增强 (RAG) 相关

    public var queryRewritePrompt: String = L10n.AI.Prompt.queryRewrite

    public var rerankPrompt: String = L10n.AI.Prompt.rerank

    public var queryExpansionPrompt: String = L10n.AI.Prompt.queryExpansion

    // MARK: - 知识维护相关

    public var potentialLinksPrompt: String = L10n.AI.Prompt.potentialLinks

    public var foldingPrompt: String = L10n.AI.Prompt.folding

    public var refactorPrompt: String = L10n.AI.Prompt.refactor

    // MARK: - 知识合成 (Synthesis) 相关

    public var fixSuggestionPrompt: String = L10n.AI.Prompt.fixSuggestion

    public var mindmapPrompt: String = L10n.AI.Prompt.Default.mindmap
    public var quizPrompt: String = L10n.AI.Prompt.Default.quiz
    public var slidesPrompt: String = L10n.AI.Prompt.Default.slides
    public var summaryPrompt: String = L10n.AI.Prompt.Default.summary
    public var actionPrompt: String = L10n.AI.Prompt.Default.actions
    public var infographicPrompt: String = L10n.AI.Prompt.Default.infographic
    public var insightQuestionsPrompt: String = L10n.AI.Prompt.Default.insightQuestions
    public var reportPrompt: String = L10n.AI.Prompt.Default.report
    public var expansionPrompt: String = L10n.AI.Prompt.Default.expansion
    public var expansionSystemPrompt: String = "You are a senior knowledge expert and researcher. Your goal is to provide deep, insightful expansion of existing knowledge."

    // MARK: - 用户资产

    public var userShortcuts: [ShortcutItem] = []

    /// 默认快捷项列表（用于初始化与重置场景）
    private static let defaultShortcuts: [ShortcutItem] = [
        ShortcutItem(text: L10n.AI.Prompt.Shortcut.deepReview, localizationKey: L10n.AI.Prompt.Shortcut.Key.deepReview),
        ShortcutItem(text: L10n.AI.Prompt.Shortcut.findGaps, localizationKey: L10n.AI.Prompt.Shortcut.Key.findGaps),
        ShortcutItem(text: L10n.AI.Prompt.Shortcut.studyPath, localizationKey: L10n.AI.Prompt.Shortcut.Key.studyPath)
    ]

    /// 更新Localizables（完整刷新全部内置与未自定义的合成/检索 Prompt）
    public func updateLocalizables() {
        if userShortcuts.isEmpty {
            userShortcuts = Self.defaultShortcuts
        }
        queryRewritePrompt = L10n.AI.Prompt.queryRewrite
        rerankPrompt = L10n.AI.Prompt.rerank
        queryExpansionPrompt = L10n.AI.Prompt.queryExpansion
        potentialLinksPrompt = L10n.AI.Prompt.potentialLinks
        foldingPrompt = L10n.AI.Prompt.folding
        refactorPrompt = L10n.AI.Prompt.refactor
        fixSuggestionPrompt = L10n.AI.Prompt.fixSuggestion
        summaryPrompt = L10n.AI.Prompt.Default.summary
        actionPrompt = L10n.AI.Prompt.Default.actions
        infographicPrompt = L10n.AI.Prompt.Default.infographic
        insightQuestionsPrompt = L10n.AI.Prompt.Default.insightQuestions

        if nonBlankSavedPrompt(forKey: PromptStorageKeys.mindmap) == nil { mindmapPrompt = L10n.AI.Prompt.Default.mindmap }
        if nonBlankSavedPrompt(forKey: PromptStorageKeys.quiz) == nil { quizPrompt = L10n.AI.Prompt.Default.quiz }
        if nonBlankSavedPrompt(forKey: PromptStorageKeys.slides) == nil { slidesPrompt = L10n.AI.Prompt.Default.slides }
        if nonBlankSavedPrompt(forKey: PromptStorageKeys.report) == nil { reportPrompt = L10n.AI.Prompt.Default.report }
        if nonBlankSavedPrompt(forKey: PromptStorageKeys.expansion) == nil { expansionPrompt = L10n.AI.Prompt.Default.expansion }
    }

    /// reload
    public func reload() {
        load()
        updateLocalizables()
    }

    /// 保存（空白 Prompt 自动清除覆盖项以回退默认系统指令）
    public func save() {
        persistPrompt(mindmapPrompt, forKey: PromptStorageKeys.mindmap)
        persistPrompt(quizPrompt, forKey: PromptStorageKeys.quiz)
        persistPrompt(slidesPrompt, forKey: PromptStorageKeys.slides)
        persistPrompt(reportPrompt, forKey: PromptStorageKeys.report)
        persistPrompt(expansionPrompt, forKey: PromptStorageKeys.expansion)
        
        if let encoded = try? JSONEncoder().encode(userShortcuts) {
            defaults.set(encoded, forKey: PromptStorageKeys.userShortcuts)
        }
        Logger.shared.info("Prompt configurations saved to UserDefaults.")
    }

    private func persistPrompt(_ value: String, forKey key: String) {
        if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            defaults.removeObject(forKey: key)
        } else {
            defaults.set(value, forKey: key)
        }
    }

    /// 重置
    public func reset() {
        defaults.removeObject(forKey: PromptStorageKeys.mindmap)
        defaults.removeObject(forKey: PromptStorageKeys.quiz)
        defaults.removeObject(forKey: PromptStorageKeys.slides)
        defaults.removeObject(forKey: PromptStorageKeys.report)
        defaults.removeObject(forKey: PromptStorageKeys.expansion)
        defaults.removeObject(forKey: PromptStorageKeys.userShortcuts)

        self.mindmapPrompt = L10n.AI.Prompt.Default.mindmap
        self.quizPrompt = L10n.AI.Prompt.Default.quiz
        self.slidesPrompt = L10n.AI.Prompt.Default.slides
        self.reportPrompt = L10n.AI.Prompt.Default.report
        self.expansionPrompt = L10n.AI.Prompt.Default.expansion
        
        self.userShortcuts = Self.defaultShortcuts

        Logger.shared.info("Prompt configurations reset to default.")
    }

    /// 根据当前客户端界面语言动态生成的 AI 多语言回复 Prompt 指令
    public var languageInstruction: String {
        let langCode = Localized.currentLanguage
        return "\n\nPlease reply in the user's current locale language (\(langCode))."
    }
}

// MARK: - PromptService DependencyKey

private enum PromptServiceKey: DependencyKey {
    private enum Constants {
        static let testSuiteName = "test"
    }

    static var liveValue: PromptService {
        PromptService(defaults: .standard)
    }
    static let testValue: PromptService = {
        guard let defaults = UserDefaults(suiteName: Constants.testSuiteName) else {
            return PromptService(defaults: .standard)
        }
        return PromptService(defaults: defaults)
    }()
    static let previewValue: PromptService = PromptService(defaults: .standard)
}

extension DependencyValues {
    /// Prompt 服务依赖（原 PromptService.shared）
    public var promptService: PromptService {
        get { self[PromptServiceKey.self] }
        set { self[PromptServiceKey.self] = newValue }
    }
}

public struct ShortcutItem: Identifiable, Equatable, Codable, Sendable {
    public var id = UUID()
    public var rawText: String
    public var localizationKey: String?
    
    public var text: String {
        get {
            if let key = localizationKey {
                return Localized.tr(key, table: "AI")
            }
            return rawText
        }
        set {
            rawText = newValue
            localizationKey = nil
        }
    }
    
    public init(text: String, localizationKey: String? = nil) {
        self.rawText = text
        self.localizationKey = localizationKey
    }
}
