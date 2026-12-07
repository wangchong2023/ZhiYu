//
//  SettingsAndMarketplaceSnapshots.swift
//  ZhiYuTests
//
//  Created by Antigravity on 2026/08/31.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Snapshot] 快照测试层
//  核心职责：系统设置 (SettingsView) 与 AI 模型配置面板 (AISettingsView) 的视觉快照与渲染回归。
//

import XCTest
import SwiftUI
import SnapshotTesting
import UFPCore
@testable import ZhiYuUnitTestHost

@MainActor
final class SettingsAndMarketplaceSnapshots: XCTestCase {

    private nonisolated static var recordMode: SnapshotTestingConfiguration.Record {
        ProcessInfo.processInfo.environment["RECORD_SNAPSHOTS"] == "1" ? .all : .missing
    }

    override func invokeTest() {
        withSnapshotTesting(record: Self.recordMode) {
            super.invokeTest()
        }
    }

    override func setUp() async throws {
        try await super.setUp()
        resetPersistentTestState()
        setupFullMockEnvironment()
        Localized.languageMode = .chinese
    }

    override func tearDown() async throws {
        DatabaseManager.shared.reset()
        ServiceContainer.shared.reset()
        try await super.tearDown()
    }

    // MARK: - 1. 系统主设置列表快照

    func testSettingsView_MainSectionList_RendersAllOptions() {
        let view = NavigationStack {
            SettingsView()
        }
        .snapshotEnvironment()

        assertSnapshot(of: view, as: .image(precision: SnapshotConfig.defaultPrecision, layout: .device(config: .iPhone13Pro)))
    }

    // MARK: - 2. AI 大模型设置分段选项卡快照

    func testAISettingsView_SegmentedTabs_RendersSmartRouting() {
        let view = NavigationStack {
            AISettingsView()
        }
        .snapshotEnvironment()

        assertSnapshot(of: view, as: .image(precision: SnapshotConfig.defaultPrecision, layout: .device(config: .iPhone13Pro)))
    }

    // MARK: - 3. 插件中心沉浸式导航栏快照

    func testPluginCenterView_ImmersiveNavigationBar() {
        let view = NavigationStack {
            PluginCenterView()
        }
        .snapshotEnvironment()

        assertSnapshot(of: view, as: .image(precision: SnapshotConfig.defaultPrecision, layout: .device(config: .iPhone13Pro)))
    }
}
