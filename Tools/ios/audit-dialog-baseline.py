#!/usr/bin/env python3
# -*- coding: utf-8 -*-
#
#  audit-dialog-baseline.py
#  ZhiYu
#
#  系统层级：[Tools/ios] 守卫网关
#  核心职责：盘点弹窗展示入口并阻止未经登记的新增调用。
#
"""阻止新增未经登记的弹窗展示入口；存量清单不能代替视觉验收。"""

import json
import re
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BASELINE = ROOT / "Config" / "dialog_presentation_baseline.json"
CALL = re.compile(r"\.(sheet|fullScreenCover|appAdaptiveSheet|appFullScreenCover)\s*\(")


def collect(root: Path) -> Counter[str]:
    """按文件、调用类型及调用起始行统计入口，忽略纯注释。"""
    entries: Counter[str] = Counter()
    for path in sorted((root / "Sources").rglob("*.swift")):
        for line in path.read_text(encoding="utf-8").splitlines():
            code = line.split("//", 1)[0].strip()
            match = CALL.search(code)
            if not match:
                continue
            prefix = re.sub(r"\s+", " ", code[match.start():])
            entries[f"{path.relative_to(root)} | {prefix}"] += 1
    return entries


def main() -> int:
    """对比已登记入口，返回适合 CI 的退出状态。"""
    expected = Counter(json.loads(BASELINE.read_text(encoding="utf-8")))
    actual = collect(ROOT)
    added = actual - expected
    if added:
        print("新增或修改了弹窗入口，请迁移至统一组件并更新分类清单：")
        for entry, count in sorted(added.items()):
            print(f"  {entry} ({count})")
        return 1
    print(f"弹窗入口基线检查通过：{sum(actual.values())} 处；基线减少 {sum((expected - actual).values())} 处。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
