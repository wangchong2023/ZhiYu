//
//  AdaptiveSplitPane.swift
//  ZhiYu
//
//  系统层级：[Shared] 共享标准层
//  核心职责：跨端宽画布双栏分屏容器，macOS 支持拖拽分隔条调宽并持久化栏宽，iPadOS 降级为触控友好的固定比例分栏。
//

import SwiftUI
import UFPDesignSystem

/// 分栏宽度持久化与安全钳制计算器（纯函数，支持单元测试验证极值边界）
public enum SplitPaneWidthStore {
    /// 将输入宽度安全钳制在 `[minWidth, maxWidth]` 区间
    public static func clamped(_ width: CGFloat, min minWidth: CGFloat, max maxWidth: CGFloat) -> CGFloat {
        let lower = Swift.min(minWidth, maxWidth)
        let upper = Swift.max(minWidth, maxWidth)
        return Swift.min(Swift.max(width, lower), upper)
    }

    /// 从指定 UserDefaults 读取并钳制持久化的左栏宽度
    public static func load(
        forKey key: String,
        defaultWidth: CGFloat,
        min minWidth: CGFloat,
        max maxWidth: CGFloat,
        defaults: UserDefaults = .standard
    ) -> CGFloat {
        let stored = defaults.object(forKey: key) as? Double
        let candidate = stored.map { CGFloat($0) } ?? defaultWidth
        return clamped(candidate, min: minWidth, max: maxWidth)
    }

    /// 持久化左栏宽度至 UserDefaults
    public static func save(
        _ width: CGFloat,
        forKey key: String,
        min minWidth: CGFloat,
        max maxWidth: CGFloat,
        defaults: UserDefaults = .standard
    ) {
        let safeWidth = clamped(width, min: minWidth, max: maxWidth)
        defaults.set(Double(safeWidth), forKey: key)
    }
}

/// 跨端宽画布双栏容器：macOS 支持拖拽分隔条并持久化栏宽；iPadOS 采用触控友好固定比例分栏
public struct AdaptiveSplitPane<Leading: View, Trailing: View>: View {
    @Environment(\.interfaceIdiom) private var idiom

    private let persistenceKey: String
    private let minLeadingWidth: CGFloat
    private let defaultLeadingWidth: CGFloat
    private let maxLeadingWidth: CGFloat
    private let leading: () -> Leading
    private let trailing: () -> Trailing

    @State private var leadingWidth: CGFloat
    @State private var dragStartWidth: CGFloat?
    @State private var isHoveringDivider = false

    public init(
        persistenceKey: String,
        minLeadingWidth: CGFloat,
        defaultLeadingWidth: CGFloat,
        maxLeadingWidth: CGFloat,
        @ViewBuilder leading: @escaping () -> Leading,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.persistenceKey = persistenceKey
        self.minLeadingWidth = minLeadingWidth
        self.defaultLeadingWidth = defaultLeadingWidth
        self.maxLeadingWidth = maxLeadingWidth
        self.leading = leading
        self.trailing = trailing
        self._leadingWidth = State(
            initialValue: SplitPaneWidthStore.load(
                forKey: persistenceKey,
                defaultWidth: defaultLeadingWidth,
                min: minLeadingWidth,
                max: maxLeadingWidth
            )
        )
    }

    public var body: some View {
        HStack(alignment: .top, spacing: .zero) {
            leading()
                .frame(width: leadingWidth)
                .frame(maxHeight: .infinity)

            if idiom == .mac || idiom == .macCatalyst {
                draggableDivider
            } else {
                Divider()
            }

            trailing()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var draggableDivider: some View {
        ZStack {
            Color.clear
            Rectangle()
                .fill(isHoveringDivider ? Color.appAccent : Color.appBorder)
                .frame(width: isHoveringDivider ? DesignTokens.Spacing.borderWidth : DesignTokens.SystemStroke.hairline)
        }
        .frame(width: DesignTokens.Spacing.small)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onHoverIfAvailable { hovering in
            withAnimation(.easeInOut(duration: DesignTokens.Animation.fastDuration)) {
                isHoveringDivider = hovering
            }
        }
        .appHorizontalResizeCursor(isHoveringDivider)
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    let base = dragStartWidth ?? leadingWidth
                    if dragStartWidth == nil {
                        dragStartWidth = leadingWidth
                    }
                    leadingWidth = SplitPaneWidthStore.clamped(
                        base + value.translation.width,
                        min: minLeadingWidth,
                        max: maxLeadingWidth
                    )
                }
                .onEnded { _ in
                    dragStartWidth = nil
                    SplitPaneWidthStore.save(
                        leadingWidth,
                        forKey: persistenceKey,
                        min: minLeadingWidth,
                        max: maxLeadingWidth
                    )
                }
        )
    }
}
