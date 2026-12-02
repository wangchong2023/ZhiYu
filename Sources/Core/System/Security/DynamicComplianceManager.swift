//
//  DynamicComplianceManager.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/08/02.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L0.5] 系统集成层
//  核心职责：支持合规告示文案的多语言强类型管理与云端/本地 RemoteConfig 动态覆盖与更新。
//
import Foundation
import os
import UFPCore

/// 动态合规告示与敏感词库管理中心
public final class DynamicComplianceManager: @unchecked Sendable, TestStateResettable {
    public static let shared = DynamicComplianceManager()

    private let lock = OSAllocatedUnfairLock()
    private var remoteTextOverrides: [String: [String: String]] = [:]
    private var remotePatternOverrides: [ComplianceCategory: [String]] = [:]

    private init() {
        // 单例自注册到测试状态重置注册表
        TestStateResetRegistry.shared.register(self)
    }

    /// 注册来自 RemoteConfig 或云端配置的动态覆盖文案与正则词库
    /// - Parameters:
    ///   - textOverrides: [LanguageCode: [Key: CustomMessage]]
    ///   - patternOverrides: [Category: [CustomRegexPatterns]]
    public func updateRemoteComplianceConfig(
        textOverrides: [String: [String: String]] = [:],
        patternOverrides: [ComplianceCategory: [String]] = [:]
    ) {
        lock.withLock {
            // 按语言码与分类键深合并增量文案，避免单分类 Patch 覆盖抹除其他语言/分类的存量配置
            for (langKey, entries) in textOverrides {
                var mergedLangEntries = self.remoteTextOverrides[langKey] ?? [:]
                for (entryKey, message) in entries {
                    let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        mergedLangEntries[entryKey] = trimmed
                    }
                }
                if !mergedLangEntries.isEmpty {
                    self.remoteTextOverrides[langKey] = mergedLangEntries
                }
            }

            // 按分类深合并增量正则，剔除空白与语法非法正则，避免破坏其他分类规则或污染匹配引擎
            for (category, rawPatterns) in patternOverrides {
                let validPatterns = rawPatterns
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { pattern in
                        !pattern.isEmpty && (try? NSRegularExpression(pattern: pattern, options: [])) != nil
                    }
                if !validPatterns.isEmpty {
                    self.remotePatternOverrides[category] = validPatterns
                }
            }
        }
        Logger.shared.info("[DynamicComplianceManager] 动态合规文案与正则表达式已更新")
    }

    /// 获取自适应当前语言的合规拒绝告知文案 (优先支持 RemoteConfig 动态覆盖，离线回退至 L10n)
    /// - Parameter category: 违规分类
    /// - Returns: 本地化/动态更新后的合规告示
    public func getComplianceMessage(for category: ComplianceCategory) -> String {
        let custom = lock.withLock { () -> String? in
            let lang = Locale.preferredLanguages.first?.lowercased() ?? "en"
            let langKey = lang.hasPrefix(CoreConstants.LanguageCode.zh) ? "zh-Hans" : "en"
            if let langDict = remoteTextOverrides[langKey],
               let customMsg = langDict[category.rawValue] {
                let trimmed = customMsg.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }
            return nil
        }
        // 回退至强类型 String Catalog (.xcstrings) 多语言
        return custom ?? L10n.Security.compliancePolicyViolation
    }

    /// 获取动态生效的重度违规正则表达式
    /// - Parameter category: 违规分类
    /// - Returns: 合并了本地离线底线与云端动态增量的正则表达式列表（保序去重，确保离线底线永不失效）
    public func getPatterns(for category: ComplianceCategory, fallback: [String]) -> [String] {
        let custom = lock.withLock { () -> [String] in
            remotePatternOverrides[category] ?? []
        }
        guard !custom.isEmpty else { return fallback }

        var seen = Set<String>()
        var merged: [String] = []
        for pattern in fallback + custom where seen.insert(pattern).inserted {
            merged.append(pattern)
        }
        return merged
    }

    // MARK: - TestStateResettable

    /// 重置单例状态用于测试隔离
    public func resetStateForTesting() {
        lock.withLock {
            remoteTextOverrides.removeAll()
            remotePatternOverrides.removeAll()
        }
    }
}
