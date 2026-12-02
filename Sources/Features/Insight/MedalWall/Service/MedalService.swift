//
//  MedalService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层
//  核心职责：实现 Medal 模块的核心业务逻辑服务。
//
import Foundation
import UFPCore
import Combine
import Dependencies
import SwiftUI
import UFPDesignSystem

/// 奖章系统服务：负责追踪用户成就并触发奖励弹窗
@MainActor
final class MedalService: ObservableObject, TestStateResettable {
    static let shared = MedalService()

    private var cancellables: Set<AnyCancellable> = []
    /// Factory 风格：属性类型标注为可选（T?）， 自动使用 resolveOptional
     @Dependency(\.keyStore) private var keyStore: (any KeyStoreProtocol)?

    struct Medal: Identifiable, Codable, Equatable {
        let id: String
        let titleKey: String
        let descKey: String
        let icon: String
        let colorHex: String
        let threshold: Int
        let category: Category

        enum Category: String, Codable {
            case accumulation // 知识积累 (节点数)
            case connection     // 知识链接 (链接数)
            case explore           // 探索 (首次行为)
        }
    }

    @Published var newlyEarnedMedal: Medal?
    @Published private(set) var pendingEarnedMedals: [Medal] = []
    @Published var earnedMedalIDs: Set<String> = []

    private enum MedalThreshold {
        static let first: Int = 1
        static let bronze: Int = 5
        static let silver: Int = 10
        static let gold: Int = 100
    }

    let allMedals: [Medal] = [
        // 1. 探索奖章
        Medal(id: MedalConstants.MedalID.firstPage, titleKey: MedalConstants.L10nKey.firstPageTitle, descKey: MedalConstants.L10nKey.firstPageDesc, icon: DesignTokens.Icons.sparkles, colorHex: MedalConstants.ColorHex.gold, threshold: MedalThreshold.first, category: .explore),

        // 2. 积累奖章 (节点数)
        Medal(id: MedalConstants.MedalID.nodes5, titleKey: MedalConstants.L10nKey.nodes5Title, descKey: MedalConstants.L10nKey.nodes5Desc, icon: DesignTokens.Icons.docBadgePlus, colorHex: MedalConstants.ColorHex.skyBlue, threshold: MedalThreshold.bronze, category: .accumulation),
        Medal(id: MedalConstants.MedalID.nodes10, titleKey: MedalConstants.L10nKey.nodes10Title, descKey: MedalConstants.L10nKey.nodes10Desc, icon: DesignTokens.Icons.booksVerticalFill, colorHex: MedalConstants.ColorHex.cyan, threshold: MedalThreshold.silver, category: .accumulation),
        Medal(id: MedalConstants.MedalID.nodes100, titleKey: MedalConstants.L10nKey.nodes100Title, descKey: MedalConstants.L10nKey.nodes100Desc, icon: DesignTokens.Icons.archiveboxFill, colorHex: MedalConstants.ColorHex.mint, threshold: MedalThreshold.gold, category: .accumulation),

        // 3. 连接奖章 (链接数)
        Medal(id: MedalConstants.MedalID.links5, titleKey: MedalConstants.L10nKey.links5Title, descKey: MedalConstants.L10nKey.links5Desc, icon: DesignTokens.Icons.link, colorHex: MedalConstants.ColorHex.pink, threshold: MedalThreshold.bronze, category: .connection),
        Medal(id: MedalConstants.MedalID.links10, titleKey: MedalConstants.L10nKey.links10Title, descKey: MedalConstants.L10nKey.links10Desc, icon: DesignTokens.Icons.linkBadgePlus, colorHex: MedalConstants.ColorHex.coral, threshold: MedalThreshold.silver, category: .connection),
        // 修正：将非法的系统图标 'hubball.fill' 替换为苹果原生支持的 'network'，以防勋章在界面上显示为隐形
        Medal(id: MedalConstants.MedalID.links100, titleKey: MedalConstants.L10nKey.links100Title, descKey: MedalConstants.L10nKey.links100Desc, icon: DesignTokens.Icons.networkSymbol, colorHex: MedalConstants.ColorHex.periwinkle, threshold: MedalThreshold.gold, category: .connection)
    ]

    private init() {
        // 单例自注册到测试状态重置注册表
        TestStateResetRegistry.shared.register(self)
        loadEarnedMedals()
        observeEvents()
    }

    /// 通过 AppEventBus 自动监听页面变更，解耦对 AppStore 的直接依赖
    private func observeEvents() {
        AppEventBus.shared.subscribe()
            .sink { [weak self] event in
                guard let self = self else { return }
                switch event {
                case .pageCreated(_, _, let nodeCount, let linkCount),
                     .pageUpdated(_, let nodeCount, let linkCount):
                    self.checkAchievements(nodeCount: nodeCount, linkCount: linkCount)
                case .pagesCleared:
                    self.reset()
                default:
                    break
                }
            }
            .store(in: &cancellables)
    }

    /// 检查并触发成就（单次事件解锁多枚勋章时按 FIFO 队列顺序展示，且仅执行单次写盘与触觉反馈）
    func checkAchievements(nodeCount: Int, linkCount: Int) {
        guard nodeCount >= 0 || linkCount >= 0 else { return }

        var newlyUnlocked: [Medal] = []
        for medal in allMedals {
            if earnedMedalIDs.contains(medal.id) { continue }

            var isEarned = false
            switch medal.category {
            case .explore where medal.id == MedalConstants.MedalID.firstPage:
                isEarned = nodeCount >= medal.threshold
            case .accumulation:
                isEarned = nodeCount >= medal.threshold
            case .connection:
                isEarned = linkCount >= medal.threshold
            default:
                break
            }

            if isEarned {
                earnedMedalIDs.insert(medal.id)
                newlyUnlocked.append(medal)
            }
        }

        guard !newlyUnlocked.isEmpty else { return }
        enqueueEarnedMedals(newlyUnlocked)
        saveEarnedMedals()
        HapticFeedback.shared.trigger(.success)
    }

    /// 关闭当前展示的新勋章弹窗，并自动弹出队列中下一枚待展示勋章
    func dismissNewlyEarnedMedal() {
        if !pendingEarnedMedals.isEmpty {
            newlyEarnedMedal = pendingEarnedMedals.removeFirst()
        } else {
            newlyEarnedMedal = nil
        }
    }

    private func enqueueEarnedMedals(_ medals: [Medal]) {
        for medal in medals {
            if newlyEarnedMedal == nil {
                newlyEarnedMedal = medal
            } else {
                pendingEarnedMedals.append(medal)
            }
        }
    }

    private func saveEarnedMedals() {
        if let data = try? JSONEncoder().encode(earnedMedalIDs) {
            keyStore?.set(data, forKey: AppConstants.Keys.Storage.earnedMedals)
        }
    }

    /// 从持久化加载已获得勋章，过滤已废弃或非法的未知 ID 防止解锁进度越界
    internal func loadEarnedMedals() {
        guard let data = keyStore?.data(forKey: AppConstants.Keys.Storage.earnedMedals),
              let decoded = try? JSONDecoder().decode(Set<String>.self, from: data) else {
            return
        }
        let validIDs = Set(allMedals.map { $0.id })
        earnedMedalIDs = decoded.intersection(validIDs)
    }

    /// 重置所有勋章数据 (Platinum Experience Item #6)
    func reset() {
        earnedMedalIDs.removeAll()
        pendingEarnedMedals.removeAll()
        newlyEarnedMedal = nil
        keyStore?.removeObject(forKey: AppConstants.Keys.Storage.earnedMedals)
    }

    // MARK: - TestStateResettable

    /// 重置单例状态用于测试隔离
    nonisolated func resetStateForTesting() {
        runOnMainSync {
            reset()
        }
    }
}
