#!/usr/bin/env python3
# -*- coding: utf-8 -*-
#
#  audit-foldable-layout.py
#  ZhiYu
#
#  Created by Antigravity on 2026/12/07.
#  Copyright © 2026 WangChong. All rights reserved.
#
#  系统层级：[Tools/ios] 守卫网关
#  核心职责：iPhone Duo 折叠屏与多栏自适应布局 CI 静态门禁，拦截页面背景漏配安全区、
#           子页面导航栏未隐藏背景、PlatformTraits 静态锁死 iPhone、分栏缺少比例保护、
#           宽画布阅读列左偏/背景割裂、桌面主 CTA 换行、图谱缩放按钮背景碎片化与
#           折叠态 TabBar 悬浮按钮越界等回归。
#

import os
import re
import sys

PROJECT_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SOURCES_DIR = os.path.join(PROJECT_ROOT, "Sources")

PLATFORM_TRAITS_PATH = os.path.join(
    SOURCES_DIR, "Shared", "Platforms", "Adaptor", "PlatformTraits.swift"
)
ADAPTIVE_SPLIT_PANE_PATH = os.path.join(
    SOURCES_DIR, "Shared", "UIComponents", "Layout", "AdaptiveSplitPane.swift"
)
TOOLBAR_MODIFIER_PATH = os.path.join(
    SOURCES_DIR, "Shared", "UIComponents", "Modifiers", "AppToolbarModifier.swift"
)
PAGE_BACKGROUND_PATH = os.path.join(
    SOURCES_DIR, "Shared", "UIComponents", "Backgrounds", "PageBackground.swift"
)
PAGE_DETAIL_VIEW_PATH = os.path.join(
    SOURCES_DIR, "Features", "Insight", "Dashboard", "View", "PageDetailView.swift"
)
PLATFORM_MODIFIERS_PATH = os.path.join(
    SOURCES_DIR, "Shared", "UIComponents", "Modifiers", "PlatformModifiers.swift"
)
CHAT_VIEW_PATH = os.path.join(
    SOURCES_DIR, "Features", "AI", "Chat", "View", "ChatView.swift"
)
NOTEBOOK_SHARED_COMPONENTS_PATH = os.path.join(
    SOURCES_DIR,
    "Features",
    "Knowledge",
    "NotebookHub",
    "View",
    "Components",
    "NotebookSharedComponents.swift",
)
GRAPH_COMPONENTS_PATH = os.path.join(
    SOURCES_DIR,
    "Features",
    "Knowledge",
    "Graph",
    "View",
    "Components",
    "GraphComponents.swift",
)
GRAPH_VIEW_PATH = os.path.join(
    SOURCES_DIR, "Features", "Knowledge", "Graph", "View", "GraphView.swift"
)

BACKGROUND_CALL_PATTERN = re.compile(
    r"\.background\s*\(\s*(?:PageBackgroundView\(|themeManager\.pageBackground\(\)|ThemeManager\(\)\.pageBackground\(\))"
)
TEXT_EDITOR_PATTERN = re.compile(r"\bTextEditor\s*\(")
SKIP_FILES = {"ThemeManager.swift"}
TOOLBAR_MODIFIER_SCAN_WINDOW = 1200
HERO_SECTION_SCAN_WINDOW = 4000
GRAPH_SECTION_SCAN_WINDOW = 8000
TEXT_EDITOR_LOOKAHEAD_LINES = 10


def read_text(path):
    """读取 UTF-8 文件内容。"""
    with open(path, "r", encoding="utf-8") as handle:
        return handle.read()


def check_safe_area_backgrounds(sources_dir):
    """检查子页面 .background(PageBackgroundView/pageBackground) 是否忽略安全区，防止 iPhone Duo 漏出黑边。"""
    violations = []
    for root, _, files in os.walk(sources_dir):
        for filename in sorted(files):
            if not filename.endswith(".swift") or filename in SKIP_FILES:
                continue
            full_path = os.path.join(root, filename)
            rel_path = os.path.relpath(full_path, PROJECT_ROOT)
            lines = read_text(full_path).splitlines()
            for idx, line in enumerate(lines, start=1):
                stripped = line.strip()
                if stripped.startswith("//") or "#Preview" in stripped:
                    continue
                if BACKGROUND_CALL_PATTERN.search(stripped) and ".ignoresSafeArea" not in stripped:
                    violations.append(
                        f"{rel_path}:{idx}: [SAFE_AREA_BACKGROUND] "
                        "`.background(PageBackgroundView/pageBackground())` 必须追加 `.ignoresSafeArea()`，避免折叠屏侧边/顶部安全区漏出黑边"
                    )
    return violations


def check_subpage_toolbar_background(toolbar_path):
    """检查 AppSubPageToolbarModifier 是否隐藏默认导航栏底色。"""
    if not os.path.exists(toolbar_path):
        return [f"{toolbar_path}: [SUBPAGE_TOOLBAR_BG] 文件不存在"]
    content = read_text(toolbar_path)
    marker = "struct AppSubPageToolbarModifier"
    pos = content.find(marker)
    if pos == -1:
        return [f"{toolbar_path}: [SUBPAGE_TOOLBAR_BG] 未找到 AppSubPageToolbarModifier"]
    section = content[pos:pos + TOOLBAR_MODIFIER_SCAN_WINDOW]
    if ".appToolbarBackgroundHidden()" not in section:
        return [
            "Sources/Shared/UIComponents/Modifiers/AppToolbarModifier.swift: "
            "[SUBPAGE_TOOLBAR_BG] AppSubPageToolbarModifier 缺少 `.appToolbarBackgroundHidden()`"
        ]
    return []


def check_platform_traits_foldable_support(traits_path):
    """检查 PlatformTraits 是否允许 iPhone 在 .regular 展开态启用宽画布。"""
    if not os.path.exists(traits_path):
        return [f"{traits_path}: [WIDE_CANVAS_PHONE_SUPPORT] 文件不存在"]
    content = read_text(traits_path)
    violations = []
    if ".phone" not in content or "PrefersTabNavigationKey" not in content:
        violations.append(
            "Sources/Shared/Platforms/Adaptor/PlatformTraits.swift: "
            "[WIDE_CANVAS_PHONE_SUPPORT] PrefersTabNavigationKey 必须兼容 `.phone` 展开态"
        )
    if "case .iPad, .iPhone:" not in content:
        violations.append(
            "Sources/Shared/Platforms/Adaptor/PlatformTraits.swift: "
            "[WIDE_CANVAS_PHONE_SUPPORT] isWideCanvasLayout 必须支持 `.iPhone` 按 `!isCompactWidth` 启用宽画布"
        )
    return violations


def check_split_pane_ratio_protection(split_pane_path):
    """检查 AdaptiveSplitPane 是否按容器宽度比例收敛左栏，防止三栏并存时右栏被挤压。"""
    if not os.path.exists(split_pane_path):
        return [f"{split_pane_path}: [SPLIT_PANE_RATIO_CAP] 文件不存在"]
    content = read_text(split_pane_path)
    violations = []
    if "GeometryReader" not in content or "resolvedLeadingWidth" not in content:
        violations.append(
            "Sources/Shared/UIComponents/Layout/AdaptiveSplitPane.swift: "
            "[SPLIT_PANE_RATIO_CAP] 必须使用 GeometryReader 与 resolvedLeadingWidth 按容器比例收敛左栏宽度"
        )
    return violations


def check_page_background_no_drawing_group(page_bg_path):
    """检查 PageBackgroundView 不得对 MeshGradient 叠加 .drawingGroup()，避免动态尺寸下出现离屏渲染黑块。"""
    if not os.path.exists(page_bg_path):
        return [f"{page_bg_path}: [BACKGROUND_DRAWING_GROUP] 文件不存在"]
    violations = []
    for idx, line in enumerate(read_text(page_bg_path).splitlines(), start=1):
        stripped = line.strip()
        if stripped.startswith("//"):
            continue
        if ".drawingGroup(" in stripped:
            violations.append(
                f"Sources/Shared/UIComponents/Backgrounds/PageBackground.swift:{idx}: "
                "[BACKGROUND_DRAWING_GROUP] 禁止对 MeshGradient/PageBackgroundView 叠加 `.drawingGroup()`，防止折叠屏渲染黑块"
            )
    return violations


def check_text_editor_scroll_background(sources_dir):
    """检查 TextEditor 是否隐藏默认不透明滚动背景，避免深色主题/折叠屏出现黑底块。"""
    violations = []
    for root, _, files in os.walk(sources_dir):
        for filename in sorted(files):
            if not filename.endswith(".swift"):
                continue
            full_path = os.path.join(root, filename)
            rel_path = os.path.relpath(full_path, PROJECT_ROOT)
            lines = read_text(full_path).splitlines()
            for idx, line in enumerate(lines, start=1):
                stripped = line.strip()
                if stripped.startswith("//"):
                    continue
                if TEXT_EDITOR_PATTERN.search(stripped):
                    window = "\n".join(lines[idx - 1:idx - 1 + TEXT_EDITOR_LOOKAHEAD_LINES])
                    if ".scrollContentBackground(.hidden)" not in window:
                        violations.append(
                            f"{rel_path}:{idx}: [TEXT_EDITOR_OPAQUE_BG] "
                            "`TextEditor(...)` 必须配置 `.scrollContentBackground(.hidden)`，防止出现黑色底框"
                        )
    return violations


def check_embedded_detail_background(page_detail_path):
    """检查 PageDetailView 嵌入分栏时不得重复绘制 PageBackgroundView，防止与外层背景产生接缝黑框。"""
    if not os.path.exists(page_detail_path):
        return [f"{page_detail_path}: [EMBEDDED_DETAIL_BG] 文件不存在"]
    content = read_text(page_detail_path)
    if "!isEmbeddedInSplitPane" not in content:
        return [
            "Sources/Features/Insight/Dashboard/View/PageDetailView.swift: "
            "[EMBEDDED_DETAIL_BG] 嵌入分栏模式下必须跳过 PageBackgroundView，避免双层背景接缝黑块"
        ]
    return []


def check_ipad_tabbar_style_guard(platform_modifiers_path):
    """检查 appTabViewSidebarAdaptable 仅对 .phone 的 regular 宽度启用，且隐藏 tabBar 背景，防止 iPad 顶部黑条与折叠态悬浮按钮越界。"""
    if not os.path.exists(platform_modifiers_path):
        return [f"{platform_modifiers_path}: [IPAD_TABBAR_STYLE] 文件不存在"]
    content = read_text(platform_modifiers_path)
    marker = "func appTabViewSidebarAdaptable()"
    pos = content.find(marker)
    if pos == -1:
        return [
            "Sources/Shared/UIComponents/Modifiers/PlatformModifiers.swift: "
            "[IPAD_TABBAR_STYLE] 未找到 appTabViewSidebarAdaptable()"
        ]
    section = content[pos:pos + TOOLBAR_MODIFIER_SCAN_WINDOW]
    violations = []
    if "userInterfaceIdiom == .phone" not in content or "horizontalSizeClass == .regular" not in content:
        violations.append(
            "Sources/Shared/UIComponents/Modifiers/PlatformModifiers.swift: "
            "[IPAD_TABBAR_STYLE] .tabViewStyle(.sidebarAdaptable) 必须同时限定 .phone 与 regular 宽度，折叠态保持底部 TabBar，避免悬浮侧栏按钮越出安全区"
        )
    if ".toolbarBackground(.hidden, for: .tabBar)" not in section:
        violations.append(
            "Sources/Shared/UIComponents/Modifiers/PlatformModifiers.swift: "
            "[IPAD_TABBAR_STYLE] appTabViewSidebarAdaptable() 必须隐藏 .tabBar 背景"
        )
    return violations


def check_chat_inspector_guard(chat_view_path):
    """检查 ChatView 的 .inspector 仅限 macOS 且非 macOS 弹窗分支配备 PageBackgroundView。"""
    if not os.path.exists(chat_view_path):
        return [f"{chat_view_path}: [CHAT_INSPECTOR_GUARD] 文件不存在"]
    content = read_text(chat_view_path)
    violations = []
    if "ChatContextInspectorModifier" not in content or "idiom == .mac" not in content:
        violations.append(
            "Sources/Features/AI/Chat/View/ChatView.swift: "
            "[CHAT_INSPECTOR_GUARD] ChatView 检查器必须按 idiom == .mac 隔离 .inspector 与 iOS 自适应 Sheet"
        )
    if "PageBackgroundView(accentColor: .appAccent).ignoresSafeArea()" not in content:
        violations.append(
            "Sources/Features/AI/Chat/View/ChatView.swift: "
            "[CHAT_INSPECTOR_GUARD] ChatView 自适应 Sheet 必须配备 PageBackgroundView(...).ignoresSafeArea() 对齐主题色"
        )
    return violations


def check_wide_readable_column_alignment(page_detail_path):
    """检查宽画布阅读列是否居中且背景统一为主题强调色，防止左右留白不对称与背景割裂。"""
    if not os.path.exists(page_detail_path):
        return [f"{page_detail_path}: [WIDE_READABLE_CENTER] 文件不存在"]
    content = read_text(page_detail_path)
    violations = []
    if "private var readColumnAlignment" not in content:
        violations.append(
            "Sources/Features/Insight/Dashboard/View/PageDetailView.swift: "
            "[WIDE_READABLE_CENTER] 必须提供 readColumnAlignment，宽画布下阅读列居中，避免左右留白不对称"
        )
    if content.count("alignment: readColumnAlignment") < 2:
        violations.append(
            "Sources/Features/Insight/Dashboard/View/PageDetailView.swift: "
            "[WIDE_READABLE_CENTER] 正文与 safeAreaHeader 外层 frame 必须同时使用 readColumnAlignment 对齐"
        )
    if "isWideCanvas" not in content or ".appAccent" not in content:
        violations.append(
            "Sources/Features/Insight/Dashboard/View/PageDetailView.swift: "
            "[WIDE_DETAIL_THEME_BG] 宽画布详情背景必须使用 .appAccent，避免页面类型色块与工作台背景割裂"
        )
    return violations


def check_wide_header_safe_area(page_detail_path):
    """检查宽画布详情顶部避让与标题分隔线内缩，防止 iPhone Duo 展开态越界与全宽线条。"""
    if not os.path.exists(page_detail_path):
        return [f"{page_detail_path}: [WIDE_HEADER_TOP_INSET] 文件不存在"]
    content = read_text(page_detail_path)
    violations = []
    top_inset_ready = (
        "private var safeAreaHeaderTopInset" in content
        and "wideCanvasDetailTopOffset" in content
        and "idiom != .mac" in content
        and "appEnv.screenClass != .compact" in content
        and ".padding(.top, safeAreaHeaderTopInset)" in content
    )
    if not top_inset_ready:
        violations.append(
            "Sources/Features/Insight/Dashboard/View/PageDetailView.swift: "
            "[WIDE_HEADER_TOP_INSET] 宽画布顶部避让必须同时覆盖 iPad 与 iPhone Duo 展开态，"
            "并通过 safeAreaHeaderTopInset 应用"
        )
    divider_inset_ready = (
        "private var headerDividerHorizontalInset" in content
        and ".padding(.horizontal, headerDividerHorizontalInset)" in content
    )
    if not divider_inset_ready:
        violations.append(
            "Sources/Features/Insight/Dashboard/View/PageDetailView.swift: "
            "[HEADER_DIVIDER_ALIGNMENT] 标题分隔线必须通过 headerDividerHorizontalInset 跟随内容列内缩，"
            "禁止横跨整个画布"
        )
    return violations


def check_hero_cta_single_line(notebook_shared_path):
    """检查桌面工作台主 CTA 是否使用短文案并单行展示，防止「新建笔记本」换行。"""
    if not os.path.exists(notebook_shared_path):
        return [f"{notebook_shared_path}: [HERO_CTA_WRAP] 文件不存在"]
    content = read_text(notebook_shared_path)
    marker = "struct NotebookHubDesktopHeroBar"
    pos = content.find(marker)
    if pos == -1:
        return [
            "Sources/Features/Knowledge/NotebookHub/View/Components/NotebookSharedComponents.swift: "
            "[HERO_CTA_WRAP] 未找到 NotebookHubDesktopHeroBar"
        ]
    section = content[pos:pos + HERO_SECTION_SCAN_WINDOW]
    violations = []
    if "L10n.Vault.newShort" not in section:
        violations.append(
            "Sources/Features/Knowledge/NotebookHub/View/Components/NotebookSharedComponents.swift: "
            "[HERO_CTA_WRAP] 桌面主 CTA 必须使用 L10n.Vault.newShort 短文案，防止「新建笔记本」换行"
        )
    if ".lineLimit(1)" not in section:
        violations.append(
            "Sources/Features/Knowledge/NotebookHub/View/Components/NotebookSharedComponents.swift: "
            "[HERO_CTA_WRAP] 桌面主 CTA 文案必须 .lineLimit(1)，防止布局挤压时换行"
        )
    return violations


def check_graph_zoom_unified_surface(components_path, graph_view_path):
    """检查图谱缩放控件是否由容器统一绘制浮层背景，禁止按钮各自叠加卡片底色。"""
    missing = [
        path
        for path in (components_path, graph_view_path)
        if not os.path.exists(path)
    ]
    if missing:
        return [f"{path}: [GRAPH_ZOOM_FRAGMENTED_BG] 文件不存在" for path in missing]
    components = read_text(components_path)
    marker = "struct GraphZoomControls"
    pos = components.find(marker)
    if pos == -1:
        return [
            "Sources/Features/Knowledge/Graph/View/Components/GraphComponents.swift: "
            "[GRAPH_ZOOM_FRAGMENTED_BG] 未找到 GraphZoomControls"
        ]
    section = components[pos:pos + GRAPH_SECTION_SCAN_WINDOW]
    violations = []
    if ".background(Color.appCard)" in section:
        violations.append(
            "Sources/Features/Knowledge/Graph/View/Components/GraphComponents.swift: "
            "[GRAPH_ZOOM_FRAGMENTED_BG] 缩放按钮禁止各自叠加 .background(Color.appCard)，必须由 zoomControls 容器统一绘制浮层背景"
        )
    if ".background(.ultraThinMaterial)" not in read_text(graph_view_path):
        violations.append(
            "Sources/Features/Knowledge/Graph/View/GraphView.swift: "
            "[GRAPH_ZOOM_FRAGMENTED_BG] zoomControls 必须由容器统一绘制 .background(.ultraThinMaterial)"
        )
    return violations


def run_audit(
    sources_dir=SOURCES_DIR,
    traits_path=PLATFORM_TRAITS_PATH,
    split_pane_path=ADAPTIVE_SPLIT_PANE_PATH,
    toolbar_path=TOOLBAR_MODIFIER_PATH,
    page_bg_path=PAGE_BACKGROUND_PATH,
    page_detail_path=PAGE_DETAIL_VIEW_PATH,
    platform_modifiers_path=PLATFORM_MODIFIERS_PATH,
    chat_view_path=CHAT_VIEW_PATH,
    notebook_shared_path=NOTEBOOK_SHARED_COMPONENTS_PATH,
    graph_components_path=GRAPH_COMPONENTS_PATH,
    graph_view_path=GRAPH_VIEW_PATH,
):
    """执行全量折叠屏 / iPhone Duo / iPad 布局合规检查。"""
    violations = []
    violations.extend(check_safe_area_backgrounds(sources_dir))
    violations.extend(check_subpage_toolbar_background(toolbar_path))
    violations.extend(check_platform_traits_foldable_support(traits_path))
    violations.extend(check_split_pane_ratio_protection(split_pane_path))
    violations.extend(check_page_background_no_drawing_group(page_bg_path))
    violations.extend(check_text_editor_scroll_background(sources_dir))
    violations.extend(check_embedded_detail_background(page_detail_path))
    violations.extend(check_ipad_tabbar_style_guard(platform_modifiers_path))
    violations.extend(check_chat_inspector_guard(chat_view_path))
    violations.extend(check_wide_readable_column_alignment(page_detail_path))
    violations.extend(check_wide_header_safe_area(page_detail_path))
    violations.extend(check_hero_cta_single_line(notebook_shared_path))
    violations.extend(check_graph_zoom_unified_surface(graph_components_path, graph_view_path))
    return violations


def main():
    """命令行入口。"""
    violations = run_audit()
    if violations:
        print("❌ [Foldable Layout Audit] 发现 iPhone Duo / 折叠屏布局合规违规：")
        for item in violations:
            print(f"   - {item}")
        return 1
    print("✅ [Foldable Layout Audit] 审计通过：折叠屏背景安全区、Trait 解耦与分栏比例保护均符合规范。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
