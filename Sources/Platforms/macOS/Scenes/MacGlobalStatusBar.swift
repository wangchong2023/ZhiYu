//
//  MacGlobalStatusBar.swift
//  ZhiYu
//
//  系统层级：[L3] 平台表现层 (macOS 专属)
//  核心职责：macOS 桌面主窗口 28pt 底部全局状态栏，展示知识库统计、后台任务脉冲与快捷搜索入口。
//

import SwiftUI
import ZhiYuDomain
import Dependencies
import UFPDesignSystem

/// 桌面全局状态栏统计快照（纯数据结构，支持单元测试）
struct MacStatusBarSnapshot: Equatable {
    let vaultName: String
    let pageCount: Int
    let totalCharacters: Int
    let runningTaskCount: Int

    static func build(vaultName: String, pages: [KnowledgePage], tasks: [GlobalTask]) -> MacStatusBarSnapshot {
        let chars = pages.reduce(0) { $0 + $1.content.count }
        let running = tasks.filter { task in
            if case .running = task.status { return true }
            if case .pending = task.status { return true }
            return false
        }.count
        return MacStatusBarSnapshot(
            vaultName: vaultName,
            pageCount: pages.count,
            totalCharacters: chars,
            runningTaskCount: running
        )
    }
}

/// macOS 专属 28pt 极简底部全局状态栏
@MainActor
struct MacGlobalStatusBar: View {
    @Environment(AppStore.self) private var store
    @Environment(VaultService.self) private var vaultService
    @Environment(Router.self) private var router
    @Dependency(\.taskCenter) private var taskCenter

    private var snapshot: MacStatusBarSnapshot {
        let vaultName = vaultService.currentVault?.name ?? L10n.Common.appName
        return MacStatusBarSnapshot.build(
            vaultName: vaultName,
            pages: store.pages,
            tasks: taskCenter.tasks
        )
    }

    var body: some View {
        VStack(spacing: .zero) {
            Divider()
            HStack(spacing: DesignTokens.Spacing.medium) {
                HStack(spacing: DesignTokens.Spacing.small) {
                    Text(snapshot.vaultName)
                        .fontWeight(.medium)
                        .foregroundStyle(.appText)
                    Text(FeatureConstants.Decorator.middleDot)
                    Text(L10n.Search.pagesCount(snapshot.pageCount))
                    Text(FeatureConstants.Decorator.middleDot)
                    Text("\(snapshot.totalCharacters) \(L10n.Common.Stat.totalWords)")
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.appSecondary)

                Spacer()

                Button {
                    router.navigateToTool(.taskCenter)
                } label: {
                    HStack(spacing: DesignTokens.Spacing.tiny) {
                        Circle()
                            .fill(snapshot.runningTaskCount > 0 ? Color.appAccent : Color.theme.green)
                            .frame(
                                width: FeatureConstants.WorkspaceV2.statusBarDotSize,
                                height: FeatureConstants.WorkspaceV2.statusBarDotSize
                            )
                        Text(
                            snapshot.runningTaskCount > 0
                                ? "\(L10n.Common.Workspace.statusBarRunningTasks) (\(snapshot.runningTaskCount))"
                                : L10n.Common.Workspace.statusBarReady
                        )
                    }
                    .font(.caption2)
                    .foregroundStyle(.appSecondary)
                }
                .buttonStyle(.plain)

                Button {
                    router.navigateToTool(.search)
                } label: {
                    Label(L10n.Common.Workspace.quickSearch, systemImage: DesignTokens.Icons.search)
                        .font(.caption2)
                        .foregroundStyle(.appSecondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, DesignTokens.Spacing.standardPadding)
            .frame(height: FeatureConstants.WorkspaceV2.statusBarHeight)
            .background(Color.appBackground.opacity(DesignTokens.Opacity.prominent))
        }
        .accessibilityIdentifier("MacGlobalStatusBar")
    }
}
