# 高危缺陷修复实施计划（2026-11-30 全量审计）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 修复全量代码审计二阶复核后确认的 16 条高危缺陷，消除数据丢失、认证绕过、SSRF/DoS 与配置误发风险。

**Architecture:** 按「配置与密钥 → 数据安全 → 网络与插件 → 认证 → 崩溃/DoS」五个批次推进。每批独立可编译、可测试、可回滚；先补失败用例再改实现，单批验证通过后再进入下一批。

**Tech Stack:** Swift 6（严格并发）、SwiftUI、GRDB/SQLite、JavaScriptCore、CryptoKit/Keychain、URLSession、AppAuth、XCTest。

## Global Constraints

- 审计来源：`security-check/code-review/report-20261130-090452/detail.json`；16 条高危已二阶复核确认。
- Swift 6 `complete` 严格并发：优先 `async/await`/`actor`，禁止新增锁或信号量；`@MainActor` 边界显式标注。
- L10n 强约束：禁止硬编码中文/ASCII 展示文本；新增词条写入 `Sources/Localization/Extensions/L10n+*.swift` 与对应 `.xcstrings`；禁止直接 `.tr()`。
- DesignSystem Token 强约束：禁止硬编码字号/边距/圆角/透明度。
- 去魔鬼化：禁止内联业务阈值数字/字符串，统一常量或 `L10n`。
- 分层依赖：L3→L2→L1.5→L1→L0 单向；Domain 层禁止导入 UIKit/SwiftUI。
- 注释统一简体中文；不新增无关注释。
- 未经 USER 明确授权不执行 `git commit`。
- 每批完成后必须执行：`make lint`、对应测试命令；涉及主工程编译的批次执行 `make ios`。

## 验证命令速查

- 主工程单元测试：`make test-unit`
- 指定 SPM 包测试：`make test-spm PKG=UFPStorage`（可用包：UFPCore/UFPStorage/UFPDesignSystem/ZhiYuDomain/ZhiYuAICore/ZhiYuFeatures）
- 编译 + Gatekeeper：`make ios`
- 静态审计：`make audit`
- Lint：`make lint`

---

## 批次 A：配置与密钥（Task 1–3）

### Task 1: 随包配置禁止自签名证书信任与内网后端

**Files:**
- Modify: `Sources/Resources/AppConfig.json`
- Modify: `Sources/Core/Base/Constants/AppConfig.swift:197-200`
- Test: `Tests/Unit/Core/AppConfigTests.swift`

**Root cause:** 随包 `AppConfig.json` 中 `allow_self_signed_cert: true` 且 `backend_base_url: https://192.168.0.104:30444`（RFC1918 私网），发布后所有后端请求信任自签名证书并指向内网开发机，构成中间人与错误环境风险。

**Fix:**
- [ ] Step 1: 改写随包 JSON 为生产安全值：`allow_self_signed_cert` 置 `false`；`backend_base_url` 改为发布配置提供的生产公网 HTTPS 域名，禁止 RFC1918/环回地址。若发布域由外部注入，则置空串并让 `NetworkClient` 在空值时报错（fail-closed）。
- [ ] Step 2: Release 强制关闭自签名信任，仅 DEBUG 可读取 JSON 开关：

```swift
static var allowSelfSignedCert: Bool {
#if DEBUG
    return getSecurityBool(.allowSelfSignedCert, default: false)
#else
    return false
#endif
}
```

- [ ] Step 3: 在 `Tests/Unit/Core/AppConfigTests.swift` 增加断言：Release 语义下 `AppConfig.allowSelfSignedCert == false`；`backendBaseURL` 为空或以 `https://` 开头且不含 `192.168.`/`10.`/`127.`/`localhost`。
- [ ] Step 4: CI 增加随包配置静态检查（可并入 `Tools/CI` 现有审计）：发现 `allow_self_signed_cert: true` 或私网 `backend_base_url` 即失败。
- [ ] Step 5: 验证：`make test-unit`（AppConfigTests）+ `make lint`。

**Risk/rollback:** 若生产域尚未确定，先置空并由 `NetworkClient` 显式报错，避免静默连内网；回滚仅还原 JSON 与 AppConfig 读取分支。

---

### Task 2: 模型服务器 API Key 迁出 UserDefaults 至 Keychain

**Files:**
- Modify: `Sources/Features/System/ModelManager/View/ServerConfigView.swift:143-148`
- Modify: `Sources/Features/System/ModelManager/Model/*`（`MockServerConfig` 定义处，移除 `apiKey`，新增 `credentialId`）
- Test: `Tests/Unit/Features/System/ServerConfigCredentialTests.swift`（新增）

**Root cause:** `MockServerConfig` 含 `apiKey`，经 `@Dependency(\.keyStore)`（生产为 `UserDefaultsKeyStore`）JSON 序列化写入 UserDefaults，明文落盘。

**Fix:**
- [ ] Step 1: `MockServerConfig` 删除 `apiKey`，改为 `credentialId: String?`。
- [ ] Step 2: 保存时把密钥写入 Keychain，`credentialId` 写入配置：

```swift
private func saveServers() {
    // 密钥单独入 Keychain，配置仅存 credentialId
    for server in servers where server.credentialId != nil {
        try? KeychainService.shared.store(
            key: "server.\(server.credentialId!)",
            value: pendingAPIKeys[server.id] ?? ""
        )
    }
    guard let data = try? JSONEncoder().encode(servers) else { return }
    keyStore?.set(data, forKey: Self.storageKey)
}
```

- [ ] Step 3: 读取时按 `credentialId` 从 Keychain 取钥；删除/编辑服务器时 `KeychainService.shared.delete(key:)` 同步清理。
- [ ] Step 4: 一次性迁移：首次加载若旧 JSON 含 `apiKey`，搬运至 Keychain 后立即用不含密钥的结构覆盖，清除 plist 残留。
- [ ] Step 5: 禁止在日志/Toast 输出 `baseURL`+密钥组合。
- [ ] Step 6: 验证：新增测试断言 UserDefaults 编码结果不含 `apiKey` 字段，Keychain 可读回；`make test-unit` + `make lint`。

**Risk/rollback:** 迁移需幂等；若 Keychain 写入失败，保留旧值并提示用户重新输入，不得静默丢钥。

---

### Task 3: 数据库口令 Keychain 失败时 fail-closed

**Files:**
- Modify: `Sources/Core/System/Security/SecurityManager.swift:78-150`
- Modify: 调用 `getDatabasePassphrase()` 的数据库初始化处（`Sources/Infrastructure/Storage/Persistence/*` 或 `AppEnvironment`）
- Test: `Tests/Unit/Core/SecurityManagerPassphraseTests.swift`（新增）

**Root cause:** `resolveKeyMaterial` 在 Keychain `retrieve`/`store` 抛错时返回 `generator()` 生成的临时口令且不缓存、不持久化。若此时创建了新库，下次启动真实密钥不同，库永久不可解密。

**Fix:**
- [ ] Step 1: `getDatabasePassphrase()` 改为 `throws`，区分错误码：仅 `errSecItemNotFound` 才生成并持久化；`errSecInteractionNotAllowed` 等其他错误直接抛出。
- [ ] Step 2: `resolveKeyMaterial` 增加回调分支：`onKeychainUnavailable` 抛出错误而非返回临时值。
- [ ] Step 3: 调用方在口令获取失败时**阻断数据库打开**并进入可恢复降级（提示解锁后重试），禁止用临时口令建库。
- [ ] Step 4: 验证：测试 mock 让 `retrieve` 抛 `errSecInteractionNotAllowed`，断言 `getDatabasePassphrase()` 抛错且未生成新库口令；`make test-unit` + `make ios`。

**Risk/rollback:** 签名变更会波及调用点，需一次性更新全部调用；回滚还原为非 throws 并保留旧行为。

---

## 批次 B：数据安全（Task 4–8）

### Task 4: App Group 热迁移搬迁 WAL/SHM 并校验

**Files:**
- Modify: `Sources/App/Core/AppEnvironment.swift:180-191`
- Test: `Tests/Unit/App/AppEnvironmentMigrationTests.swift`（新增）

**Root cause:** `moveItem` 仅搬主库与 global 库，遗漏 `-wal`/`-shm`，已提交但未 checkpoint 的事务丢失。

**Fix:**
- [ ] Step 1: 迁移前对旧库执行 `PRAGMA wal_checkpoint(TRUNCATE)`（若可打开）；或关闭旧连接。
- [ ] Step 2: 主库 + `-wal` + `-shm` + global 三件套整体先 copy 到临时名，全部成功后再原子 rename。
- [ ] Step 3: 迁移后 `PRAGMA integrity_check`，失败则回滚到旧路径并禁止删除旧文件。
- [ ] Step 4: 验证：构造含 WAL 的旧库，迁移后新库能读到 WAL 中已提交数据；`make test-unit` + `make ios`。

**Risk/rollback:** 迁移为破坏性操作，必须先 copy 后 rename；失败保留旧库。

---

### Task 5: 演示数据生成禁止清空非空库

**Files:**
- Modify: `Sources/Infrastructure/Storage/Utility/InitialNotebookGenerator.swift:477-481`
- Modify: `Sources/Infrastructure/Storage/Services/MaintenanceService.swift:43-91`
- Test: `Tests/Unit/Infrastructure/InitialNotebookNonDestructiveTests.swift`（新增）

**Root cause:** `persistPages` 事务开头无条件 `KnowledgePage.deleteAll`，且 `MaintenanceService.generateInitialNotebooks` 遍历所有已有笔记本逐个生成，用户点击即清空真实笔记。

**Fix:**
- [ ] Step 1: `persistPages` 增加参数 `reset: Bool = false`，仅 `reset == true` 才 `deleteAll`。
- [ ] Step 2: `generate`/`generateResearchNotebook` 入口 `guard try await store.pageCount() == 0 else { return 0 }`。
- [ ] Step 3: `MaintenanceService.generateInitialNotebooks` 仅对空笔记本生成，禁止对用户自建/非空笔记本调用；破坏性重置拆为独立入口并要求二次确认 + 先备份。
- [ ] Step 4: 验证：非空库调用 `generate` 前后页面数不变；`make test-unit` + `make ios`。

**Risk/rollback:** 若产品确需“重置演示数据”，保留显式入口，默认路径不再清空。

---

### Task 6: 备份文件加密、文件保护与排除系统备份

**Files:**
- Modify: `Sources/Infrastructure/Storage/Services/AppBackupService.swift:169-190`
- Test: `Tests/Unit/Infrastructure/AppBackupEncryptionTests.swift`（新增）

**Root cause:** `writeBackup` 将页面（含私有库已解密内容）JSON 明文写入 Documents 并进入 iCloud 系统备份。

**Fix:**
- [ ] Step 1: 序列化后对整个 Data 做 AES-GCM 加密（CryptoKit，密钥存 Keychain，`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`）。
- [ ] Step 2: 写入时设置 `.completeFileProtection`。
- [ ] Step 3: 备份目录设置 `isExcludedFromBackup = true`，或迁至 `Library/Application Support` 受保护子目录。
- [ ] Step 4: 恢复流程先解密再注入，兼容旧明文备份（一次性迁移加密后删除明文）。
- [ ] Step 5: 验证：备份文件不可被明文 JSON 解析、能正确解密还原；`make test-unit` + `make ios`。

**Risk/rollback:** 旧备份兼容必须保留；密钥丢失将导致备份不可解，需提示用户。

---

### Task 7: 重复内置笔记本删除前迁移页面

**Files:**
- Modify: `Sources/Features/Knowledge/Vault/Service/VaultDataCoordinator.swift:31-51`
- Modify: `Sources/Infrastructure/Storage/Repositories/SQLiteVaultRepository.swift:103-107`
- Test: `Tests/Unit/Features/Knowledge/VaultDedupMigrationTests.swift`（新增）

**Root cause:** 去重仅 `deleteVault` 删元数据（`VaultRecord.deleteOne`），旧库页面与物理文件成为不可达孤儿。

**Fix:**
- [ ] Step 1: 删除前读取重复库页面，合并/迁移至保留笔记本（同 `englishName` 保留第一个）。
- [ ] Step 2: 若页面无法迁移，至少同步删除对应物理库目录，避免孤儿数据。
- [ ] Step 3: 删除失败不得 `try?` 吞掉，记录日志并阻止后续清理。
- [ ] Step 4: 验证：构造两个同 `englishName` 库，去重后页面仍可在保留库访问；`make test-unit` + `make ios`。

**Risk/rollback:** 迁移涉及跨库写入，需事务化；失败回滚不做删除。

---

### Task 8: 同步拉取失败不得覆盖云端

**Files:**
- Modify: `Sources/Domain/Knowledge/AppSyncOrchestrator.swift:42-56`
- Test: `Tests/Unit/Domain/AppSyncOrchestratorFailureTests.swift`（新增）

**Root cause:** `pull()` 抛错（网络/权限）被当作“云端无数据”，直接 `push` 本地覆盖云端，造成数据丢失。

**Fix:**
- [ ] Step 1: 在 `CloudStorageProvider` 约定：云端无数据返回 `nil` 快照，拉取失败抛错。
- [ ] Step 2: `performSync` 捕获 `pull` 错误时置 `syncStatus = .error` 并抛出，绝不 `push`。
- [ ] Step 3: `push` 改为带版本/时间戳的增量 upsert（或至少保留远端快照用于恢复）。
- [ ] Step 4: 验证：mock `pull` 抛错时断言未调用 `push`；`make test-unit` + `make ios`。

**Risk/rollback:** 行为变更会影响首次同步；需保留“云端确实为空”的显式分支。

---

## 批次 C：网络与插件（Task 9–11）

### Task 9: 图片下载重定向逐跳 SSRF 校验

**Files:**
- Modify: `Sources/Infrastructure/Processors/ImageExtractor.swift:139-157`
- Test: `Tests/Unit/Infrastructure/ImageExtractorRedirectTests.swift`（新增）

**Root cause:** 注释声称不跟随重定向，但 `URLSession(configuration:)` 默认跟随；仅校验初始 URL，重定向可指向内网。

**Fix:**
- [ ] Step 1: 新增 `URLSessionTaskDelegate`，在 `willPerformHTTPRedirection` 中对目标 URL 再次 `SSRFGuard.isSafeURL`，不安全返回 `nil` 阻断。
- [ ] Step 2: 使用带 delegate 的 session；每次重定向都复校验。
- [ ] Step 3: 验证：mock 重定向到 `http://127.0.0.1` 断言被阻断；`make test-unit` + `make ios`。

**Risk/rollback:** 合法 CDN 重定向需放行公网目标；仅拦截内网/非 http(s)。

---

### Task 10: 插件网络请求重定向逐跳白名单校验

**Files:**
- Modify: `Sources/Infrastructure/Plugins/JavaScriptPlugin.swift:196`
- Modify: `Sources/Infrastructure/Plugins/PluginSandboxGateway.swift`（提供带 delegate 的 session 工厂）
- Test: `Tests/Unit/Infrastructure/PluginSandboxRedirectTests.swift`（新增）

**Root cause:** `auditFetch` 仅校验初始 URL，实际 `URLSession.shared.data(for:)` 跟随重定向，绕过域名白名单与 SSRF 防护。

**Fix:**
- [ ] Step 1: `PluginSandboxGateway` 提供专用 `URLSession`，delegate 在 `willPerformHTTPRedirection` 中对目标执行 scheme + `SSRFGuard` + `allowedDomains` 校验。
- [ ] Step 2: `JavaScriptPlugin` 网络调用改用该 session，禁止 `URLSession.shared`。
- [ ] Step 3: 验证：重定向到白名单外/内网断言被取消；`make test-unit` + `make ios`。

**Risk/rollback:** 需覆盖插件既有合法多跳场景；逐跳校验后仍允许白名单内目标。

---

### Task 11: 插件语法校验启用 Watchdog

**Files:**
- Modify: `Sources/Infrastructure/Plugins/JavaScriptPlugin.swift:31-41`
- Test: `Tests/Unit/Infrastructure/JavaScriptPluginTests.swift`（补充用例）

**Root cause:** `init` 在临时 `JSContext` 上 `evaluateScript` 未设执行时限；`PluginLoader` 为 `@MainActor`，顶层 `while(true)` 永久卡死主线程。

**Fix:**
- [ ] Step 1: `evaluateScript` 前调用已存在的 `PluginSandboxGateway.configureWatchdog(for: tempContext)`（`PluginConstants.Sandbox.jsExecutionTimeLimitSeconds = 0.5`）。
- [ ] Step 2: 超时产生异常时返回 `nil` 拒绝加载，记录日志。
- [ ] Step 3: 验证：构造顶层死循环脚本，断言 init 在 ~0.5s 内返回 nil 且主线程未卡死；`make test-unit` + `make ios`。

**Risk/rollback:** Watchdog 依赖 `JSContextGroupSetExecutionTimeLimit` 符号已存在；临时 context 丢弃即可，无需复位。

---

## 批次 D：认证与权益（Task 12–15）

### Task 12: 生物识别不可用时拒绝解锁

**Files:**
- Modify: `Sources/Infrastructure/Storage/Services/VaultStorageSecurityService.swift:85-98`
- Test: `Tests/Unit/Infrastructure/VaultSecurityBiometricTests.swift`（新增）

**Root cause:** `canEvaluatePolicy` 为 false 时直接 `return true`，硬件不支持生物识别时私有笔记本无需任何凭据即可解锁。

**Fix:**
- [ ] Step 1: `canEvaluatePolicy` 失败返回 `false`；或改用 `LAPolicy.deviceOwnerAuthentication`（密码回退）。
- [ ] Step 2: 返回枚举 `unsupported/cancelled/failed/success`，仅 `success` 解锁。
- [ ] Step 3: 未配置任何认证方式时禁用私有库锁定开关，而非默认放行。
- [ ] Step 4: 增加失败审计日志与最大尝试次数。
- [ ] Step 5: 验证：mock `canEvaluatePolicy=false` 断言解锁失败；`make test-unit` + `make ios`。

**Risk/rollback:** 无生物识别设备需提供密码回退，避免用户被锁死。

---

### Task 13: 运营商登录入口接线或禁用

**Files:**
- Modify: `Sources/Features/System/Auth/Strategy/CarrierAuthStrategy.swift:63-90`
- Modify: 启动注册处 `Sources/App/Core/AppEnvironment.swift` 或 `Sources/Platforms/iOS/Registrar/iOSPlatformRegistrar.swift`
- Modify: `Sources/Features/System/Auth/View/AuthPhonePanel.swift`（禁用态提示）
- Test: `Tests/Unit/Features/System/CarrierAuthWiringTests.swift`（新增）

**Root cause:** `initializeSDK` 生产零调用，`acquireCredentials` 恒抛 `carrierSDKNotInitialized`，主登录入口必失败。

**Fix:**
- [ ] Step 1: 若接入实体 SDK：启动阶段用注入的运营商 appKey 调用 `initializeSDK`。
- [ ] Step 2: 若暂不接入：登录面板隐藏/禁用运营商入口，展示 `L10n.Auth.carrierUnavailable`（新增词条）。
- [ ] Step 3: 移除“初始化预留”假成功路径，`fetchCarrierMaskedPhone` 未接入时明确返回 `nil`。
- [ ] Step 4: 验证：未接入时入口不可点击且有提示；接入时初始化被调用；`make test-unit` + `make ios`。

**Risk/rollback:** 以“确认未接入则禁用”为最快止损；接入后再恢复入口。

---

### Task 14: 订阅接口失败不得降级权益

**Files:**
- Modify: `Sources/Features/System/Auth/Service/TokenManager.swift:117-175`
- Test: `Tests/Unit/Features/System/TokenManagerSubscriptionTests.swift`（新增）

**Root cause:** 订阅接口抛错时静默使用 `PlanKey.free` 与 `createFreeDefault`，把 Pro 用户本地降级。

**Fix:**
- [ ] Step 1: 订阅请求成功才更新 `planKey`/配额/`FeatureGateManager`；失败直接 `return`，保留现有权益。
- [ ] Step 2: 三态结果（成功/失败/未变），失败分支不得用默认值覆盖已知值。
- [ ] Step 3: 验证：mock 订阅接口 500，断言 `AuthSession.currentUser.planKey` 保持原值；`make test-unit` + `make ios`。

**Risk/rollback:** 新用户首次无订阅时仍应得到 Free 默认，仅在“已有权益被刷新失败”时保留旧值。

---

### Task 15: 移除 Passkey 假登录（游客兜底）

**Files:**
- Modify: `Sources/Features/System/Auth/View/OverseasLoginCardView.swift:117-138`
- Test: `Tests/Unit/Features/System/PasskeyLoginTests.swift`（新增）

**Root cause:** `handlePasskeyLogin` 延时后直接 `authService.continueAsGuest()` 并提示成功，冒充 Passkey 登录。

**Fix:**
- [ ] Step 1: 移除 `continueAsGuest()` 兜底。
- [ ] Step 2: 未接入真实 Passkey 前，展示 `L10n.Auth.passkeyUnavailable` 错误提示（新增词条），不改变登录态。
- [ ] Step 3: 接入后走 `AuthenticationServices` 公钥凭证流程。
- [ ] Step 4: 验证：点击 Passkey 不产生游客登录、不提示成功；`make test-unit` + `make ios`。

**Risk/rollback:** 若产品要求保留游客入口，应做成独立“游客模式”按钮，明确语义。

---

## 批次 E：崩溃（Task 16）

### Task 16: PDF 页码范围使用安全计算

**Files:**
- Modify: `Sources/Features/Knowledge/Ingest/View/Components/PDFComponents.swift:194-202` 与 `:225-230`
- Test: `Tests/Unit/Features/Knowledge/PDFPageRangeTests.swift`（补充用例）

**Root cause:** 直接用 `start..<end` 构造 `Range`，`pageStart > pageEnd` 时 `lowerBound > upperBound` 崩溃；同文件已有 `PDFPageRangeCalculator.calculateSafeRange` 却未使用。

**Fix:**
- [ ] Step 1: 两处改为：

```swift
guard let range = PDFPageRangeCalculator.calculateSafeRange(
    pageStart: pageStart, pageEnd: pageEnd, pageCount: pdfDoc.pageCount
) else {
    // 非法范围：回退全文或提示
    content = await ingestStore.extractPDFText(from: url)
    break
}
content = await ingestStore.extractPDFText(from: url, pageRange: range)
```

- [ ] Step 2: 对 `content` 为 `var` 的上下文，用 `if let ... else { ... }` 替代 `break`。
- [ ] Step 3: 验证：`pageStart=5,pageEnd=2` 不崩溃且回退全文/提示；`make test-unit` + `make ios`。

**Risk/rollback:** 回退全文可能改变用户预期，UI 应提示范围非法。

---

## 执行顺序与门禁

1. 批次 A（Task 1–3）→ `make test-unit` + `make ios` + `make lint`
2. 批次 B（Task 4–8）→ `make test-unit` + `make ios`
3. 批次 C（Task 9–11）→ `make test-unit` + `make ios`
4. 批次 D（Task 12–15）→ `make test-unit` + `make ios`
5. 批次 E（Task 16）→ `make test-unit` + `make ios`
6. 全量收尾：`make lint` + `make audit` + `make test-unit`

## Self-Review 覆盖检查

- 16 条确认高危 → 16 个 Task 一一对应，无遗漏。
- 非安全/降级项（越狱检测、dbState、watch 占位等）不在本计划，避免范围膨胀。
- 所有涉及展示文案的修复均要求新增 L10n 词条，符合本地化红线。
- 所有涉及配置/密钥/迁移的修复均要求测试与回滚说明，符合数据安全要求。
