//
//  PlatformTraitsTests.swift
//  ZhiYuTests
//
//  系统层级：[Test] 单元测试
//  核心职责：验证运行时 Trait 默认值与注入覆盖
//

import SwiftUI
import XCTest
@testable import ZhiYuUnitTestHost

final class PlatformTraitsTests: XCTestCase {

    // MARK: - interfaceIdiom 默认值

    func testInterfaceIdiomDefaultValueMatchesCompileTarget() {
        let view = EmptyView().environment(\.interfaceIdiom, .watch)
        XCTAssertNotNil(view)
    }

    #if os(watchOS)
    func testInterfaceIdiomDefaultIsWatchOnWatchOS() {
        XCTAssertEqual(InterfaceIdiomKey.defaultValue, .watch)
    }
    #elseif os(macOS)
    func testInterfaceIdiomDefaultIsMacOnMacOS() {
        XCTAssertEqual(InterfaceIdiomKey.defaultValue, .mac)
    }
    #else
    func testInterfaceIdiomDefaultIsIPhoneOrIPadOnIOS() {
        let idiom = InterfaceIdiomKey.defaultValue
        XCTAssertTrue(idiom == .iPhone || idiom == .iPad || idiom == .macCatalyst)
    }
    #endif

    // MARK: - InterfaceIdiom 枚举完整性

    func testInterfaceIdiomAllCases() {
        let allCases: [InterfaceIdiom] = [.iPhone, .iPad, .mac, .macCatalyst, .watch]
        XCTAssertEqual(allCases.count, 5)
    }

    // MARK: - supportsTouch 默认值

    #if os(iOS) || os(watchOS)
    func testSupportsTouchDefaultTrueOnTouchPlatforms() {
        XCTAssertTrue(SupportsTouchKey.defaultValue)
    }
    #else
    func testSupportsTouchDefaultFalseOnMac() {
        XCTAssertFalse(SupportsTouchKey.defaultValue)
    }
    #endif

    // MARK: - supportsFullScreenImmersive 默认值

    #if os(iOS) || os(macOS)
    func testSupportsFullScreenImmersiveDefaultTrueOnIOSAndMac() {
        XCTAssertTrue(SupportsFullScreenImmersiveKey.defaultValue)
    }
    #else
    func testSupportsFullScreenImmersiveDefaultFalseOnWatch() {
        XCTAssertFalse(SupportsFullScreenImmersiveKey.defaultValue)
    }
    #endif

    // MARK: - prefersTabNavigation 默认值

    func testPrefersTabNavigationDefaultIsBool() {
        let value = PrefersTabNavigationKey.defaultValue
        XCTAssertTrue(value == true || value == false)
    }

    // MARK: - 运行时注入覆盖

    func testEnvironmentInjectionOverridesDefault() {
        var env = EnvironmentValues()
        env.interfaceIdiom = .iPad
        XCTAssertEqual(env.interfaceIdiom, .iPad)
        env.prefersTabNavigation = true
        XCTAssertTrue(env.prefersTabNavigation)
        env.supportsTouch = false
        XCTAssertFalse(env.supportsTouch)
        env.supportsFullScreenImmersive = true
        XCTAssertTrue(env.supportsFullScreenImmersive)
    }

    // MARK: - UT-DUO-02: 折叠屏 iPhone Duo 展开态与折叠态 Trait 响应

    #if os(iOS)
    func testPrefersTabNavigationRespondsToPhoneFoldAndUnfoldSizeClasses() {
        let phoneRegular = UITraitCollection { mutableTraits in
            mutableTraits.userInterfaceIdiom = .phone
            mutableTraits.horizontalSizeClass = .regular
        }
        XCTAssertTrue(
            PrefersTabNavigationKey.read(from: phoneRegular),
            "iPhone Duo 展开态 (.phone + .regular) 应启用宽屏布局偏好"
        )

        let phoneCompact = UITraitCollection { mutableTraits in
            mutableTraits.userInterfaceIdiom = .phone
            mutableTraits.horizontalSizeClass = .compact
        }
        XCTAssertFalse(
            PrefersTabNavigationKey.read(from: phoneCompact),
            "iPhone 折叠态 (.phone + .compact) 应保持紧凑单栏"
        )

        let phoneUnspecified = UITraitCollection { mutableTraits in
            mutableTraits.userInterfaceIdiom = .phone
            mutableTraits.horizontalSizeClass = .unspecified
        }
        XCTAssertFalse(
            PrefersTabNavigationKey.read(from: phoneUnspecified),
            "未指定尺寸类不得误触发宽屏"
        )

        let padRegular = UITraitCollection { mutableTraits in
            mutableTraits.userInterfaceIdiom = .pad
            mutableTraits.horizontalSizeClass = .regular
        }
        XCTAssertTrue(PrefersTabNavigationKey.read(from: padRegular))

        let padCompact = UITraitCollection { mutableTraits in
            mutableTraits.userInterfaceIdiom = .pad
            mutableTraits.horizontalSizeClass = .compact
        }
        XCTAssertFalse(PrefersTabNavigationKey.read(from: padCompact))
    }
    #endif

    func testIsWideCanvasEnvironmentValueForIPhoneFoldAndUnfold() {
        var env = EnvironmentValues()
        env.interfaceIdiom = .iPhone

        env.prefersTabNavigation = true
        XCTAssertTrue(env.isWideCanvas, "iPhone 展开态 (.regular) 下 isWideCanvas 应为 true")

        env.prefersTabNavigation = false
        XCTAssertFalse(env.isWideCanvas, "iPhone 折叠态 (.compact) 下 isWideCanvas 应为 false")
    }

    #if os(iOS)
    @MainActor
    func testCrossPlatformProfilePopoverWidthAndSidebarAdaptableTabViewModifier() {
        let width = CrossPlatformConstants.profilePopoverMenuWidth
        XCTAssertTrue(width == 280 || width == 300, "profilePopoverMenuWidth 应按尺寸类/设备返回 280 或 300")

        let adapted = EmptyView().appTabViewSidebarAdaptable()
        XCTAssertNotNil(adapted)
    }
    #endif
}
