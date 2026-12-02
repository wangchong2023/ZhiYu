//
//  DesignTokens+Metrics.swift
//  UFPDesignSystem
//
//  Created by Antigravity on 2026/05/29.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[UFPDesignSystem]
//  核心职责：指标与仪表盘令牌（Metrics）— 仪表盘、快照测试、UI 组件尺寸。
//
import SwiftUI
import CoreGraphics

extension DesignTokens {

    // MARK: - 11. 指标与仪表盘 (Metrics)
    public enum Metrics {
        public static let heroValueSize: CGFloat = DesignTokens.Spacing.Metrics.heroValueSize
        public static let subValueSize: CGFloat = DesignTokens.Spacing.Metrics.subValueSize
        public static let chartHeight: CGFloat = DesignTokens.Spacing.Metrics.chartHeight
        public static let boxHeight: CGFloat = DesignTokens.Spacing.Metrics.boxHeight
        public static let indicatorSize: CGFloat = DesignTokens.Spacing.Metrics.indicatorSize
        public static let progressHeight: CGFloat = DesignTokens.Spacing.Metrics.progressHeight
        public static let ringSize: CGFloat = DesignTokens.Spacing.Metrics.ringSize
        public static let boxAspectRatio: CGFloat = DesignTokens.Spacing.Metrics.boxAspectRatio
        public static let dashboardValueSize: CGFloat = DesignTokens.Spacing.Metrics.dashboardValueSize
        public static let dashboardLabelSize: CGFloat = DesignTokens.Spacing.Metrics.dashboardLabelSize
        public static let dashboardRadius: CGFloat = DesignTokens.Spacing.Metrics.dashboardRadius
        public static let iconBoxSize: CGFloat = DesignTokens.Spacing.Metrics.iconBoxSize
        public static let smallIconBoxSize: CGFloat = DesignTokens.Spacing.Metrics.smallIconBoxSize
        public static let largeIconBoxSize: CGFloat = DesignTokens.Spacing.Metrics.largeIconBoxSize
        public static let titleFontSize: CGFloat = DesignTokens.Spacing.Metrics.titleFontSize
        public static let sourceCardWidth: CGFloat = DesignTokens.Spacing.Metrics.sourceCardWidth
        public static let sourceCardHeight: CGFloat = DesignTokens.Spacing.Metrics.sourceCardHeight
        public static let titleSmallFontSize: CGFloat = DesignTokens.Spacing.Metrics.titleSmallFontSize
        public static let maxBreadcrumbCount: Int = DesignTokens.Spacing.Metrics.maxBreadcrumbCount
        public static let maxCollabEditHistory: Int = DesignTokens.Spacing.Metrics.maxCollabEditHistory
        public static let maxCollabEditPreviewLength: Int = DesignTokens.Spacing.Metrics.maxCollabEditPreviewLength
        public static let maxTagCloudHeight: CGFloat = DesignTokens.Spacing.Metrics.maxTagCloudHeight
        public static let knowledgeGrowthDaysLimit: Int = DesignTokens.Spacing.Metrics.knowledgeGrowthDaysLimit
        public static let graphCoachMarkThreshold: Int = DesignTokens.Spacing.Metrics.graphCoachMarkThreshold
        public static let maxReportPageExportCount: Int = DesignTokens.Spacing.Metrics.maxReportPageExportCount
        public static let reportContentPreviewLength: Int = DesignTokens.Spacing.Metrics.reportContentPreviewLength
        public static let maxReportContentLineLimit: Int = DesignTokens.Spacing.Metrics.maxReportContentLineLimit
        public static let maxDashboardItems: Int = DesignTokens.Spacing.Metrics.maxDashboardItems
        public static let maxRecentItems: Int = DesignTokens.Spacing.Metrics.maxRecentItems
        public static let A4Width: CGFloat = DesignTokens.Spacing.Metrics.A4Width
        public static let A4Height: CGFloat = DesignTokens.Spacing.Metrics.A4Height
        public static let emptyStateVerticalPadding: CGFloat = DesignTokens.Spacing.Metrics.emptyStateVerticalPadding
        public static let emptyStateIconOpacity: CGFloat = DesignTokens.Spacing.Metrics.emptyStateIconOpacity
        public static let sectionSpacing: CGFloat = DesignTokens.Spacing.Metrics.sectionSpacing
        
        public static let lockOverlayScaleMultiplier: CGFloat = DesignTokens.Spacing.Metrics.lockOverlayScaleMultiplier
        public static let coachMarkScaleMultiplier: CGFloat = DesignTokens.Spacing.Metrics.coachMarkScaleMultiplier
        public static let splashQuoteShimmerOffset: CGFloat = DesignTokens.Spacing.Metrics.splashQuoteShimmerOffset
        
        public static let commandPaletteHeight: CGFloat = DesignTokens.Spacing.Metrics.commandPaletteHeight
        public static let coachMarkIconScale: CGFloat = DesignTokens.Spacing.Metrics.coachMarkIconScale
        public static let coachMarkActionHorizontalPadding: CGFloat = DesignTokens.Spacing.Metrics.coachMarkActionHorizontalPadding
        public static let coachMarkRadiusOffset: CGFloat = DesignTokens.Spacing.Metrics.coachMarkRadiusOffset
        public static let coachMarkShadowRadius: CGFloat = DesignTokens.Spacing.Metrics.coachMarkShadowRadius
        public static let coachMarkShadowY: CGFloat = DesignTokens.Spacing.Metrics.coachMarkShadowY
        
        public static let welcomeHeroDotWidth: CGFloat = DesignTokens.Spacing.Metrics.welcomeHeroDotWidth
        public static let welcomeHeroDotHeight: CGFloat = DesignTokens.Spacing.Metrics.welcomeHeroDotHeight
        public static let welcomeHeroCircleSize: CGFloat = DesignTokens.Spacing.Metrics.welcomeHeroCircleSize
        public static let welcomeHeroIconSize: CGFloat = DesignTokens.Spacing.Metrics.welcomeHeroIconSize
        public static let statCardMinWidth: CGFloat = DesignTokens.Spacing.Metrics.statCardMinWidth
        /// macOS/Catalyst 最小窗口宽度 (800px)
        public static let minWindowWidth: CGFloat = DesignTokens.Spacing.Metrics.minWindowWidth
        /// macOS/Catalyst 最小窗口高度 (600px)
        public static let minWindowHeight: CGFloat = DesignTokens.Spacing.Metrics.minWindowHeight
        /// Mac 主窗口默认宽度 (1200pt)
        public static let macMainWindowWidth: CGFloat = 1200
        /// Mac 主窗口默认高度 (800pt)
        public static let macMainWindowHeight: CGFloat = 800
        /// Mac 设置窗口默认宽度 (820pt)
        public static let macSettingsWindowWidth: CGFloat = 820
        /// Mac 设置窗口默认高度 (600pt)
        public static let macSettingsWindowHeight: CGFloat = 600
        /// Mac 个人信息窗口默认宽度 (560pt)
        public static let macProfileWindowWidth: CGFloat = 560
        /// Mac 个人信息窗口默认高度 (680pt)
        public static let macProfileWindowHeight: CGFloat = 680
        /// Mac 套餐管理窗口默认宽度 (720pt)
        public static let macPlanWindowWidth: CGFloat = 720
        /// Mac 套餐管理窗口默认高度 (680pt)
        public static let macPlanWindowHeight: CGFloat = 680
        /// Mac 插件中心窗口默认宽度 (760pt)
        public static let macPluginsWindowWidth: CGFloat = 760
        /// Mac 插件中心窗口默认高度 (620pt)
        public static let macPluginsWindowHeight: CGFloat = 620
        /// Mac 笔记本中心窗口默认宽度 (920pt)
        public static let macNotebookHubWindowWidth: CGFloat = 920
        /// Mac 笔记本中心窗口默认高度 (640pt)
        public static let macNotebookHubWindowHeight: CGFloat = 640
        /// Mac 主侧边栏默认宽度 (200pt)
        public static let macNavigationSidebarWidth: CGFloat = 200
        /// Mac 主侧边栏最小宽度 (170pt)，允许用户拖拽收窄
        public static let macNavigationSidebarMinWidth: CGFloat = 170
        /// Mac 主侧边栏最大宽度 (280pt)，允许用户拖拽展宽
        public static let macNavigationSidebarMaxWidth: CGFloat = 280
        /// Mac 知识库二级列表列宽度 (260pt)
        public static let macSidebarWidth: CGFloat = 260
        /// 笔记本名称最大长度限制 (24字符)
        public static let maxNotebookNameLength: Int = 24
        /// 耗时分析标签宽度 (60px)
        public static let timingLabelWidth: CGFloat = 60
    
        // MARK: - 语义化 UI 组件与布局 Token
        /// 分割线厚度 (1px)
        public static let dividerThickness: CGFloat = 1
        /// UI 测试专用按钮尺寸 (44px) — 满足 XCUITest 最小可点击区域
        public static let uiTestButtonSize: CGFloat = 44
        /// 按钮与图标操作框尺寸 (56px)
        public static let notebookActionIconSize: CGFloat = 56
        /// 笔记本卡片宽度 (140px)
        public static let notebookCardWidth: CGFloat = 140
        /// 笔记本卡片高度 (180px)
        public static let notebookCardHeight: CGFloat = 180
        /// 笔记本标记条宽度 (40px)
        public static let notebookBadgeWidth: CGFloat = 40
        /// 头像选择框尺寸 (96px)
        public static let avatarPickerSize: CGFloat = 96
        /// 颜色选项圈尺寸 (54px)
        public static let colorOptionSize: CGFloat = 54
        /// 图谱控制浮框宽度 (140px)
        public static let graphControlWidth: CGFloat = 140
        /// 搜索命令面板宽度 (500px)
        public static let commandPaletteWidth: CGFloat = 500
        /// 锁屏/安全校验弹窗宽度 (500px)
        public static let lockDialogWidth: CGFloat = 500
        /// 锁屏/安全校验弹窗高度 (400px)
        public static let lockDialogHeight: CGFloat = 400
        /// 骨架屏头像尺寸 (40px)
        public static let avatarSkeletonSize: CGFloat = 40
        /// 骨架屏文本高度 (14px)
        public static let textSkeletonHeight: CGFloat = 14
        /// 空状态插画高度 (100px)
        public static let emptyStateGraphicHeight: CGFloat = 100
        /// 背景装饰光晕尺寸 (300px / 500px)
        public static let backgroundDecorativeSize: CGFloat = 300
        public static let backgroundLargeDecorativeSize: CGFloat = 500
        /// 彩虹徽章小/大图标 (14px / 22px)
        public static let glowBadgeSmallIcon: CGFloat = 14
        public static let glowBadgeLargeIcon: CGFloat = 22
        public static let glowBadgeSize: CGFloat = 14
        public static let glowBadgeRingSize: CGFloat = 22
        
        /// 动画光晕与解密动效圈尺寸 (500px / 400px / 180px / 220px)
        public static let largeGlowSize: CGFloat = 500
        public static let mediumGlowSize: CGFloat = 400
        public static let ringSmallSize: CGFloat = 180
        public static let ringLargeSize: CGFloat = 220
        
        public static let settingsSidebarWidth: CGFloat = DesignTokens.Spacing.Metrics.settingsSidebarWidth
        public static let settingsIconFrameSize: CGFloat = DesignTokens.Spacing.Metrics.settingsIconFrameSize

        // MARK: - 登录页 (Auth) 布局尺寸 Token
        /// Mac 登录页品牌区宽度 (420pt)
        public static let authHeroWidth: CGFloat = 420
        /// Mac 登录页登录表单最大宽度 (420pt)
        public static let authFormWidth: CGFloat = 420
        /// Mac 全屏登录双栏舞台最大宽度 (1080pt)
        public static let macAuthStageMaxWidth: CGFloat = 1080
        /// Mac 全屏登录双栏舞台最大高度 (700pt)
        public static let macAuthStageMaxHeight: CGFloat = 700
        /// Mac 桌面单列阅读/表单最佳最大宽度 (860pt)
        public static let macReadableContentWidth: CGFloat = 860
        /// Mac 桌面宽幅工作台/网格最大宽度 (1120pt)
        public static let macWideContentWidth: CGFloat = 1120

        // MARK: - 快照测试设备与布局尺寸 Token
        /// iPhone 13/14/15 Pro 竖屏逻辑宽度 (375pt)
        public static let snapshotPhoneWidth: CGFloat = 375
        /// iPhone 13/14/15 Pro 竖屏逻辑高度 (812pt)
        public static let snapshotPhoneHeight: CGFloat = 812
        /// iPad 竖屏逻辑宽度 (768pt)
        public static let snapshotPadWidth: CGFloat = 768
        /// 侧边栏快照固定宽度 (300pt)
        public static let snapshotSidebarWidth: CGFloat = 300
        /// 详情视图快照固定宽度 (500pt)
        public static let snapshotDetailWidth: CGFloat = 500
        /// 长滚动视图快照高度 (1200pt)
        public static let snapshotScrollHeight: CGFloat = 1200
        /// 面包屑栏快照高度 (50pt)
        public static let snapshotBreadcrumbHeight: CGFloat = 50
        /// 小型组件快照尺寸 (100pt)
        public static let snapshotSmallComponentSize: CGFloat = 100
        /// 中型组件快照尺寸 (150pt)
        public static let snapshotMediumComponentSize: CGFloat = 150
        /// 图谱节点视口快照尺寸 (200pt)
        public static let snapshotGraphViewportSize: CGFloat = 200
        /// 图谱布局标准测试画布宽度 (800pt)
        public static let snapshotGraphCanvasWidth: CGFloat = 800
        /// 图谱布局标准测试画布高度 (600pt)
        public static let snapshotGraphCanvasHeight: CGFloat = 600
        /// iPad 横屏逻辑宽度 (1024pt)
        public static let snapshotPadLandscapeWidth: CGFloat = 1024
        /// 空图像占位尺寸 (10pt)，用于测试空画布安全转换
        public static let snapshotEmptyImageSize: CGFloat = 10
        /// 笔记本卡片快照宽度 (180pt)
        public static let snapshotNotebookCardWidth: CGFloat = 180
        /// 笔记本卡片快照高度 (220pt)
        public static let snapshotNotebookCardHeight: CGFloat = 220
        /// 笔记本列表行快照高度 (80pt)
        public static let snapshotNotebookRowHeight: CGFloat = 80

        // MARK: - 组件特定尺寸（组件私有、一次性视觉尺寸，无共享语义）
        /// 插件指标条高度 (72pt)
        public static let pluginMetricsBarHeight: CGFloat = 72
        /// PDF 页码输入框宽度 (50pt)
        public static let pdfPageRangeFieldWidth: CGFloat = 50
        /// PDF 预览最大高度 (150pt)
        public static let pdfPreviewMaxHeight: CGFloat = 150
        /// 流式气泡图标尺寸 (28.8pt)
        public static let chatStreamingBubbleIconSize: CGFloat = 28.8
        /// 错误态图标字号 (36pt)
        public static let synthesisErrorIconFontSize: CGFloat = 36
        /// 错误态卡片最小高度 (320pt)
        public static let synthesisErrorCardMinHeight: CGFloat = 320
        /// 语音笔记预览最小高度 (147.2pt)
        public static let voiceNotePreviewMinHeight: CGFloat = 147.2
        /// 语音笔记预览最大高度 (368pt)
        public static let voiceNotePreviewMaxHeight: CGFloat = 368
        /// 启动屏光晕高度 (368pt)
        public static let splashGlowHeight: CGFloat = 368
        /// 启动屏光晕偏移 (96pt)
        public static let splashGlowOffset: CGFloat = 96
        /// 表格列最大宽度 (180pt)
        public static let markdownTableMaxColWidth: CGFloat = 180
        /// 表格单元格高度 (36pt)
        public static let markdownTableCellHeight: CGFloat = 36
    }
}
