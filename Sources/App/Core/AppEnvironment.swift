//
//  AppEnvironment.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 应用层
//  核心职责：App 模块的 AppEnvironment 实现。
//
import SwiftUI
import UFPCore
import Observation
import UFPStorage
/// 应用程序全局环境
/// 负责协调服务初始化、生命周期管理及全局状态（Stores）持有
@Observable
@MainActor
final class AppEnvironment {
    /// 全局单例
    static let shared = AppEnvironment()
    
    // ── 核心业务状态 ──
    // 注意：Store 改为 var，延迟到 DI 注册完成后赋值。
    // 原因：Store 的 @Inject 属性首次访问时解析 DI 容器，
    //       必须保证 DI 在 Store 实例化前就绪。
    private(set) var store: AppStore!
    private(set) var ingestStore: IngestStore!
    private(set) var synthesisStore: SynthesisStore!
    let router: Router

    // ── 系统级状态 ──
    let themeManager: ThemeManager
    /// 延迟计算：LLMService.shared 内部 @Inject 依赖 DI 容器，
    /// 必须在 registerDIModules() 之后才能首次访问，故用计算属性。
    var llmService: LLMService { LLMService.shared }
    var llmConfig: LLMConfigManager   // var：init 中先赋初值，DI 就绪后重新解析

    init(startsBackgroundServices: Bool = true) {
        // ── 0. 仅初始化不依赖 DI 的 stored properties（Swift 要求在调用 self 方法前完成）──
        self.router = Router.shared
        self.themeManager = ThemeManager(keyStore: ServiceContainer.shared.resolveOptional((any KeyStoreProtocol).self)) // inject_exempt: DI 核心初始化代码
        self.llmConfig = LLMConfigManager()

        Logger.shared.info("[AppEnvironment] Starting initialization...")

        // 1. 准备底层物理存储 (@P0: 确保护航数据库在注册前就绪)
        prepareDatabase()

        // 2. 执行模块化注册 (L0 - L3) — 必须在 Store 实例化前完成
        //    Store 的 @Inject 属性首次访问时会解析 DI 容器，故 DI 必须先就绪
        registerDIModules()
        // FileSignatureRepository 已注册就绪，补齐冷启动默认库签名
        DatabaseManager.shared.syncSignatureIfReady()

        // 2.1 DI 就绪断言：验证 Store 依赖的关键服务已全部注册
        //     仅校验 ModuleRegistrar 注册的服务；Store 自注册的服务（TagStore/KnowledgeStore 等）
        //     在 :109 AppStore.init 内完成，不在此断言范围内
        // inject_exempt: AppEnvironment 是 DI 编排层，负责注册后校验
        ServiceContainer.shared.assertRegistered(
            [
                (any LoggerProtocol).self,
                (any AnyPageStoreCapabilities).self,
                (any LLMServiceProtocol).self,
                (any EmbeddingProvider).self,
                KnowledgePageManager.self,
                LinkService.self,
                IngestService.self,
                BackupService.self,
                UndoService.self,
                PerformanceService.self,
                SettingsStore.self,
                SnapshotService.self,
                VaultStorageSecurityService.self
            ],
            context: "Before Store instantiation"
        )

        // 2.2 DI 就绪后立即加载本地化语言偏好缓存（避免后续跨 actor 访问 keyStore）
        Localized.loadCachedLanguageMode()

        // 前台独立环境仅建立服务与状态，不启动后台生命周期或锁定共享容器。
        if !startsBackgroundServices {
            self.ingestStore = IngestStore()
            self.synthesisStore = SynthesisStore()
            self.store = AppStore()
            registerStoresToContainer()
            Logger.shared.info("[AppEnvironment] Foreground services initialized.")
            return
        }

        initProductionStoresAndServices()
        Logger.shared.info("[AppEnvironment] Initialization completed.")
    }

    /// 初始化生产环境 Store 实例与后续服务编排
    private func initProductionStoresAndServices() {
        // 🔒 生产路径：锁定 DI 容器，禁止 reset() 清空
        ServiceContainer.shared.markProductionChainComplete() // inject_exempt: DI 核心初始化代码

        // 2.5 DI 就绪后重新解析需要容器注入的属性
        self.llmConfig = ServiceContainer.shared.resolve(LLMConfigManager.self) // inject_exempt: DI 核心初始化代码

        // 3. DI 就绪后实例化核心 Store（@Inject 首次访问安全）
        self.ingestStore = IngestStore()
        self.synthesisStore = SynthesisStore()
        self.store = AppStore()

        // 3.1 Store 自注册断言：验证 AppStore.init 内自注册的 Store 已全部就绪
        // inject_exempt: AppEnvironment 是 DI 编排层，负责注册后校验
        ServiceContainer.shared.assertRegistered(
            [
                AppStore.self,
                SearchStore.self,
                AIWorkflowStore.self,
                AIInsightStore.self,
                TagStore.self,
                KnowledgeStore.self
            ],
            context: "After Store instantiation"
        )

        // 3.2 补充注册 AppStore.init 未覆盖的 Store（IngestStore/SynthesisStore）
        registerStoresToContainer()

        // 4. 配置全局 UI 样式与数据种子化及同步
        setupGlobalStylesAndSync()

        // 5. 审查修复 MED-6: 启动安全检查 — 越狱检测
        performSecurityCheck()

        // 6. 审计 P2-3 接线：云端合规策略 Patch 热更新（异步、fail-closed、失败不阻断启动）
        fetchCompliancePatchIfNeeded()
    }

    /// 拉取云端合规策略 Patch 并验签合并（审计 P2-3）。
    /// 未配置验签公钥或远端不可达时静默降级本地规则，不阻断启动。
    private func fetchCompliancePatchIfNeeded() {
        guard !AppConfig.compliancePublicKeyPEM.isEmpty else { return }
        Task { @MainActor in
            // inject_exempt: DI 就绪性检查——启动早期 RemoteConfig 可能尚未注册，resolveOptional 避免 fatalError
            let remoteConfig = ServiceContainer.shared.resolveOptional((any RemoteConfigCapabilities).self)
            _ = try? await remoteConfig?.fetchAndApplyCompliancePatch()
        }
    }

    /// 启动安全检查：越狱检测（审查修复 MED-6）
    /// 检测到越狱设备时记录安全警报日志，不阻断运行但标记风险状态
    private func performSecurityCheck() {
        #if os(iOS) && !targetEnvironment(simulator)
        Task { @MainActor in
            if JailbreakDetector.shared.isJailbroken() {
                Logger.shared.addLog(
                    action: .error,
                    target: "SecurityCheck",
                    details: L10n.Security.jailbreakDetected,
                    module: "Security",
                    status: .failure,
                    failureReason: L10n.Security.jailbreakFailureReason
                )
            }
        }
        #endif
    }
    
    /// 数据库伴随文件后缀常量（internal 供回归测试复用，避免测试侧重复硬编码字面量）。
    /// 语义：suffix 直接拼接到主库文件完整路径（source.path + suffix），
    /// 主库路径为 App.sqlite / global.sqlite3 → App.sqlite-wal / global.sqlite3-shm 等。
    enum DatabaseCompanionSuffix {
        static let primary = ""
        static let wal = "-wal"
        static let shm = "-shm"
        static let journal = "-journal"
        static let all = [primary, wal, shm, journal]
        static let writeProbePrefix = ".zhiyu_write_probe_"
    }

    /// 探测目录是否真实可写（macOS 无 App Group 权限的 Debug 构建下，containerURL 可能返回只读受保护路径）
    nonisolated static func isDirectoryWritable(_ directoryURL: URL, fileManager: FileManager) -> Bool {
        let probeURL = directoryURL.appendingPathComponent(DatabaseCompanionSuffix.writeProbePrefix + UUID().uuidString)
        let created = fileManager.createFile(atPath: probeURL.path, contents: Data())
        if created {
            try? fileManager.removeItem(at: probeURL)
        }
        return created
    }

    /// 当目标路径尚未存在数据库时，从可读的历史/只读源目录复制整套库文件（含 WAL/SHM/journal）
    nonisolated static func copyDatabaseFilesIfNeeded(from source: URL, to destination: URL, fileManager: FileManager) {
        let destPrimary = URL(fileURLWithPath: destination.path + DatabaseCompanionSuffix.primary)
        guard !fileManager.fileExists(atPath: destPrimary.path) else { return }

        let parent = destination.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: parent.path) {
            try? fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        }

        for suffix in DatabaseCompanionSuffix.all {
            let sourceFile = URL(fileURLWithPath: source.path + suffix)
            let destinationFile = URL(fileURLWithPath: destination.path + suffix)
            guard fileManager.fileExists(atPath: sourceFile.path),
                  !fileManager.fileExists(atPath: destinationFile.path) else {
                continue
            }
            try? fileManager.copyItem(at: sourceFile, to: destinationFile)
        }
    }

    /// 主库与 WAL/SHM/journal 必须整体搬迁，避免遗漏已提交但未 checkpoint 的事务。
    /// 审计 P1-2：组级回滚 — 任一分组（主库组或 global 库组）中途失败时，
    /// 将该分组内已搬走的文件全部移回原位，避免半迁移状态被下次启动误判为完整库。
    /// internal 可见性供回归测试直接调用（去魔鬼化常量 DatabaseCompanionSuffix 同源复用）。
    /// nonisolated static：纯文件系统操作，不触碰 AppEnvironment 实例状态；
    /// 回归测试可静态调用而无需实例化环境（避免触发 AppEnvironment.shared
    /// 生产初始化链，锁定共享 DI 容器破坏测试隔离）
    @discardableResult
    nonisolated static func migrateDatabaseFiles(from source: URL, to destination: URL, fileManager: FileManager) throws -> [(from: URL, to: URL)] {
        let suffixes = DatabaseCompanionSuffix.all
        // 记录本分组已成功搬迁的文件，用于失败时整体回滚
        var migratedFiles: [(from: URL, to: URL)] = []
        do {
            for suffix in suffixes {
                let sourceFile = URL(fileURLWithPath: source.path + suffix)
                let destinationFile = URL(fileURLWithPath: destination.path + suffix)
                guard fileManager.fileExists(atPath: sourceFile.path),
                      !fileManager.fileExists(atPath: destinationFile.path) else {
                    continue
                }
                try fileManager.moveItem(at: sourceFile, to: destinationFile)
                migratedFiles.append((from: sourceFile, to: destinationFile))
            }
            return migratedFiles
        } catch {
            Self.rollbackMigratedFiles(migratedFiles, fileManager: fileManager)
            throw error
        }
    }

    /// 审计 P1-2：将已搬迁文件逐个移回原位；回滚自身失败仅记日志（尽力而为，不再上抛）。
    /// nonisolated static：与 migrateDatabaseFiles 同理由，供回归测试与组间回滚静态调用
    nonisolated static func rollbackMigratedFiles(
        _ migratedFiles: [(from: URL, to: URL)],
        fileManager: FileManager
    ) {
        for item in migratedFiles {
            do {
                // 回滚前清理目标占位（极端情况下目标位置可能被其他进程重建）
                if fileManager.fileExists(atPath: item.to.path) {
                    try fileManager.removeItem(at: item.to)
                }
                try fileManager.moveItem(at: item.to, to: item.from)
            } catch {
                // 日志使用标识符式消息（L10n 门禁禁止 Logger 内自然语言句子）
                Logger.shared.error(
                    "DatabaseMigration_RollbackFailed: \(item.to.lastPathComponent), error: \(error)"
                )
            }
        }
    }

    /// 准备底层物理存储与数据库热迁移
    private func prepareDatabase() {
        do {
            let fileManager = FileManager.default
            // 显式存储策略必须先于路径迁移执行，避免触碰默认持久化容器。
            if let strategy = ServiceContainer.shared.resolveOptional((any DatabaseBootstrapStrategy).self) { // inject_exempt: 引导层存储策略解析
                try strategy.setup(at: DatabaseManager.shared.defaultSandboxDatabaseURL())
                return
            }
            let appGroupIdentifier = AppConstants.Storage.appGroupIdentifier

            // 旧的沙盒独立路径
            let oldDbURL = try DatabaseManager.shared.defaultSandboxDatabaseURL()
            let appSupport = oldDbURL.deletingLastPathComponent()

            // 新的 App Group 共享路径（若不可用或无写入权限，回退到沙盒/应用支持目录）
            let dbURL: URL
            let baseGlobalURL: URL

            if let groupURL = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier),
               Self.isDirectoryWritable(groupURL, fileManager: fileManager) {
                dbURL = groupURL.appendingPathComponent(AppConstants.Storage.databaseName)
                baseGlobalURL = groupURL
            } else {
                if let groupURL = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) {
                    Logger.shared.warning("[AppEnvironment] App Group container is read-only/unwritable, falling back to app support path")
                    let groupGlobal = groupURL.appendingPathComponent(AppConstants.Storage.globalDatabaseName)
                    let fallbackGlobal = appSupport.appendingPathComponent(AppConstants.Storage.globalDatabaseName)
                    Self.copyDatabaseFilesIfNeeded(from: groupGlobal, to: fallbackGlobal, fileManager: fileManager)
                    let groupPrimary = groupURL.appendingPathComponent(AppConstants.Storage.databaseName)
                    Self.copyDatabaseFilesIfNeeded(from: groupPrimary, to: oldDbURL, fileManager: fileManager)
                } else {
                    Logger.shared.warning("[AppEnvironment] App Group unavailable, falling back to sandbox path")
                }
                dbURL = oldDbURL
                baseGlobalURL = appSupport
            }

            // 数据无缝热迁移（如果旧库存在且新库不存在）
            if fileManager.fileExists(atPath: oldDbURL.path) && !fileManager.fileExists(atPath: dbURL.path) {
                Logger.shared.info("[AppEnvironment] Performing database App Group hot migration...")
                // 审计 P1-2：组级回滚 — global 库组迁移失败时，主库组已搬文件整体移回，
                // 避免"主库已在新位置、global 库仍在旧位置"的半迁移状态被下次启动误判
                var primaryMigratedFiles: [(from: URL, to: URL)] = []
                do {
                    primaryMigratedFiles = try Self.migrateDatabaseFiles(
                        from: oldDbURL,
                        to: dbURL,
                        fileManager: fileManager
                    )

                    // 迁移关联文件 (如 global.sqlite3)
                    let oldGlobal = appSupport.appendingPathComponent(AppConstants.Storage.globalDatabaseName)
                    let newGlobal = baseGlobalURL.appendingPathComponent(AppConstants.Storage.globalDatabaseName)
                    if fileManager.fileExists(atPath: oldGlobal.path) && !fileManager.fileExists(atPath: newGlobal.path) {
                        try Self.migrateDatabaseFiles(from: oldGlobal, to: newGlobal, fileManager: fileManager)
                    }
                } catch {
                    Self.rollbackMigratedFiles(primaryMigratedFiles, fileManager: fileManager)
                    throw error
                }
            }

            try PersistentDatabaseBootstrapStrategy().setup(at: dbURL)
            Logger.shared.info("[AppEnvironment] Core database ready: \(dbURL.lastPathComponent)")
        } catch {
            Logger.shared.error("[AppEnvironment] Critical: Database initialization failed", error: error)
        }
    }

    /// 注册核心依赖注入模块 (L0 - L3)
    private func registerDIModules() {
        CoreModuleRegistrar.register(in: ServiceContainer.shared) // inject_exempt: DI 核心初始化代码
        StorageModuleRegistrar.register(in: ServiceContainer.shared) // inject_exempt: DI 核心初始化代码

        // L1 插件系统
        let pluginRegistry = PluginRegistry()
        ServiceContainer.shared.register(pluginRegistry, for: PluginRegistry.self) // inject_exempt: DI 核心初始化代码

        // L2 领域模块 — 按依赖顺序：Auth → Knowledge → AI
        AuthModuleRegistrar.register(in: ServiceContainer.shared) // inject_exempt: DI 核心初始化代码
        KnowledgeModuleRegistrar.register(in: ServiceContainer.shared) // inject_exempt: DI 核心初始化代码
        AIModuleRegistrar.register(in: ServiceContainer.shared) // inject_exempt: DI 核心初始化代码

        // L3 应用模块
        AppModuleRegistrar.register(in: ServiceContainer.shared) // inject_exempt: DI 核心初始化代码
    }

    /// 补充注册 AppStore.init 未覆盖的核心 Store 到 DI 容器
    /// 注意：AppStore/SearchStore/AIWorkflowStore/AIInsightStore/TagStore/KnowledgeStore
    ///       已在 AppStore.init 内自注册，此处仅注册 IngestStore/SynthesisStore
    private func registerStoresToContainer() {
        // inject_exempt: AppEnvironment 是 DI 编排层，负责 Store 注册
        let container = ServiceContainer.shared
        container.register(self.ingestStore, for: IngestStore.self)
        container.register(self.synthesisStore, for: SynthesisStore.self)
    }

    /// 配置全局样式与数据种子化及同步
    private func setupGlobalStylesAndSync() {
        // 配置全局 UI 样式 (iOS)
        #if os(iOS)
        UIView.appearance(whenContainedInInstancesOf: [UIAlertController.self]).tintColor = UIColor(Color.appAccent)
        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithTransparentBackground()
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
        UINavigationBar.appearance().compactAppearance = navAppearance

        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithTransparentBackground()
        UITabBar.appearance().standardAppearance = tabAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabAppearance
        #endif

        // 异步触发数据种子化 (确保所有 DI 注册已完成且主线程已释放)
        Task {
            // 启动 StoreKit 2 Transaction 持久监听（审核必须项）
            StoreKitService.shared.startListening()

            // 恢复支付验证失败重试队列（App 重启后继续退避重试）
            await PaymentRetryQueue.shared.start()

            await self.store.seedDefaultContent()
            
            // 异步安全触发数据同步编排
            ServiceContainer.shared.resolve(DataCoordinator.self).sync() // inject_exempt: DI 核心初始化代码
        }
    }
    
    /// 获取平台环境信息
    /// 注意：使用 resolveOptional + NoOpAppEnvironment 安全降级，
    ///       避免测试环境中 ServiceContainer.reset() 后 resolve 崩溃（D-34 修复）
    var platformEnv: any AppEnvironmentProtocol {
        ServiceContainer.shared.resolveOptional((any AppEnvironmentProtocol).self) ?? NoOpAppEnvironment() // inject_exempt: DI 核心初始化代码
    }
}
