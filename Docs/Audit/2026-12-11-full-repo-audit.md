# 2026-12-11 全仓只读工程审计报告

- 审计对象：`/Users/constantine/Documents/work/code/projects/ZhiYu`
- 审计方式：只读审计，未修改、未提交任何业务代码
- 审计时间：2026-12-11
- 审计基线：
  - 分支：`fix/notebook-card-and-initial-seeding`
  - 审计开始时 HEAD：`955e2583`
  - 审计结束时 HEAD：`2e232929`（由并行任务在审计过程中提交了原 17 个未提交改动，非本次审计操作）

---

## 1. 总体结论

代码本体的静态质量较好，但工程交付链路和治理体系存在明显硬伤。

- **能跑通的部分**：SPM 六包 1031 个测试全部通过；SwiftLint 全仓 0 违规；30 项 Gatekeeper 静态门禁在依赖就绪时全部通过。
- **跑不通或不可信的部分**：Xcode 预构建脚本在默认环境下因缺少 Python 依赖而失败，并且错误信息误导为“本地化 / 架构审计失败”；GitHub 工作流引用 10 个不存在的脚本，且依赖本机绝对路径；测试反模式门禁未接入任何 CI/Makefile 入口。
- **核心功能链路**：RAG 分块与页面 ID 不一致、同名标题 Upsert 返回过期 ID、数据库 App Group 迁移无回滚、Keychain 生产降级仍写 UserDefaults、HMAC 完整性保护不覆盖 WAL/SHM。

---

## 2. 验证基线与实测结果

### 2.1 工具链

- Swift 6.4.2
- Xcode 27.2
- SwiftLint 0.65.1
- Python 3.12.13（本机默认环境缺少 `PyYAML`）

### 2.2 实际执行并通过的检查

| 检查项 | 结果 |
|---|---|
| `make test-spm-all` | 6 个 SPM 包全部通过，共 1031 个测试，0 失败 |
| `make lint` | 1848 个文件，0 违规，0 严重问题 |
| 针对性 `xcodebuild test` | 3 个关键用例全部通过：RAGPipelineTests / KnowledgePageUpsertTests / SecurityIntegrityTests |
| Gatekeeper 30 项静态审计 | 在补齐 `PyYAML` 后 30/30 全部通过 |
| 当前 HEAD 复核 | `make lint` 0 违规；`UFPDesignSystem` 178 个测试全部通过 |

SPM 测试分布：

| 包 | 测试数 |
|---|---:|
| UFPCore | 404 |
| UFPStorage | 101 |
| UFPDesignSystem | 178 |
| ZhiYuDomain | 181 |
| ZhiYuAICore | 140 |
| ZhiYuFeatures | 27 |
| **合计** | **1031** |

### 2.3 默认环境下的失败与根因

在未补齐 `PyYAML` 的默认环境中，`xcodebuild test` 两次失败，日志中被误报为：

- `L10n 本地化合规审计 审计失败`
- `L0-L3 单向依赖架构审计 审计失败`

实际根因：

- `project.yml:106,122` 的预构建脚本固定调用系统 `python3`
- `Tools/scripts/run-quality-all-audits.py:28,35` 调用的审计脚本依赖 `PyYAML`
- 本机默认 Python 缺少 `PyYAML`
- 使用临时 `PYTHONPATH` 补齐依赖后，30 项门禁全部通过

---

## 3. 分级发现

### P0-1 Xcode 构建前门禁不可复现

**位置**：`project.yml:106,122`、`Tools/scripts/run-quality-all-audits.py:28,35`

**问题**：预构建脚本直接调用系统 `python3`，未使用项目自带的 `env/venv`，导致在缺少 `PyYAML` 的环境中 `xcodebuild` 必然失败，且错误信息误导为本地化或架构审计失败。

**影响**：开发者按常规方式执行 `xcodebuild test` 会被阻断，且难以定位真实原因。

**证据**：

- 默认环境两次失败
- 使用临时 `PYTHONPATH` 后 30/30 门禁全部通过
- `env/venv` 中存在 `PyYAML`，直接执行两个审计脚本均通过

**修复建议**：预构建脚本应调用项目 venv 的 `python3`，或将依赖 vendor 到仓库内，确保环境无关。

---

### P0-2 GitHub CI 完全不可复现

**位置**：`.github/workflows/ci.yml`、`.github/workflows/security-scan.yml`、`project.yml:9,21-47,101`

**问题**：

1. `ci.yml` 引用了 6 个不存在的脚本：
   - `Tools/CI/Build/inject_version.sh`
   - `Tools/CI/Test/check_coverage.py`
   - `Tools/CI/Test/run_unit_tests.sh`
   - `Tools/CI/Test/run_ui_tests.sh`
   - `Tools/CI/Test/run_ipad_ui_tests.sh`
   - `Tools/CI/Test/run_mac_catalyst_ui_tests.sh`

2. `security-scan.yml` 引用了 4 个不存在的脚本：
   - `Tools/Gatekeeper/Release/check_hardcoded_secrets.py`
   - `Tools/Gatekeeper/Compliance/check_localization.py`
   - `Tools/CI/Analyze/audit_spm_dependencies.py`
   - `Tools/CI/Analyze/verify_reproducible_build.sh`

3. `project.yml` 中多个开源库使用本机绝对路径，例如 `<本机绝对路径>/opensrc/swift/...`，而 GitHub 工作流只执行 `actions/checkout` 和 `xcodegen generate`，未准备这些本地包。

**影响**：GitHub Actions 在干净 Runner 上必然失败，当前仓库的 CI 不可复现，也不能作为可信门禁。

**修复建议**：

- 补齐或删除工作流中的幽灵脚本引用
- 为本地开源包提供可复现的获取方式（子模块、制品缓存或vendored 源码）
- 将本机绝对路径替换为可移植配置

---

### P0-3 RAG 分块 pageID 与实际页面 ID 不一致

**位置**：

- `Sources/Features/Knowledge/Ingest/Service/IngestService.swift:62`
- `Sources/Infrastructure/Storage/Engine/SQLiteStore.swift:103-109`
- `Sources/Infrastructure/LLM/LLMContextBuilder.swift:180`
- `Sources/Domain/RAG/KnowledgeIngestPipeline.swift:51,68,71`

**问题**：`IngestService` 在调用 `KnowledgeIngestPipeline` 前预先生成了一个 `pageID`，但 `SQLiteStore.createPage` 创建页面时会重新生成一个新的 `KnowledgePage`，其 `id` 与传入管道的 `pageID` 不一致。

**影响**：

- 分块数据被持久化在“孤儿 pageID”下
- `LLMContextBuilder` 在构建上下文时按 `chunk.pageID` 查找页面，导致导入内容无法命中正确页面
- 现有 `RAGPipelineTests/testFullRAGPipeline` 只手动同步页面级向量，不覆盖分块契约，因此没有暴露该问题

**修复建议**：

- 让 `IngestService` 使用最终持久化的 `page.id` 重建分块
- 或让 `SQLiteStore.createPage` 返回 Upsert 后的真实页面对象
- 补充断言 `chunk.pageID == page.id` 的回归测试

---

### P1-1 测试反模式门禁未接线且存在误导输出

**位置**：`Tools/CI/audit-test-anti-patterns.py`

**问题**：

- `Tests/Unit` 中检测到 146 处反模式违规，其中 106 处 Critical（92 处无断言、14 处常量断言）
- 该脚本默认退出码为 1，但 `Makefile`、GitHub、GitLab、`project.yml` 均未调用它
- `--report-only` 模式下即使发现违规，也会输出“门禁通过”，见 `audit-test-anti-patterns.py:315`

**影响**：测试质量红线形同虚设，测试数量不能反映真实保障强度。

**修复建议**：

- 将该门禁接入 `make audit` 与 CI
- 修复 `--report-only` 的成功输出逻辑
- 分阶段清理 106 处 Critical 反模式，优先补齐无断言测试

---

### P1-2 同名标题 Upsert 返回过期 ID

**位置**：

- `Sources/Infrastructure/Storage/Repositories/KnowledgePageRepository.swift:26-31,57-72`
- `Sources/Infrastructure/Storage/Engine/SQLiteStore.swift:103-109`
- `Tests/Unit/Infrastructure/KnowledgePageRepositoryUpsertTests.swift`

**问题**：仓储层按同名标题执行 Upsert 时返回真实保存后的 ID，但外层 `SQLiteStore.createPage` 忽略该返回值，仍返回最初构造的页面对象。

**影响**：同名标题覆盖后，调用方拿到一个未持久化的新 ID；导入记录、双链、后续更新或删除可能作用于错误 ID。

**修复建议**：让 `createPage` 返回 Upsert 后的真实页面对象，并补充覆盖返回值的测试。

---

### P1-3 数据库 App Group 迁移无组级回滚

**位置**：`Sources/App/Core/AppEnvironment.swift:160-175,207-223`

**问题**：迁移逻辑逐个移动主库、`-wal`、`-shm`、`-journal`，失败后仅记录日志，没有组级回滚。

**影响**：主库移动成功但伴随文件移动失败时，会留下新旧目录不一致状态，可能造成数据丢失或启动故障。

**修复建议**：引入组级事务或回滚机制，并补充“迁移中途失败”的故障注入测试。

---

### P1-4 Keychain 生产降级仍写 UserDefaults

**位置**：

- `Sources/Core/System/Security/KeychainService.swift:80-84,108-110`
- `Docs/Requirements/SOFTWARE_REQUIREMENTS_SPECIFICATION.md`（SR-08）

**问题**：`errSecMissingEntitlement` 时直接降级到 UserDefaults 存储，未按 SR-08 要求使用 `#if DEBUG` 限制。

**影响**：Release / Ad-Hoc / TestFlight 包若缺少 Keychain entitlement，令牌或数据库口令可能以明文形式落入 UserDefaults。

**修复建议**：生产包禁止降级，写入失败应直接阻断；仅在 DEBUG 构建下允许回退。

---

### P1-5 HMAC 完整性保护存在覆盖缺口

**位置**：

- `Sources/Core/System/Security/SecurityManager.swift`
- `Sources/Infrastructure/Storage/Persistence/DatabaseManager.swift:232-245`

**问题**：

- `calculateHMAC` 只哈希传入的主库文件，WAL / SHM 未纳入签名范围
- `verifyTargetIntegrity` 在 HMAC 失败但 `quick_check` 通过时会自动重新签名
- 迁移逻辑明确要求伴随文件承载未 checkpoint 的事务

**影响**：完整性声明与实际覆盖范围不匹配，存在“主库签名通过但 WAL 被篡改”的窗口。

**修复建议**：将 WAL / SHM 纳入签名或明确降级说明；重新审视自动重签策略，避免抵消防篡改目标。

---

### P2-1 SQLCipher 文档与实现不一致

**位置**：`Docs/Design/DETAILED_DESIGN.md`、`Docs/Requirements/ROADMAP.md:106`

**问题**：详细设计声称使用 SQLCipher 全盘加密，但全仓库没有 SQLCipher 集成；Roadmap 明确将静态加密列为非目标。

**影响**：安全承诺与实现不一致，容易误导后续开发或审计判断。

**修复建议**：同步文档，明确当前仅做字段级 AES-GCM，数据库文件本身未加密。

---

### P2-2 ZhiYuFeatures 物理包与架构文档漂移

**位置**：`Docs/Architecture/HIGH_LEVEL_DESIGN.md`、`Packages/ZhiYuFeatures`、`Sources/Features`

**问题**：文档宣称 L2 物理包为 ZhiYuFeatures，但该包仅有约 76 行占位代码；`Sources/Features` 仍有 300 个文件、约 58,977 行。

**影响**：架构愿景与实际实现存在明显差距。

**修复建议**：更新文档或推进真正的模块化迁移，避免“文档先进、代码落后”的假象。

---

### P2-3 覆盖率治理与红线不一致

**位置**：`AGENTS.md:73-74`、`.gitlab-ci.yml:145-158`、`Docs/Testing/COVERAGE_REPORT.md`

**问题**：

- AGENTS 要求行覆盖率 ≥95%、分支覆盖率 ≥90%
- GitLab CI 明确关闭覆盖率 instrumentation
- 现有报告主 App 基线为 63.8% / 61.5%，SPM 为 93.37%
- GitHub 的覆盖率检查脚本 `Tools/CI/Test/check_coverage.py` 不存在

**影响**：覆盖率红线既没有在 CI 中执行，也与实测数据不一致，属于治理断言失真。

**修复建议**：恢复可执行的覆盖率门禁，或将红线调整为当前真实可达成的阶段目标。

---

## 4. 已复核但不构成缺陷的高风险疑点

- **多 Vault 切换后仓储持有旧连接**：`KnowledgePageRepository` 和 `VectorDataRepository` 不持有静态 writer，均通过 `DatabaseWriterProvider` 动态读取 `DatabaseManager.shared.dbWriter`，属于正向设计。
- **Keychain 并发写入**：当前使用 `SecItemAdd + errSecDuplicateItem -> SecItemUpdate` 原子覆盖路径，避免了两步写入导致凭据丢失的问题。

---

## 5. 未验证项（如实披露）

- 未运行完整主 App 单元测试（静态声明约 8192 个 XCTest 函数），因此不能宣称“主 App 全量测试通过”；本轮只执行了 3 个针对性用例。
- 未运行 UI、性能、覆盖率与 Sonar 流水线；当前 GitLab 本身也关闭了覆盖率。
- GitHub Actions 清洁环境结论来自静态路径核验（10 个脚本缺失、本机绝对路径），未在 GitHub Runner 上实际复现。
- RAG pageID 问题目前是静态证据链，建议先补一条专门测试再定稿修复。
- 并行任务在审计过程中将原 17 个未提交改动提交为 `2e232929`。本次审计未提交、未修改业务代码；当前工作区除未跟踪的 `generated_images/` 外干净。

---

## 6. 建议修复顺序

1. **P0：修复构建环境与 CI 可复现性**
   - 让预构建脚本使用项目 venv 或 vendor 依赖
   - 补齐 / 删除 GitHub 工作流中的 10 个幽灵脚本
   - 为本地开源包提供可复现获取方案

2. **P0：修复 RAG 分块 pageID 契约**
   - 统一持久化页面 ID 与分块 ID
   - 补充 `chunk.pageID == page.id` 回归测试

3. **P1：接入门禁并补关键测试**
   - 接入 anti-pattern 门禁
   - 修复 Upsert 返回值
   - 补充迁移回滚、Keychain 生产降级、HMAC 覆盖范围测试

4. **P2：收敛文档与治理漂移**
   - 同步 SQLCipher、ZhiYuFeatures、覆盖率相关文档
   - 让声明与实现一致

---

## 7. 附：关键验证命令

```bash
# SPM 全量测试
make test-spm-all

# 全仓 SwiftLint
make lint

# 针对性 Xcode 测试（需先确保 PyYAML 可用）
xcodebuild test \
  -project ZhiYu.xcodeproj \
  -scheme ZhiYuUnitTests \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -only-testing:ZhiYuTests/RAGPipelineTests/testFullRAGPipeline \
  -only-testing:ZhiYuTests/KnowledgePageUpsertTests/testSaveSameTitlePreservesOriginalIDAndCreatedAt \
  -only-testing:ZhiYuTests/SecurityIntegrityTests/testHMACCalculationAndVerification

# 测试反模式扫描
python3 Tools/CI/audit-test-anti-patterns.py

# 使用项目 venv 执行门禁
env/venv/bin/python3 Tools/ios/check-code-localization.py
env/venv/bin/python3 Tools/ios/audit-arch-dependency.py
```

---

**报告生成**：TeleAgent 只读审计
**审计范围**：主工程 + SPM 六包 + CI/CD + 存储/RAG/安全核心链路
**当前状态**：审计完成，未修复任何业务代码

> AI生成
