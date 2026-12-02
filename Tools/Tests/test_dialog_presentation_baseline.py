#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""弹窗入口基线扫描的回归测试。"""

import importlib.util
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("dialog_audit", ROOT / "Tools/ios/audit-dialog-baseline.py")
AUDIT = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(AUDIT)
EXPECTED_CALL_COUNT = 3


class DialogBaselineTests(unittest.TestCase):
    def test_counts_duplicate_calls_and_ignores_comments(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            sources = root / "Sources"
            sources.mkdir()
            (sources / "View.swift").write_text(
                '// .sheet(isPresented: $ignored) {\n'
                '.sheet(item: $item) { value in\n'
                '.sheet(item: $item) { value in\n'
                '.appFullScreenCover(isPresented: $show) {\n',
                encoding="utf-8",
            )
            actual = AUDIT.collect(root)
            self.assertEqual(sum(actual.values()), EXPECTED_CALL_COUNT)
            self.assertEqual(actual['Sources/View.swift | .sheet(item: $item) { value in'], 2)


if __name__ == "__main__":
    unittest.main()
