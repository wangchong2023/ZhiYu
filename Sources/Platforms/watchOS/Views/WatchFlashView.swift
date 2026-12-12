//
//  WatchFlashView.swift
//  ZhiYuWatch
//
//  Created by Antigravity on 2026/08/02.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层 / watchOS 平台适配
//  核心职责：Apple Watch 每日洞察与闪念轮播视图（Watch Daily Insight & Flash View）
//

#if os(watchOS)
import SwiftUI
import UFPCore
import UFPDesignSystem

public struct WatchFlashView: View {
    @Inject private var watchSync: any WatchSyncProtocol // inject_exempt: ObservableObject 不适合 @Dependency

    @State private var selectedIndex: Int? = 0

    private var flashQuotes: [String] {
        let synced = watchSync.recentInsights.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if !synced.isEmpty {
            return synced
        }
        return [
            L10n.Widget.insightQuote1,
            L10n.Widget.insightQuote2,
            L10n.Widget.insightQuote3,
            L10n.Widget.llmWikiDescription
        ]
    }

    public init() {}

    public var body: some View {
        let quotes = flashQuotes
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(Array(quotes.enumerated()), id: \.offset) { index, quote in
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                        HStack {
                            Image(systemName: DesignTokens.Icons.sparkles)
                                .foregroundStyle(Color.appAccent)
                                .font(.caption)
                            Text(L10n.Widget.dailyInsight)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.appSecondary)
                            Spacer()
                            Text("\(index + 1)/\(quotes.count)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(Color.appSecondary)
                        }

                        ScrollView {
                            Text(quote)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color.appText)
                                .multilineTextAlignment(.leading)
                        }

                        Spacer()
                    }
                    .padding(DesignTokens.Spacing.small)
                    .containerRelativeFrame(.horizontal)
                    .id(index)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $selectedIndex)
        .navigationTitle(L10n.Widget.dailyInsight)
        .containerBackground(Color.theme.black.gradient, for: .tabView)
    }
}

#Preview(L10n.Widget.dailyInsight) {
    WatchFlashView()
}
#endif
