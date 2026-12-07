//
//  PageBackground.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 共享标准层
//  核心职责：可复用 UI 组件库：编辑器、卡片、加载态、空状态等通用视图。
//
import SwiftUI
import UFPDesignSystem

// MARK: @PR-03: 工业级页面背景系统，优化了渐变渲染性能
// MARK: @PR-04: AI 思考指示器背景

/// 动态网格背景渲染器
public struct MeshGradientView: View {
    @Environment(\.interfaceIdiom) private var interfaceIdiom

    /// 背景主色调，默认跟随全局主题强调色
    public let accentColor: Color

    public init(accentColor: Color = .appAccent) {
        self.accentColor = accentColor
    }
    
    public var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack {
                Color.appBackground
                
                if size.width > 1 && size.height > 1 {
                    if #available(iOS 18.0, macOS 15.0, *), interfaceIdiom != .watch {
                        MeshGradient(
                            width: 3,
                            height: 3,
                            points: [
                                [0, 0], [0.5, 0], [1, 0],
                                [0, 0.5], [0.5, 0.5], [1, 0.5],
                                [0, 1], [0.5, 1], [1, 1]
                            ],
                            colors: [
                                .appBackground, .appBackground, .appBackground,
                                accentColor.opacity(DesignTokens.Opacity.medium),
                                accentColor.opacity(DesignTokens.Opacity.glass),
                                accentColor.opacity(DesignTokens.Opacity.light),
                                .appBackground, .appBackground, .appBackground
                            ],
                            smoothsColors: true
                        )
                    } else {
                        legacyCanvasBackground(size: size)
                    }
                }
            }
            .ignoresSafeArea()
        }
    }
    
    @ViewBuilder
    private func legacyCanvasBackground(size: CGSize) -> some View {
        canvasGridBackground(size: size)
    }

    @ViewBuilder
    private func canvasGridBackground(size _: CGSize) -> some View {
        Canvas { context, size in
            let gridPadding: CGFloat = 40
            let rows = Int(size.height / gridPadding)
            let cols = Int(size.width / gridPadding)
            
            for row in 0...rows {
                let y = CGFloat(row) * gridPadding
                context.stroke(Path { p in
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addLine(to: CGPoint(x: size.width, y: y))
                }, with: .color(accentColor.opacity(DesignTokens.Opacity.ghost)), lineWidth: 0.5)
            }
            
            for col in 0...cols {
                let x = CGFloat(col) * gridPadding
                context.stroke(Path { p in
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x, y: size.height))
                }, with: .color(accentColor.opacity(DesignTokens.Opacity.ghost)), lineWidth: 0.5)
            }
        }
    }
}

/// 氛围光渐变背景
public struct AmbientGlowView: View {
    public let color: Color
    
    public init(color: Color) {
        self.color = color
    }
    
    public var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            if size.width > 1 && size.height > 1 {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [color.opacity(DesignTokens.Opacity.medium), .clear],
                            center: .center,
                            startRadius: 0,
                            endRadius: 300
                        )
                    )
                    .frame(width: DesignTokens.Metrics.backgroundLargeDecorativeSize, height: DesignTokens.Metrics.backgroundLargeDecorativeSize)
                    .blur(radius: 80)
                    .position(x: size.width / 2, y: size.height / 2)
            }
        }
    }
}

/// 统一的工业级页面背景
public struct PageBackgroundView: View {
    @Environment(\.interfaceIdiom) private var interfaceIdiom
    public let accentColor: Color
    
    public init(accentColor: Color) {
        self.accentColor = accentColor
    }
    
    public var body: some View {
        Group {
            if interfaceIdiom == .mac {
                // macOS 桌面端使用沉静石墨中性画布，避免大屏径向光晕产生色带与视觉疲劳
                Color.appBackground
                    .ignoresSafeArea()
            } else {
                ZStack {
                    MeshGradientView(accentColor: accentColor)
                    VStack {
                        AmbientGlowView(color: accentColor)
                            .frame(height: DesignTokens.Metrics.backgroundDecorativeSize)
                            .offset(y: -150)
                        Spacer()
                    }
                }
                .ignoresSafeArea()
                .background(Color.appBackground)
                // 注意：MeshGradient 本身已由 Metal 直接渲染；外层叠加 .drawingGroup() 在折叠屏/iOS 27 动态尺寸切换下会导致离屏纹理黑块
            }
        }
        .allowsHitTesting(false)
    }
}
