//
//  WatchDictationView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 平台适配层
//  核心职责：构建 WatchDictation 界面的 UI 视图层组件。
//
import SwiftUI
import UFPCore
import UFPDesignSystem

// MARK: - 手表端语音采集
/// Apple Watch 语音笔记采集视图
/// 负责在手表端通过系统语音输入获取文本，并通过 WatchConnectivity 实时同步至主应用
struct WatchDictationView: View {
    @Environment(\.dismiss) private var dismiss
    @Inject private var watchSync: any WatchSyncProtocol // inject_exempt: ObservableObject 不适合 @Dependency
    @State private var text = ""
    @State private var showSyncedBanner = false

    var body: some View {
        NavigationStack {
            VStack(spacing: DesignTokens.Spacing.small) {
                TextField(L10n.Watch.dictateHint, text: $text)
                    .padding(.horizontal, DesignTokens.Spacing.small)

                if showSyncedBanner {
                    Label(L10n.Widget.syncedToiOS, systemImage: DesignTokens.Icons.checkCircle)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.theme.green)
                        .transition(.opacity)
                }

                if watchSync.pendingSyncCount > 0 {
                    Text("\(watchSync.pendingSyncCount)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Spacer()

                HStack(spacing: DesignTokens.Spacing.small) {
                    if !text.isEmpty {
                        Button(L10n.Common.cancel) {
                            text = ""
                            dismiss()
                        }
                        .tint(Color.theme.red)
                    }

                    Button(L10n.Common.save) {
                        saveAndSync()
                    }
                    .tint(Color.appAccent)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(.horizontal, DesignTokens.Spacing.tiny)
            .navigationTitle(L10n.Watch.capture)
            .containerBackground(Color.theme.black.gradient, for: .tabView)
        }
    }

    /// 保存听写内容并同步至 iPhone
    private func saveAndSync() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        // 🛡️ 平台适配层解耦：手表端只充当采集端，通过 watchSync 管道将内容推送给配对的 iPhone 宿主
        // iPhone 宿主接收后会自动创建并持久化页面，从而避免在手表端加载整个 AppStore 及数据库
        watchSync.sendContent(trimmed)
        WKInterfaceDevice.current().play(.success)

        withAnimation(.easeInOut(duration: DesignTokens.Animation.fastDuration)) {
            text = ""
            showSyncedBanner = true
        }
    }
}
