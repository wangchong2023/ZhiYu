//
//  WatchWidgets.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 平台适配层
//  核心职责：watchOS 平台实现：语音听写、健康数据同步、紧凑 UI。
//
import WidgetKit
import SwiftUI
import AppIntents
import UFPDesignSystem

// MARK: - 手表端小组件
/// 手表端专用捕获意图（与 ShortcutManager.CaptureIntent 分离，避免元数据冲突）
struct WatchCaptureIntent: AppIntent {
    static let title: LocalizedStringResource = .init("watch.capture", table: "Platform")
    static let description = IntentDescription(.init("watch.widget.desc", table: "Watch"))
    static let persistentIdentifier: String = "com.zhiyu.watch.captureIntent"
    
    /// 执行
    /// - Returns: 返回值
    func perform() async throws -> some IntentResult {
        // 点击表盘时由系统拉起 App 并进入采集界面
        return .result()
    }
}

/// 智宇表盘组件
struct WatchCaptureWidget: Widget {
    let kind: String = "WatchCaptureWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            WatchWidgetView(entry: entry)
        }
        .configurationDisplayName(L10n.Watch.widgetCapture)
        .description(L10n.Watch.widgetDescription)
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline, .accessoryRectangular])
    }
}

struct Provider: TimelineProvider {
    /// 供系统调用的占位 entry 接口
    func placeholder(in context: Context) -> SimpleEntry {
        makePlaceholder()
    }

    /// 供系统调用的快照数据接口
    func getSnapshot(in context: Context, completion: @escaping (SimpleEntry) -> Void) {
        makeSnapshot(completion: completion)
    }

    /// 供系统调用的时间线数据接口
    func getTimeline(in context: Context, completion: @escaping (Timeline<SimpleEntry>) -> Void) {
        makeTimeline(completion: completion)
    }
    
    // MARK: - 单元测试可达逻辑
    
    private static let appGroupSuite = "group.top.izhiyu.app"
    private static let todayCaptureKey = "watch_today_capture_count"
    private static let recentInsightsKey = "watch_recent_insights"

    /// 从共享 App Group 读取手表同步快照（无真实数据时回退为 0 与默认引导）
    func loadLiveEntry() -> SimpleEntry {
        let defaults = UserDefaults(suiteName: Self.appGroupSuite)
        let count = defaults?.integer(forKey: Self.todayCaptureKey) ?? 0
        let firstInsight = defaults?.stringArray(forKey: Self.recentInsightsKey)?.first(where: { !$0.isEmpty })
        return SimpleEntry(
            date: Date(),
            synthesisCount: count,
            flashQuote: firstInsight ?? L10n.Widget.llmWikiChunking
        )
    }

    /// 单元测试可直接调用的占位数据生成逻辑
    func makePlaceholder() -> SimpleEntry {
        SimpleEntry(date: Date(), synthesisCount: 0, flashQuote: L10n.Widget.llmWikiChunking)
    }
    
    /// 单元测试可直接调用的快照数据生成逻辑
    func makeSnapshot(completion: @escaping (SimpleEntry) -> Void) {
        completion(loadLiveEntry())
    }
    
    /// 单元测试可直接调用的时间线生成逻辑
    func makeTimeline(completion: @escaping (Timeline<SimpleEntry>) -> Void) {
        let timeline = Timeline(entries: [loadLiveEntry()], policy: .atEnd)
        completion(timeline)
    }
}

struct SimpleEntry: TimelineEntry {
    let date: Date
    var synthesisCount: Int = 8
    var flashQuote: String = L10n.Widget.llmWikiChunking
}

struct WatchWidgetView: View {
    var entry: Provider.Entry
    @Environment(\.widgetFamily) var family

    var body: some View {
        Button(intent: WatchCaptureIntent()) {
            switch family {
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: DesignTokens.SystemSpacing.atomic) {
                    HStack {
                        Image(systemName: DesignTokens.Icons.sparkles)
                            .foregroundStyle(Color.appAccent)
                        Text(L10n.Widget.dailyInsight)
                            .font(.caption2.weight(.semibold))
                        Spacer()
                        Label("\(entry.synthesisCount)", systemImage: DesignTokens.Icons.boltFill)
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Color.appAccent)
                    }
                    Text(entry.flashQuote)
                        .font(.caption2)
                        .lineLimit(2)
                }
            case .accessoryInline:
                HStack(spacing: DesignTokens.SystemSpacing.tiny) {
                    Image(systemName: DesignTokens.Icons.boltFill)
                        .foregroundStyle(Color.appAccent)
                    Text("\(entry.synthesisCount) \(L10n.Widget.knowledgeCompile) · \(entry.flashQuote)")
                }
            case .accessoryCorner:
                VStack {
                    Image(systemName: DesignTokens.Icons.micFill)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.appAccent)
                    Text("\(entry.synthesisCount)")
                        .font(.caption2.weight(.bold))
                }
            default:
                ZStack {
                    Circle()
                        .fill(Color.appAccent.gradient)
                    VStack(spacing: 0) {
                        Image(systemName: DesignTokens.Icons.micFill)
                            .font(.system(size: 14, weight: .bold)) // Dynamic Type
                            .foregroundStyle(Color.theme.white)
                        Text("\(entry.synthesisCount)")
                            .font(.system(size: 9, weight: .bold)) // Dynamic Type
                            .foregroundStyle(Color.theme.white)
                    }
                }
            }
        }
        .containerBackground(Color.appAccent.gradient, for: .widget)
    }
}
