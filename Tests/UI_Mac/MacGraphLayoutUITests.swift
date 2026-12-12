//
//  MacGraphLayoutUITests.swift
//  ZhiYuMacUITests
//
//  系统层级：[Tests] macOS UI 自动化场景测试
//  核心职责：守护知识图谱工作区的布局回归——洞察侧栏可折叠、缩放工具栏内嵌画布
//           且不得越出工作区或压到侧栏。
//

import XCTest

/// macOS 知识图谱布局回归测试
@MainActor
final class MacGraphLayoutUITests: MacBaseUITestCase {

    /// 洞察侧栏应可通过工具栏按钮反复开合，且缩放工具栏始终留在画布区域内
    func testGraphInspectorToggleAndZoomToolbarContainment() {
        guard waitForMainWindow() else {
            XCTFail("前置：主界面应出现")
            return
        }

        let graphEntry = app.descendants(matching: .any)["SidebarTab_graph"]
        XCTAssertTrue(graphEntry.waitForExistence(timeout: 10), "侧边栏应包含知识图谱入口")
        graphEntry.click()

        let insightsToggle = app.buttons["graph-insights-toggle"]
        XCTAssertTrue(insightsToggle.waitForExistence(timeout: 10), "macOS 图谱工具栏应提供洞察侧栏折叠按钮")

        let zoomIn = app.buttons["zoom-in"]
        XCTAssertTrue(zoomIn.waitForExistence(timeout: 20), "图谱画布应渲染缩放工具栏")
        let window = app.windows.firstMatch
        XCTAssertLessThanOrEqual(zoomIn.frame.maxX, window.frame.maxX, "缩放工具栏不得越出窗口右边界")
        XCTAssertLessThanOrEqual(zoomIn.frame.maxY, window.frame.maxY, "缩放工具栏不得越出窗口下边界")

        insightsToggle.click()
        let panel = app.descendants(matching: .any)["graph-insights-panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 10), "点击折叠按钮后洞察侧栏应展开")
        XCTAssertLessThanOrEqual(
            zoomIn.frame.maxX,
            panel.frame.minX + 1,
            "缩放工具栏必须留在画布内，不得压到洞察侧栏"
        )

        insightsToggle.click()
        let panelGone = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: panel
        )
        XCTAssertEqual(XCTWaiter().wait(for: [panelGone], timeout: 10), .completed, "再次点击折叠按钮后洞察侧栏应收起")
    }
}
