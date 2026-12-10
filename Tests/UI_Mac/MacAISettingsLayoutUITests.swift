//
//  MacAISettingsLayoutUITests.swift
//  ZhiYuMacUITests
//
//  系统层级：[Tests] macOS UI 自动化场景测试
//  核心职责：守护在线大模型设置页的卡片对齐回归——「服务状态」卡片必须与
//           「模型提供商配置」卡片同宽，不得退化为内容宽度。
//

import XCTest

/// macOS AI 设置布局回归测试
@MainActor
final class MacAISettingsLayoutUITests: MacBaseUITestCase {

    /// 「服务状态」与「模型提供商配置」两张卡片应保持同宽对齐
    func testOnlineProviderCardsShareWidth() {
        guard waitForMainWindow() else {
            XCTFail("前置：主界面应出现")
            return
        }

        app.buttons["userProfileMenuButton"].click()
        let aiSettingsEntry = app.buttons["aiSettingsMenuButton"]
        XCTAssertTrue(aiSettingsEntry.waitForExistence(timeout: 10), "用户资料菜单应包含 AI 设置入口")
        aiSettingsEntry.click()

        let segmented = app.segmentedControls.firstMatch
        XCTAssertTrue(segmented.waitForExistence(timeout: 15), "AI 设置页应渲染顶部模式选择器")
        XCTAssertGreaterThanOrEqual(segmented.buttons.count, 2, "AI 设置页至少应包含在线大模型模式")
        segmented.buttons.element(boundBy: 1).click()

        let serviceCard = app.descendants(matching: .any)["llm-service-status-card"]
        let providerCard = app.descendants(matching: .any)["llm-provider-config-card"]
        XCTAssertTrue(serviceCard.waitForExistence(timeout: 10), "在线大模型页应渲染服务状态卡片")
        XCTAssertTrue(providerCard.waitForExistence(timeout: 10), "在线大模型页应渲染提供商配置卡片")
        XCTAssertEqual(
            serviceCard.frame.width,
            providerCard.frame.width,
            accuracy: 1,
            "服务状态卡片背景应与提供商配置卡片同宽，避免出现半截背景"
        )
    }
}
