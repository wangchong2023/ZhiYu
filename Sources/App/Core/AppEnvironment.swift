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
    
    private enum DatabaseCompanionSuffix {
        static let primary = ""
        static let wal = "-wal"
        static let shm = "-shm"
        static let journal = "-journal"
    }

    /// 主库与 WAL/SHM/journal 必须整体搬迁，避免遗漏已提交但未 checkpoint 的事务
    private func migrateDatabaseFiles(from source: URL, to destination: URL, fileManager: FileManager) throws {
        let suffixes = [
            DatabaseCompanionSuffix.primary,
            DatabaseCompanionSuffix.wal,
            DatabaseCompanionSuffix.shm,
            DatabaseCompanionSuffix.journal
        ]
        for suffix in suffixes {
            let sourceFile = URL(fileURLWithPath: source.path + suffix)
            let destinationFile = URL(fileURLWithPath: destination.path + suffix)
            guard fileManager.fileExists(atPath: sourceFile.path),
                  !fileManager.fileExists(atPath: destinationFile.path) else {
                continue
            }
            try fileManager.moveItem(at: sourceFile, to: destinationFile)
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

            // 新的 App Group 共享路径（若不可用，回退到沙盒路径）
            let dbURL: URL
            let baseGlobalURL: URL

            if let groupURL = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) {
                dbURL = groupURL.appendingPathComponent(AppConstants.Storage.databaseName)
                baseGlobalURL = groupURL
            } else {
                Logger.shared.warning("[AppEnvironment] App Group unavailable, falling back to sandbox path")
                dbURL = oldDbURL
                baseGlobalURL = appSupport
            }

            // 数据无缝热迁移（如果旧库存在且新库不存在）
            if fileManager.fileExists(atPath: oldDbURL.path) && !fileManager.fileExists(atPath: dbURL.path) {
                Logger.shared.info("[AppEnvironment] Performing database App Group hot migration...")
                try migrateDatabaseFiles(from: oldDbURL, to: dbURL, fileManager: fileManager)

                // 迁移关联文件 (如 global.sqlite3)
                let oldGlobal = appSupport.appendingPathComponent(AppConstants.Storage.globalDatabaseName)
                let newGlobal = baseGlobalURL.appendingPathComponent(AppConstants.Storage.globalDatabaseName)
                if fileManager.fileExists(atPath: oldGlobal.path) && !fileManager.fileExists(atPath: newGlobal.path) {
                    try migrateDatabaseFiles(from: oldGlobal, to: newGlobal, fileManager: fileManager)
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
