//
//  System.swift
//  UFPDesignSystem
//
//  系统层级：[UFPDesignSystem]
//  核心职责：Layer 2 语义映射层 — 将 Reference 原子值映射为语义名，按用途分类。
//           视图代码主要引用此层。禁止引用 Component 层。
//

import SwiftUI

extension DesignTokens {
    // MARK: - SystemSpacing（语义间距）
    public enum SystemSpacing {
        public static let none: CGFloat = Reference.Spacing.zero
        public static let hairline: CGFloat = Reference.Spacing.half
        public static let divider: CGFloat = Reference.Spacing.one
        public static let atomic: CGFloat = Reference.Spacing.two
        public static let tight: CGFloat = Reference.Spacing.three
        public static let tiny: CGFloat = Reference.Spacing.four
        public static let extraSmall: CGFloat = Reference.Spacing.five
        public static let small: CGFloat = Reference.Spacing.six
        public static let element: CGFloat = Reference.Spacing.eight
        public static let elementLarge: CGFloat = Reference.Spacing.ten
        public static let medium: CGFloat = Reference.Spacing.twelve
        public static let contentMedium: CGFloat = Reference.Spacing.fourteen
        public static let content: CGFloat = Reference.Spacing.sixteen
        public static let sectionCompact: CGFloat = Reference.Spacing.twentyEight
    }

    // MARK: - SystemOpacity（语义透明度）
    public enum SystemOpacity {
        // 交互状态
        public static let hidden: Double = Reference.Opacity.zero
        public static let ghost: Double = Reference.Opacity.five
        public static let faint: Double = Reference.Opacity.ten
        public static let glass: Double = Reference.Opacity.fifteen
        public static let glassStrong: Double = Reference.Opacity.thirty
        public static let overlay: Double = Reference.Opacity.sixty
        public static let disabled: Double = Reference.Opacity.forty
        public static let active: Double = Reference.Opacity.full

        // 文本层级
        public static let textSecondary: Double = Reference.Opacity.eighty
        public static let textTertiary: Double = Reference.Opacity.seventy

        // 增强状态
        public static let soft: Double = Reference.Opacity.fifty
        public static let strong: Double = Reference.Opacity.ninety
    }

    // MARK: - SystemRadius（语义圆角）
    public enum SystemRadius {
        public static let none: CGFloat = Reference.Radius.zero
        /// 图表柱体等微圆角（1pt），去魔鬼化治理新增（审计 P2-10）
        public static let barCorner: CGFloat = Reference.Radius.one
        public static let micro: CGFloat = Reference.Radius.two
        public static let chip: CGFloat = Reference.Radius.four
        /// 环形图扇区圆角（6pt），去魔鬼化治理新增（审计 P2-10）
        public static let sector: CGFloat = Reference.Radius.six
        public static let small: CGFloat = Reference.Radius.eight
        public static let card: CGFloat = Reference.Radius.twelve
        public static let large: CGFloat = Reference.Radius.sixteen
        public static let section: CGFloat = Reference.Radius.twenty
        public static let capsule: CGFloat = Reference.Radius.full
    }

    // MARK: - SystemStroke（语义描边）
    public enum SystemStroke {
        public static let none: CGFloat = Reference.Stroke.zero
        public static let hairline: CGFloat = Reference.Stroke.half
        public static let border: CGFloat = Reference.Stroke.thin
        public static let divider: CGFloat = Reference.Stroke.one
        public static let emphasis: CGFloat = Reference.Stroke.oneHalf
        public static let selected: CGFloat = Reference.Stroke.two
        public static let heavy: CGFloat = Reference.Stroke.four
    }

    // MARK: - SystemFontSize（语义字号）
    public enum SystemFontSize {
        public static let nano: CGFloat = Reference.FontSize.nano
        public static let micro: CGFloat = Reference.FontSize.micro
        public static let microLarge: CGFloat = Reference.FontSize.microLarge
        public static let caption: CGFloat = Reference.FontSize.caption
        public static let footnote: CGFloat = Reference.FontSize.footnote
        public static let subheadline: CGFloat = Reference.FontSize.subheadline
        public static let body: CGFloat = Reference.FontSize.body
        public static let headline: CGFloat = Reference.FontSize.headline
        public static let title3: CGFloat = Reference.FontSize.title3
        public static let title2: CGFloat = Reference.FontSize.title2
        public static let title: CGFloat = Reference.FontSize.title
        public static let largeTitle: CGFloat = Reference.FontSize.largeTitle
        public static let display: CGFloat = Reference.FontSize.display
        public static let hero: CGFloat = Reference.FontSize.hero
        public static let mega: CGFloat = Reference.FontSize.mega
    }

    // MARK: - SystemShadow（语义阴影）
    public enum SystemShadow {
        public static let radiusSmall: CGFloat = Reference.Spacing.four
        public static let radiusMedium: CGFloat = Reference.Spacing.eight
        public static let offsetSmall: CGFloat = Reference.Spacing.four
    }

    // MARK: - SystemLineLimit（语义行数限制）
    public enum SystemLineLimit {
        public static let single: Int = 1
        public static let brief: Int = 2
        public static let standard: Int = 3
    }
}
