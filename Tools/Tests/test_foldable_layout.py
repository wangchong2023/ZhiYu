#!/usr/bin/env python3
# -*- coding: utf-8 -*-
#
#  test_foldable_layout.py
#  ZhiYu
#
#  Created by Antigravity on 2026/12/07.
#  Copyright © 2026 WangChong. All rights reserved.
#
#  系统层级：[Tools/Tests] 单元测试
#  核心职责：验证 audit-foldable-layout.py 折叠屏布局合规门禁规则的单元测试。
#

import importlib.util
import os
import tempfile
import unittest

MODULE_PATH = os.path.abspath(
    os.path.join(os.path.dirname(__file__), "..", "ios", "audit-foldable-layout.py")
)
SPEC = importlib.util.spec_from_file_location("audit_foldable_layout", MODULE_PATH)
AUDIT = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(AUDIT)


class FoldableLayoutAuditTests(unittest.TestCase):
    """验证 iPhone Duo 折叠屏布局门禁的 4 条核心规则。"""

    def test_current_repository_passes(self):
        self.assertEqual(AUDIT.run_audit(), [])

    def test_detects_background_missing_ignores_safe_area(self):
        with tempfile.TemporaryDirectory() as tmp:
            bad_file = os.path.join(tmp, "BadView.swift")
            with open(bad_file, "w", encoding="utf-8") as handle:
                handle.write("ScrollView {}\n.background(PageBackgroundView(accentColor: .appAccent))\n")
            violations = AUDIT.check_safe_area_backgrounds(tmp)
            self.assertEqual(len(violations), 1)
            self.assertIn("SAFE_AREA_BACKGROUND", violations[0])

    def test_allows_background_with_ignores_safe_area(self):
        with tempfile.TemporaryDirectory() as tmp:
            good_file = os.path.join(tmp, "GoodView.swift")
            with open(good_file, "w", encoding="utf-8") as handle:
                handle.write(
                    "ScrollView {}\n.background(PageBackgroundView(accentColor: .appAccent).ignoresSafeArea())\n"
                )
            self.assertEqual(AUDIT.check_safe_area_backgrounds(tmp), [])

    def test_detects_missing_toolbar_hidden_and_split_ratio(self):
        with tempfile.TemporaryDirectory() as tmp:
            bad_toolbar = os.path.join(tmp, "Toolbar.swift")
            with open(bad_toolbar, "w", encoding="utf-8") as handle:
                handle.write("struct AppSubPageToolbarModifier { func body() {} }")
            self.assertEqual(len(AUDIT.check_subpage_toolbar_background(bad_toolbar)), 1)

            bad_split = os.path.join(tmp, "Split.swift")
            with open(bad_split, "w", encoding="utf-8") as handle:
                handle.write("struct AdaptiveSplitPane { var body: some View { EmptyView() } }")
            self.assertEqual(len(AUDIT.check_split_pane_ratio_protection(bad_split)), 1)

    def test_detects_drawing_group_on_page_background(self):
        with tempfile.TemporaryDirectory() as tmp:
            bad_bg = os.path.join(tmp, "PageBackground.swift")
            with open(bad_bg, "w", encoding="utf-8") as handle:
                handle.write("ZStack {}\n.ignoresSafeArea()\n.drawingGroup()\n")
            violations = AUDIT.check_page_background_no_drawing_group(bad_bg)
            self.assertEqual(len(violations), 1)
            self.assertIn("BACKGROUND_DRAWING_GROUP", violations[0])

    def test_detects_text_editor_missing_hidden_scroll_background(self):
        with tempfile.TemporaryDirectory() as tmp:
            bad_editor = os.path.join(tmp, "BadEditor.swift")
            with open(bad_editor, "w", encoding="utf-8") as handle:
                handle.write("TextEditor(text: $text)\n    .font(.body)\n")
            violations = AUDIT.check_text_editor_scroll_background(tmp)
            self.assertEqual(len(violations), 1)
            self.assertIn("TEXT_EDITOR_OPAQUE_BG", violations[0])

    def test_detects_embedded_detail_missing_split_guard(self):
        with tempfile.TemporaryDirectory() as tmp:
            bad_detail = os.path.join(tmp, "PageDetailView.swift")
            with open(bad_detail, "w", encoding="utf-8") as handle:
                handle.write("struct PageDetailView { var body: some View { EmptyView() } }")
            violations = AUDIT.check_embedded_detail_background(bad_detail)
            self.assertEqual(len(violations), 1)
            self.assertIn("EMBEDDED_DETAIL_BG", violations[0])

    def test_detects_ipad_tabbar_regression_and_chat_inspector_missing_theme_bg(self):
        with tempfile.TemporaryDirectory() as tmp:
            bad_modifiers = os.path.join(tmp, "PlatformModifiers.swift")
            with open(bad_modifiers, "w", encoding="utf-8") as handle:
                handle.write("func appTabViewSidebarAdaptable() -> some View { self.tabViewStyle(.sidebarAdaptable) }")
            violations = AUDIT.check_ipad_tabbar_style_guard(bad_modifiers)
            self.assertEqual(len(violations), 2)
            self.assertTrue(all("IPAD_TABBAR_STYLE" in v for v in violations))

            bad_chat = os.path.join(tmp, "ChatView.swift")
            with open(bad_chat, "w", encoding="utf-8") as handle:
                handle.write("struct ChatView { var body: some View { EmptyView() } }")
            chat_violations = AUDIT.check_chat_inspector_guard(bad_chat)
            self.assertEqual(len(chat_violations), 2)
            self.assertTrue(all("CHAT_INSPECTOR_GUARD" in v for v in chat_violations))

    def test_detects_sidebar_adaptable_missing_regular_width_gate(self):
        with tempfile.TemporaryDirectory() as tmp:
            bad_modifiers = os.path.join(tmp, "PlatformModifiers.swift")
            with open(bad_modifiers, "w", encoding="utf-8") as handle:
                handle.write(
                    "func appTabViewSidebarAdaptable() -> some View { modifier(SidebarAdaptableTabViewModifier()) }\n"
                    ".toolbarBackground(.hidden, for: .tabBar)\n"
                    "private struct SidebarAdaptableTabViewModifier: ViewModifier {\n"
                    "    func body(content: Content) -> some View { content.tabViewStyle(.sidebarAdaptable) }\n"
                    "}\n"
                )
            violations = AUDIT.check_ipad_tabbar_style_guard(bad_modifiers)
            self.assertEqual(len(violations), 1)
            self.assertIn("regular 宽度", violations[0])

    def test_detects_wide_readable_column_left_aligned_and_themed_background(self):
        with tempfile.TemporaryDirectory() as tmp:
            bad_detail = os.path.join(tmp, "PageDetailView.swift")
            with open(bad_detail, "w", encoding="utf-8") as handle:
                handle.write(
                    "struct PageDetailView {\n"
                    "    var readColumnAlignment: Alignment { .leading }\n"
                    "    var body: some View { EmptyView().frame(maxWidth: .infinity, alignment: .leading) }\n"
                    "    func detailBackground() { PageBackgroundView(accentColor: Color.fromModelColorName(type)) }\n"
                    "}\n"
                )
            violations = AUDIT.check_wide_readable_column_alignment(bad_detail)
            tags = {item.split("]")[0].split("[")[-1] for item in violations}
            self.assertEqual(tags, {"WIDE_READABLE_CENTER", "WIDE_DETAIL_THEME_BG"})

    def test_detects_wide_header_top_inset_and_full_width_divider_regression(self):
        with tempfile.TemporaryDirectory() as tmp:
            bad_detail = os.path.join(tmp, "PageDetailView.swift")
            with open(bad_detail, "w", encoding="utf-8") as handle:
                handle.write(
                    "struct PageDetailView {\n"
                    "    var body: some View {\n"
                    "        VStack {}.padding(.top, idiom == .iPad ? 36 : 0)\n"
                    "        .overlay(Divider(), alignment: .bottom)\n"
                    "    }\n"
                    "}\n"
                )
            violations = AUDIT.check_wide_header_safe_area(bad_detail)
            tags = {item.split("]")[0].split("[")[-1] for item in violations}
            self.assertEqual(tags, {"WIDE_HEADER_TOP_INSET", "HEADER_DIVIDER_ALIGNMENT"})

    def test_detects_hero_cta_long_label_and_wrapping(self):
        with tempfile.TemporaryDirectory() as tmp:
            bad_components = os.path.join(tmp, "NotebookSharedComponents.swift")
            with open(bad_components, "w", encoding="utf-8") as handle:
                handle.write(
                    "struct NotebookHubDesktopHeroBar {\n"
                    "    var body: some View { Text(L10n.Vault.new) }\n"
                    "}\n"
                )
            violations = AUDIT.check_hero_cta_single_line(bad_components)
            self.assertEqual(len(violations), 2)
            self.assertTrue(all("HERO_CTA_WRAP" in v for v in violations))

    def test_detects_graph_zoom_fragmented_background(self):
        with tempfile.TemporaryDirectory() as tmp:
            bad_components = os.path.join(tmp, "GraphComponents.swift")
            with open(bad_components, "w", encoding="utf-8") as handle:
                handle.write(
                    "struct GraphZoomControls {\n"
                    "    var body: some View { Button {} .background(Color.appCard) }\n"
                    "}\n"
                )
            bad_graph = os.path.join(tmp, "GraphView.swift")
            with open(bad_graph, "w", encoding="utf-8") as handle:
                handle.write("var zoomControls: some View { GraphZoomControls() }\n")
            violations = AUDIT.check_graph_zoom_unified_surface(bad_components, bad_graph)
            self.assertEqual(len(violations), 2)
            self.assertTrue(all("GRAPH_ZOOM_FRAGMENTED_BG" in v for v in violations))


if __name__ == "__main__":
    unittest.main()
