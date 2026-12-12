//
//  iOSAppEnvironment.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 应用层
//  核心职责：平台环境适配实现，桥接 AppEnvironmentProtocol 与具体平台 API。
//
#if os(iOS)
import UIKit
import SwiftUI

/// iOS/iPadOS 环境能力实现
final class iOSAppEnvironment: AppEnvironmentProtocol {
    
    /// 优先从当前活跃 UIWindowScene 读取运行时水平尺寸类，兼容折叠屏（iPhone Duo）展开态与 iPad 分屏动态切换
    var screenClass: ScreenClass {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        if let scene = activeScene {
            return scene.traitCollection.horizontalSizeClass == .regular ? .expansive : .compact
        }
        return UIDevice.current.userInterfaceIdiom == .pad ? .expansive : .compact
    }
    
    var interactionStyle: InteractionStyle {
        // 虽然 iPad 支持指针，但主导仍为触控
        return .touch
    }
    
    var deviceName: String {
        UIDevice.current.name
    }
    
    var supportsPencil: Bool {
        return UIDevice.current.userInterfaceIdiom == .pad
    }
    
    var hasCamera: Bool {
        // 简单判断，实际可深入使用 AVFoundation
        return true 
    }
    
    var isMobile: Bool {
        return UIDevice.current.userInterfaceIdiom == .phone
    }
    
    var platformName: String {
        if UIDevice.current.userInterfaceIdiom == .pad {
            return "iPadOS"
        }
        return "iOS"
    }
    
    var isCloudSyncSupported: Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        return true
        #endif
    }
}
#endif
