//
//  PageHistoryView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：构建 PageHistory 界面的 UI 视图层组件。
//
import SwiftUI
import Foundation
import UFPDesignSystem

struct PageHistoryView: View {
    let page: any KnowledgePageRepresentable
    @Environment(AppStore.self) var store
    @State private var history: [SnapshotInfo] = []
    @State private var selectedSnapshot: SnapshotInfo?
    @State private var showRollbackAlert = false
    /// 用于临时保留待回滚的特定快照，避免 sheet 销毁导致目标丢失
    @State private var snapshotToRollback: SnapshotInfo?
    @Environment(\.dismiss) var dismiss
    @Environment(\.interfaceIdiom) private var idiom

    var body: some View {
        AppSheetContainer(title: L10n.Knowledge.Page.History.title, mode: .inspector()) {
            historyList
        }
    }

    @ViewBuilder
    private var historyList: some View {
        if idiom == .mac {
            historyListContent
                .appAdaptiveSheet(item: $selectedSnapshot, preset: .large) { snapshot in
                    SnapshotDetailView(snapshot: snapshot) {
                        prepareRollback(for: snapshot)
                    }
                }
        } else {
            historyListContent
                .navigationDestination(item: $selectedSnapshot) { snapshot in
                    SnapshotDetailView(snapshot: snapshot, presentation: .pushed) {
                        prepareRollback(for: snapshot)
                    }
                }
        }
    }

    private var historyListContent: some View {
        List {
            if history.isEmpty {
                Text(L10n.Knowledge.Page.History.none)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(history, id: \.id) { (snapshot: SnapshotInfo) in
                    Button(action: {
                        selectedSnapshot = snapshot
                    }) {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(snapshot.date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Localized.currentLocale)))
                                    .font(.subheadline.weight(.medium))
                                Text(L10n.Knowledge.Page.History.physical)
                                    .font(.caption2)
                                    .foregroundStyle(.appSecondary)
                            }
                            Spacer()
                            Image(systemName: DesignTokens.Icons.forward)
                                .font(.caption2)
                                .foregroundStyle(.appTertiary)
                        }
                        .padding(.vertical, DesignTokens.Spacing.tiny)
                    }
                    .foregroundStyle(.primary)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .onAppear {
            history = store.snapshotService.getHistory(for: page.id)
        }
        .alert(L10n.Knowledge.Page.confirmDelete, isPresented: $showRollbackAlert) {
            Button(L10n.Knowledge.Page.History.rollback, role: .destructive) {
                // 修正：使用选中的具体历史快照 snapshotToRollback 执行回滚，解决硬编码 history.first 导致其他快照失效的 bug
                if let snapshot = snapshotToRollback, store.snapshotService.rollback(to: snapshot) != nil {
                    dismiss()
                }
            }
            Button(L10n.Common.cancel, role: .cancel) { }
        } message: {
            Text(L10n.Knowledge.Page.History.rollback)
        }
    }

    private func prepareRollback(for snapshot: SnapshotInfo) {
        // 精准转移：在 selectedSnapshot 设空之前保留快照目标
        snapshotToRollback = snapshot
        selectedSnapshot = nil
        showRollbackAlert = true
    }
}

struct SnapshotDetailView: View {
    enum Presentation {
        /// 作为独立 Sheet 呈现，保留 AppSheetContainer 的取消/回滚语义
        case sheet
        /// 由历史 Sheet 内部推栈呈现，避免在已有模态度内再嵌套 Sheet
        case pushed
    }

    let snapshot: SnapshotInfo
    var presentation: Presentation = .sheet
    let onRollback: () -> Void
    @Environment(\.dismiss) var dismiss
    @Environment(ThemeManager.self) private var themeManager

    var body: some View {
        switch presentation {
        case .sheet:
            AppSheetContainer(
                title: L10n.Knowledge.Page.History.title,
                mode: .form(
                    primaryTitle: L10n.Knowledge.Page.History.rollback,
                    onPrimary: onRollback
                )
            ) {
                snapshotContent
            }
        case .pushed:
            snapshotContent
                // 推栈呈现无 AppSheetContainer 包裹，补回主题背景，避免落到系统默认黑底
                .background(themeManager.pageBackground().ignoresSafeArea())
                .navigationTitle(L10n.Knowledge.Page.History.title)
                .appNavigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.Knowledge.Page.History.rollback) {
                            onRollback()
                        }
                        .bold()
                    }
                }
        }
    }

    private var snapshotContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.standardPadding) {
                HStack {
                    Label(L10n.Knowledge.Page.History.version, systemImage: DesignTokens.Icons.clock)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.appAccent)
                    Spacer()
                    Text(snapshot.date.formatted(Date.FormatStyle(locale: Localized.currentLocale)))
                        .font(.caption2)
                        .foregroundStyle(.appSecondary)
                }

                Divider()

                if let content = try? String(contentsOf: snapshot.url, encoding: .utf8) {
                    Text(content)
                        .font(.body)
                }
            }
            .padding()
        }
    }
}
