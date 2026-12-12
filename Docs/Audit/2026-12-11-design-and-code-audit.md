# 2026-12-11 工程设计与代码深度审计报告

- 审计对象：`/Users/constantine/Documents/work/code/projects/ZhiYu`
- 审计方式：4 个并行只读审计代理（架构合规 / 数据与RAG / 安全 / 代码质量与并发）+ 主会话对关键发现的源码交叉抽验
- 审计基线：分支 `fix/notebook-card-and-initial-seeding`，HEAD `2e232929`
- 关联文档：`Docs/Audit/2026-12-11-full-repo-audit.md`（同日第一份审计，本报告对其全部 P0/P1 声称做了独立复核）

---

## 0. 总体结论

| 维度 | 评分/结论 |
|------|-----------|
| 工程治理亮点 | 平台宏清零、L10n/DesignToken 红线、@Inject 白名单冻结、TODO/FIXME 清零、HTTPS/ATS 强制 —— 执行彻底 |
| 核心功能风险 | **RAG 摄入链路 P0 断裂**（分块 pageID 与页面 ID 不一致，外键级写入失败 + 静默吞错） |
| CI/交付链路 | GitHub Actions 不可复现（10 个幽灵脚本 + 本机绝对路径）；预构建脚本环境依赖误导报错 |
| 安全 | 无硬编码密钥；但摄入链路对 LLM 零防护（P1）、HMAC 自动重签抵消防篡改（P1） |
| 架构合规 | 综合 62/100；ZhiYuFeatures 包化迁移名存实亡（99.4% 代码滞留主 target） |

**交叉抽验声明**：以下 P0-1、P1 各项均经主会话直接读源码复核确认，非仅采信子代理报告。

---

## 1. P0 发现（必须立即处置）

### P0-1 RAG 摄入分块 pageID 断裂（已交叉证实，比原审计更严重）

**证据链**（全部实读）：

1. `Sources/Features/Knowledge/Ingest/Service/IngestService.swift:62` — `let pageID = UUID()` 预生成，经 `prepareContent` 传入 `KnowledgeIngestPipeline`；pipeline 全程用该 ID 构建并索引分块。
2. `IngestService.swift:75-88` — 之后才调 `pageStore.anyCreatePage(...)`，**不传 pageID**；`SQLiteStore.swift:103-106` 用 `KnowledgePage(input:)` 构造，`id` 默认再生成新 UUID（`KnowledgePage.swift:110-111`）。
3. 落库双炸：
   - 磁盘：`PageChunk.pageID` 外键约束 `references KnowledgePage(id) onDelete: .cascade`（`DatabaseSchemaMigrator.swift:97`）+ `PRAGMA foreign_keys = ON`（`GenericDatabaseManager.swift:345-347`）→ 首次 ingest 分块 insert 违反外键，`saveChunks` 事务失败，且被 `EmbeddingManager.swift:172` 的 `try?` **静默吞掉**。
   - 内存：`EmbeddingManager.swift:167-169` 已把孤儿 pageID 分块写入缓存，可被检索命中。
4. 检索后果：`LLMContextBuilder.swift:198-208` 按 `chunk.pageID` 查页面必 miss，`if let` 无 else，**该页分块静默丢弃，不进入 LLM 上下文** —— AI 摄入内容在 RAG 检索中永久不可召回。
5. 唯一不受影响路径：`KnowledgePageManager.updatePage`（用已存在页面真实 id 重跑 pipeline）。

**修复方向**：改为"先建页拿真实 id，再跑 pipeline"（同时天然修复 P1-2 过期 ID），或让 `CreatePageInput`/`anyCreatePage` 携带显式 id；补 `chunk.pageID == page.id` 回归测试；移除 `EmbeddingManager` 的 `try?` 吞错。

### P0-2 Xcode 预构建门禁不可复现（已交叉证实）

- `project.yml:105-108,121-124` 预构建脚本硬编码 `python3`，未用 `env/venv`（venv 内有 PyYAML，系统 python3 无）。
- `run-quality-all-audits.py` 调度的 `audit-design-token-magic-numbers.py` 等 4 个脚本依赖 PyYAML → 缺依赖环境下 30 项门禁失败，错误信息误导为"本地化/架构审计失败"。
- **修复**：预构建脚本改用 `env/venv/bin/python3`（Makefile audit 目标已有 `$$VENV_PY` 先例）或 vendor 依赖。

### P0-3 GitHub CI 完全不可复现（已交叉证实）

- `ci.yml` / `security-scan.yml` 引用 10 个不存在的脚本（`Tools/CI/Build/inject_version.sh`、`Tools/CI/Test/*`、`Tools/CI/Analyze/*`、`Tools/Gatekeeper/Release|Compliance/*` 均缺失）。
- `project.yml` 开源库依赖为本机绝对路径（`/Users/constantine/Documents/work/code/opensrc/...`），干净 Runner 上 xcodegen 必然失败。
- **修复**：补齐或删除幽灵脚本；本地开源包改为子模块/制品缓存/vendored；绝对路径改可移植配置。

---

## 2. P1 发现

### 数据与 RAG

| # | 发现 | 证据 | 状态 |
|---|------|------|------|
| P1-1 | 同名标题 Upsert 返回过期 ID：`KnowledgePageRepository.upsert` 返回真实 savedID，但 `SQLiteStore.createPage:107` `_ = try await save(page)` 丢弃返回值，返回本地构造对象 | `KnowledgePageRepository.swift:57-72`、`SQLiteStore.swift:103-109` | 已证实 |
| P1-2 | App Group 迁移无组级回滚：4 文件逐一 move，中途失败不回滚；目标已存在静默 continue；整体 catch 仅记日志后**静默降级内存库**（用户视角"数据消失"）；半迁移状态重启后不重做 | `AppEnvironment.swift:160-176,207-223`、`GenericDatabaseManager.swift:148-153` | 已证实 |
| P1-3 | **删除页面不清理向量内存缓存**：`deleteChunks` 生产代码零调用（仅协议+NoOp）；`vectorCache`/`chunkVectorCache` 无删除钩子 → 已删页面内容持续被 RAG 召回，单 Vault 内永不自愈 | `VectorRepository.swift:27,49`、`VectorDataRepository.swift:94-99`、`EmbeddingManager.swift` | 新发现 |
| P1-4 | 切库失败路径不广播降级：`degradeToInMemory` + throw 但 `.databaseDidSwitch` 不触发 → 各 Store 缓存不驱逐，UI 显示旧 Vault 数据而底层已是空内存库 | `GenericDatabaseManager.swift:295-300` | 新发现 |
| P1-5 | 切库竞态窗口：`SQLiteStore._pages` 内存镜像不响应 `.databaseDidSwitch` 重载，`IngestService.applyConceptLinks` 可能用旧 Vault 页面列表做概念链接 | `SQLiteStore.swift:18-20`、`IngestService.swift:168` | 新发现（竞态，非确定性） |

### 安全

| # | 发现 | 证据 | 状态 |
|---|------|------|------|
| P1-6 | **摄入/重构/检索链路对 LLM 零防护**：`LLMIngestService`/`LLMRefactorService`/`LLMRetrievalService` 将 rawContent 与页面正文不经 PromptSanitizer/PIIMasker/NER 直达云端 → 间接 prompt 注入 + PII 外发（手机号/身份证/卡号原样发送） | `LLMIngestService.swift:29-32`、`LLMContextBuilder.swift:239-258`、`LLMRefactorService.swift:39-116`、`LLMRetrievalService.swift:41-42` | 新发现 |
| P1-7 | PIIMasker 未接入主聊天链路（仅插件路径 `PluginRuntime.swift:454`）；主链路只有 PromptSanitizer + NLTagger NER，不覆盖证件/卡号/API Key 形态 | `PromptSecurityGuard.swift:110`、`LLMContextBuilder.swift:60-71` | 新发现（与 P1-6 合并计） |
| P1-8 | HMAC 完整性退化为"文件能否打开"：`verifyTargetIntegrity` 在 quick_check 通过但签名不符时**用当前内容重签放行**；WAL/SHM 不在签名范围；遗留 salt 硬编码 `"App-Integrity-Salt-2026"`（`AppConstants.swift:322`） | `DatabaseManager.swift:232-247`、`SecurityManager.swift:204-213,185-197` | 已证实 |

### 架构合规

| # | 发现 | 证据 | 状态 |
|---|------|------|------|
| P1-9 | Tests 层 12 个文件直接 `import GRDB` 绕过 UFPStorage 封装；`audit-arch-dependency.py:34` EXCLUDE_DIRS 含 Tests → 门禁盲区 | `Tests/Unit/Features/*DeepTests.swift` 等 12 文件 | 已证实 |
| P1-10 | L1.5 领域协议越权依赖 L1：`StoreCapabilities.swift:12` `import UFPStorage`，`:65` 公开签名暴露 GRDB `Database` 类型，违反依赖矩阵"L1.5→L1 禁用"与红线 5；门禁规则只禁 UI 实体检测不到 | `Sources/Domain/Protocols/StoreCapabilities.swift` | 已证实（主会话直接读源码确认） |
| P1-11 | ZhiYuFeatures 物理包占位漂移：包内源码仅 76 行空壳（3 个 "Ready" 字符串类），全仓 0 处 import，58,984 行真实 L2 代码滞留主 target；规范声称的 L2 物理路径名存实亡 | `Packages/ZhiYuFeatures/`（349 行含测试）vs `Sources/Features/`（300 文件/58,984 行） | 已证实 |
| P1-12 | 测试反模式门禁未接线：`audit-test-anti-patterns.py` 实跑 146 处违规（106 Critical：92 无断言 + 14 常量断言），抽查 6 例属实；未被 Makefile/CI/preBuild/pre-push 任何入口调用；`--report-only` 下违规仍打印"✅ 门禁通过"（`:315`）；`STANDARDS_GOVERNANCE_MATRIX.md:553` 声称"CI 已落地"与事实不符 | 实跑输出 + 全仓 grep 验证 | 已证实 |

### 并发

| # | 发现 | 证据 | 状态 |
|---|------|------|------|
| P1-13 | ServiceContainer 锁外读写竞争窗口：`reset()` 中 `lastResetInfo/lastResetTimestamp` 写入在锁外，诊断闭包锁外读取；`@unchecked Sendable` 下并发 reset + resolve 失败构成撕裂读写 | `Packages/UFPCore/Sources/UFPCore/Base/ServiceContainer.swift:162-163,252-253` | 已证实（主会话直接读源码确认） |

---

## 3. P2 发现（治理与一致性）

| # | 发现 | 证据 |
|---|------|------|
| P2-1 | Keychain 生产降级未按 SR-08 用 `#if DEBUG` 限制（落点为隔离 suite 而非 standard，但承载 LLM Key/DB passphrase/HF token 明文） | `KeychainService.swift:40,82-85,108-110,133-136` |
| P2-2 | SQLCipher 文档虚构：DETAILED_DESIGN 声称全盘加密 + DEK/MEK/KEK，仓库零集成；实际仅字段级 AES-GCM | `DETAILED_DESIGN.md:63,183-189,230-246` vs 全仓无 SQLCipher |
| P2-3 | DynamicComplianceManager 验签实现真实安全（SecKeyVerifySignature + fail-closed），但 `verifyAndApplyPatch` 生产零调用方，云端策略热更新未接线 | `DynamicComplianceManager+Patch.swift:97-129` |
| P2-4 | SelfSignedSessionDelegate 无条件信任任意 serverTrust（现仅 DEBUG 可达；无 host 约束、无 pinning） | `SelfSignedSessionDelegateProvider.swift:22-32`、`NetworkClient.swift:55-59` |
| P2-5 | App/Watch target 直接链接 GRDB/ZIPFoundation 包，绕过"唯一封装点" | `project.yml:116-117,130` |
| P2-6 | ZhiYuAICore 声明 UFPStorage 依赖但全包零 `import UFPStorage`（冗余依赖边） | `Packages/ZhiYuAICore/Package.swift:80-83` |
| P2-7 | 21 个 [L2] 标注文件实际 import SwiftUI/UIKit（如 `GraphViewModel.swift:8+11`），违反标签定义；View/ 目录 197/197 正确 | 抽查清单见架构报告 |
| P2-8 | 迁移注册顺序颠倒：V13 注册在 V12 之前（当前无实害，纪律隐患） | `DatabaseSchemaMigrator.swift:330-346` |
| P2-9 | 页面更新失败路径向量陈旧：pipeline 抛错仅记日志，页面级 `vectorCache` 不更新（`updateEmbedding` 生产零调用）；缓存写入先于落库（`try?` 吞错致缓存/磁盘不一致） | `KnowledgePageManager.swift:176-200`、`EmbeddingManager.swift:167-172` |
| P2-10 | DesignToken 残留：`.cornerRadius(6/1/12)` ×3、`.padding(.top, -4)` ×1；Widget 字号豁免属审计盲区 | `SystemStatsView+Components.swift:29` 等 |
| P2-11 | SRP：物理 ≥500 行业务文件 18 个（门禁"通过"系排除 Localization + 有效行计数口径宽松） | Top15 清单见质量报告 |
| P2-12 | 规范文档自相矛盾：依赖矩阵 L2→L1 禁用 vs 任务矩阵允许；白名单路径 `iOSFileArchiver.swift` 与实际 `ZIPFoundationArchiver.swift` 漂移 | `LAYERING_L0_L3.md:30 vs :14`、`:373-374` |
| P2-13 | `resetDatabase` erase 后迁移失败留空壳 schema；`inject_exempt` 行尾标记构成自豁免通道，expiry_check 无自动老化 | `SQLiteStore.swift:134-145`、`audit-inject-deprecated.py:82-87` |
| P2-14 | 覆盖率治理失真：AGENTS 要求 95%/90%，GitLab CI 关闭 instrumentation，实测主 App 63.8%；`check_coverage.py` 不存在 | `.gitlab-ci.yml:145-158`、`AGENTS.md:73-74` |

---

## 4. 验证为良好/合规的部分（避免误报）

- **平台宏清零**：Features/Domain 实测 0 处 `#if os()`，门禁 PASS ✅
- **L10n**：UI 硬编码中文 0 处、直接 `.tr()` 0 处；检查器真实接入 preBuild + CI + pre-push 三层 ✅
- **DesignToken 核心红线**：`.padding(数字)`/`.font(.system(size:数字))` 在 Features/Shared 为 0 ✅
- **无硬编码密钥**：全模式扫描唯一命中为测试夹具；`.env.local` 已 gitignore ✅
- **HTTPS/ATS**：LLM 与后端路径强制 HTTPS + 严格白名单豁免；`NSAllowsArbitraryLoads=false` ✅
- **UserDefaults.standard 治理**：白名单登记 0 项，敏感数据已迁 Keychain ✅
- **多 Vault 切换核心防护**：Repository 动态取 writer（无悬挂缓存）、切库 FIFO 串行、缓存驱逐通知齐全 ✅
- **FTS5 一致性**：触发器自动维护，delete/replaceAll 正确联动 ✅
- **Schema 迁移机制**：GRDB DatabaseMigrator 事务化 + 幂等加固，失败降级有 UI 感知 ✅
- **TODO/FIXME/HACK = 0**；@Inject 5 处全豁免标记 + 45 项白名单冻结；Periphery 通过 ✅
- **ServiceContainer 主体设计**：OSAllocatedUnfairLock + 竞态修复史注释 + 专门回归测试 ✅（仅 P1-13 一处锁外窗口）

---

## 5. 建议修复顺序

1. **P0-1 RAG pageID 契约**（核心功能断裂）：先建页拿真实 id 再跑 pipeline + 回归测试 + 去掉 `try?` 吞错
2. **P0-2/P0-3 构建与 CI 可复现性**：预构建脚本用 venv python；清理 10 个幽灵脚本；开源包可移植化
3. **P1-6/P1-7 摄入链路安全**：LLMIngest/Refactor/Retrieval 接入 PromptSecurityGuard + PIIMasker；主聊天链路补 PII 形态脱敏
4. **P1-8 HMAC**：关闭自动重签（或需用户确认）、WAL 纳入签名或 checkpoint 后校验
5. **P1-3/P1-4/P1-5 向量缓存与切库**：删除钩子清缓存、降级广播、`_pages` 响应切库通知
6. **P1-12 测试门禁接线** + P1-9/P1-10 门禁盲区修补（Tests 纳入扫描、Domain 禁 UFPStorage import）
7. **P1-13 ServiceContainer 锁外状态入锁**
8. **P2 批**：文档对齐（SQLCipher/覆盖率/ZhiYuFeatures/规范矛盾）、Keychain `#if DEBUG`、token 残留、SRP 拆分

---

## 6. 审计方法说明

- 4 个只读 Explore 代理并行审计，禁止修改文件
- 主会话对 P0-1（IngestService/SQLiteStore/Schema 外键/pragma/try? 吞错）、P1-10（StoreCapabilities）、P1-13（ServiceContainer）、P0-2（project.yml 预构建/venv）、P0-3（10 脚本缺失）、P1-12（门禁未接线 + report-only 误导输出）逐一直接读源码交叉抽验
- 未运行：主 App 全量单元测试（约 8192 XCTest 函数）、UI/性能/覆盖率流水线；GitHub Runner 清洁环境结论来自静态路径核验
- 工具链基线：Swift 6.4.2 / Xcode 27.2 / SwiftLint 0.65.1（引自同日第一份审计实测）
