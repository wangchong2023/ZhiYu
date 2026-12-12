//
//  ContentView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 应用层
//  核心职责：构建 Content 界面的 UI 视图层组件。
//
import SwiftUI
import UFPCore
import Dependencies
import UFPDesignSystem
import UFPStorage

/// 应用程序根视图
/// 负责全局导航分发（Tab/SplitView）、安全遮罩及全局弹窗调度
@MainActor
struct ContentView: View {
    // MARK: - Environment & Dependencies
    @Environment(AppStore.self) var store
    @Environment(ThemeManager.self) var themeManager
    @Environment(Router.self) var router
    @Environment(AuthService.self) var authService
    @Environment(VaultService.self) var vaultService
    @Environment(AppEnvironment.self) var appEnvironment
    @Environment(SettingsStore.self) var settingsStore
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.interfaceIdiom) internal var idiom
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    
    @StateObject internal var tooltipManager = TooltipManager.shared
    @Namespace internal var heroNamespace
    @EnvironmentObject var onboardingService: OnboardingService
    @EnvironmentObject var medalService: MedalService
    
    @Inject internal var deepLinkService: DeepLinkService // inject_exempt: ObservableObject 不适合 @Dependency
    @Dependency(\.appEnvironment) internal var appEnv: any AppEnvironmentProtocol
    @Dependency(\.databaseManager) internal var databaseManager
    @Dependency(\.navigationLayoutPolicy) internal var navigationLayoutPolicy: any NavigationLayoutPolicyProtocol
    @Dependency(\.autoLoginPolicy) internal var autoLoginPolicy: any AutoLoginPolicyProtocol

    @State internal var showSidebar = false
    @State internal var splitColumnVisibility: NavigationSplitViewVisibility = .all
    /// macOS 知识库二级导航默认折叠，由统一主侧边栏承载核心入口以释放 220pt 主画布宽度
    @State internal var isKnowledgeSidebarVisible = false
    // Bug #71 修复：AuthSession 是 @Observable，@State 包装单例语义错误且不保证
    // 内部属性变化触发重绘。改为直接引用单例，@Observable 会自动追踪。
    internal var authSession = AuthSession.shared
    @State private var dbState: DatabaseState = .uninitialized
    /// 审计 P1-4：笔记本切换失败降级为内存模式时的错误信息（非 nil 即展示降级横幅）
    @State private var vaultSwitchDegradedError: String?
    /// Bug #72 修复：标记是否已尝试过自动登录，避免 onAppear 多次触发时重复登录。
    @State private var hasAttemptedAutoLogin = false

    // MARK: - Body
    var body: some View {
        @Bindable var store = store
        @Bindable var router = router
        let tintColor = themeManager.accentColor
        
        ZStack {
            // 背景层
            themeManager.pageBackground()
                .ignoresSafeArea()
            
            // 主内容层
            mainContainer(tintColor: tintColor)
                .onToggleSidebar {
                    if isCompactLayout {
                        showSidebar.toggle()
                    } else {
                        withAnimation(DesignTokens.Animation.Config.prominentSpring) {
                            splitColumnVisibility = (splitColumnVisibility == .detailOnly) ? .all : .detailOnly
                        }
                    }
                }
            
            // 数据库损坏或降级警告横幅
            VStack {
                if case .corrupted(let errorMsg) = dbState {
                    DatabaseCorruptedBanner(errorMessage: errorMsg)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .zIndex(DesignTokens.ZIndex.lockOverlay - 1)
                }
                // 审计 P1-4：切库失败降级为内存模式横幅（物理库已丢失，重启后数据丢失）
                if let degradedError = vaultSwitchDegradedError {
                    DatabaseCorruptedBanner(
                        errorMessage: degradedError,
                        message: L10n.Security.vaultSwitchDegraded
                    )
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(DesignTokens.ZIndex.lockOverlay - 1)
                }
                Spacer()
            }
            
            // iPhone / 折叠屏折叠态侧边栏抽屉层 (Compact Size Class Only)
            if showSidebar && isCompactLayout {
                sidebarOverlayLayer
            }
            
            // 全局新手引导蒙层：确保在工作台及主界面均能正常展示与交互
            OnboardingOverlay(service: onboardingService)
            
            // 全局安全锁定覆盖层：覆盖所有笔记本及工作台视图
            if store.securityService.isLocked {
                LockOverlayView()
                    .transition(AnyTransition.opacity.combined(with: .scale(scale: 1.0 * DesignTokens.Metrics.lockOverlayScaleMultiplier)))
                    .zIndex(DesignTokens.ZIndex.lockOverlay)
            }
        }
        // macOS 原生场景由 openWindow/SettingsLink 提供设置等入口，不再挂载全屏弹窗（iOS/watchOS 保留 sheet 路径）。
        .modifier(MainOverlayCoversModifier(
            idiom: idiom,
            router: router,
            store: store,
            appEnvironment: appEnvironment,
            settingsStore: settingsStore,
            onboardingService: onboardingService,
            themeManager: themeManager,
            authService: authService
        ))
        .animation(DesignTokens.Animation.Config.prominentSpring, value: authSession.isLoggedIn || authSession.isGuest)
        .animation(.easeOut(duration: DesignTokens.Animation.fastDuration), value: vaultService.selectedVaultID != nil)
        .onChange(of: horizontalSizeClass) { _, newSizeClass in
            // 折叠屏展开进入 .regular 宽屏时自动收起紧凑抽屉，避免再次折叠时抽屉残留
            if newSizeClass == .regular && showSidebar {
                showSidebar = false
            }
        }
        .environmentObject(MedalService.shared)
        .environment(\.locale, router.currentLocale)
        .onReceive(NotificationCenter.default.publisher(for: .databaseStateDidChange)) { _ in
            withAnimation(.spring()) {
                dbState = databaseManager.state
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .databaseSwitchDegraded)) { notification in
            // 审计 P1-4：切库失败已静默降级内存模式，必须显式告知用户（数据仅存内存，重启即丢）
            let url = notification.userInfo?[StorageConstants.JSONKey.url] as? URL
            let detail = url?.lastPathComponent ?? "unknown"
            withAnimation(.spring()) {
                vaultSwitchDegradedError = detail
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .userAuthExpired)) { _ in
            // 收到 Token 彻底过期失效广播，安全强制登出并清空本地状态，平滑切回登录页
            authService.logout()
        }
        .onAppear {
            // 🎬 正常应用启动时，若处于未登录状态且非游客模式，根据策略尝试恢复本地 KeyChain Token 并登录
            // Bug #72 修复：用标志位防重入，避免 onAppear 多次触发时重复登录。
            if !authSession.isLoggedIn && !authSession.isGuest && autoLoginPolicy.shouldAttemptAutoLogin && !hasAttemptedAutoLogin {
                hasAttemptedAutoLogin = true
                Task {
                    _ = await authService.tryAutoLogin()
                }
            }
            
            }
    }
    
    // MARK: - Sub-layers

    private var isCompactLayout: Bool {
        if let horizontalSizeClass {
            return horizontalSizeClass == .compact
        }
        return appEnv.screenClass == .compact
    }
    
    @ViewBuilder
    private var sidebarOverlayLayer: some View {
        Color.theme.black.opacity(DesignTokens.Colors.Opacity.dimmedOpacity)
            .ignoresSafeArea()
            .onTapGesture {
                withAnimation(DesignTokens.Animation.Config.prominentSpring) {
                    showSidebar = false
                }
            }
            .transition(.opacity)
        
        HStack {
            SidebarView(heroNamespace: heroNamespace)
                .frame(width: DesignSystem.Sidebar.width)
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius, style: .continuous))
                .shadow(color: .primary.opacity(DesignTokens.SystemOpacity.ghost), radius: DesignTokens.Spacing.shadowRadius)
                .padding(.vertical, DesignSystem.Layout.sidebarOverlayVerticalPadding)
                .padding(.leading, DesignTokens.Spacing.medium)
            Spacer()
        }
        .transition(.move(edge: .leading))
        .zIndex(DesignTokens.ZIndex.sidebarOverlay)
    }
}

#Preview {
    ContentView()
        .environment(AppStore())
        .environment(ThemeManager())
}

// MARK: - View Extension for Compatibility

extension View {
    /// 标准弹窗尺寸适配修饰符（中等内容，如用户资料、订阅计划）
    /// 在 iPad/Mac 大屏使用 `.form` 级别尺寸（约 540×680pt）
    @ViewBuilder
    func applyPresentationSizing() -> some View {
        if #available(iOS 18.0, macOS 15.0, *) {
            self.presentationSizing(.form)
        } else {
            self
                .frame(minWidth: 540, minHeight: 680)
                .presentationDetents([.large])
        }
    }

    /// 大页面弹窗尺寸适配修饰符（内容丰富页面，如插件中心、开发者设置）
    /// 在 iPad/Mac 大屏使用 `.page` 级别尺寸，充分利用可用空间
    @ViewBuilder
    func applyPagePresentationSizing() -> some View {
        if #available(iOS 18.0, macOS 15.0, *) {
            // iOS 18+ / macOS 15+ 使用 .page 撑满更大区域，比 .form 更宽更高
            applyPageSizing()
        } else {
            // iOS 17 及以下：设定足够大的最小尺寸以近似 .page 效果
            self
                .frame(minWidth: 680, minHeight: 780)
                .presentationDetents([.large])
        }
    }
    
    /// 设置页面专用的自适应宽屏弹窗尺寸修饰符
    /// - Parameter screenClass: 屏幕类型
    @ViewBuilder

    /// 应用SettingsPresentationSizing
    /// - Parameter screenClass: screenClass
    func applySettingsPresentationSizing(screenClass: ScreenClass) -> some View {
        if screenClass == .compact {
            // 手机/紧凑尺寸下，不做多余限制，让系统自动以标准半屏/全屏形式拉起
            self
        } else {
            // iPad 与 Mac 大屏下，差异化控制尺寸，为双栏左右分栏提供完美的自适应呈现空间
            // iPad 设备运行模式下：防止强设 minWidth 导致系统默认的 sheet 内容发生截断。
            if #available(iOS 18.0, *) {
                // iOS 18+ 利用 .page 级别的大宽度撑开 sheet，使其直接展开为双栏，消除多一级菜单的体验
                applyPageSizing()
            } else {
                // iOS 17 及以下低版本：为了防止内容被截断，不设大宽度 minWidth，让 NavigationSplitView 在窄屏下优雅自适应为单栏折叠
                self
                    .frame(minHeight: 650)
                    .presentationDetents([.large])
            }
        }
    }

    /// iOS 18+ `.page` 级别弹窗尺寸适配（内部共享）
    /// 统一封装 `.presentationSizing(.page) + .presentationDetents([.large])` 的重复模式。
    @available(iOS 18.0, macOS 15.0, *)
    @ViewBuilder
    fileprivate func applyPageSizing() -> some View {
        self
            .presentationSizing(.page)
            .presentationDetents([.large])
    }
}

// MARK: - 数据库异常 Banner 视图

/// 数据库损坏/降级只读内存模式的警告 Banner 组件
struct DatabaseCorruptedBanner: View {
    /// 异常错误信息
    let errorMessage: String
    /// 主警告文案（默认数据库损坏文案；审计 P1-4 切库降级场景传入专属提示）
    var message: String = L10n.Security.databaseCorrupted

    /// 状态控制：是否正在重新验证中
    @State private var isRetrying = false
    /// 状态控制：是否展示详细的报错堆栈
    @State private var showDetail = false
    /// 数据库管理器（通过 DI 注入，避免 L3 视图直接访问 L1 单例）
    @Dependency(\.databaseManager) private var databaseManager
    
    var body: some View {
        VStack(spacing: DesignTokens.SystemSpacing.element) {
            HStack(spacing: DesignTokens.SystemSpacing.medium) {
                // 安全警告图标
                Image(systemName: DesignTokens.Icons.exclamationShieldFill)
                    .font(.title3)
                    .foregroundColor(.theme.orange)
                
                VStack(alignment: .leading, spacing: DesignTokens.SystemSpacing.atomic) {
                    // 主警告文案 (从强类型本地化 L10n 中拉取)
                    Text(message)
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundColor(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    
                    // 可选折叠的物理错误堆栈详情
                    if showDetail {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundColor(.theme.red)
                            .padding(.top, DesignTokens.SystemSpacing.atomic)
                            .multilineTextAlignment(.leading)
                    }
                }
                
                Spacer()
                
                // 动作按钮组
                HStack(spacing: DesignTokens.SystemSpacing.medium) {
                    // 折叠切换按钮
                    Button(action: {
                        withAnimation {
                            showDetail.toggle()
                        }
                    }) {
                        Image(systemName: showDetail ? DesignTokens.Icons.chevronUp : DesignTokens.Icons.chevronDown)
                            .foregroundColor(.secondary)
                            .font(.caption)
                    }
                    
                    // 重新验证物理库连接按钮
                    Button(action: {
                        triggerReverification()
                    }) {
                        if isRetrying {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text(L10n.Security.retryConnection)
                                .font(.caption)
                                .fontWeight(.semibold)
                                .padding(.horizontal, DesignTokens.Spacing.medium)
                                .padding(.vertical, DesignTokens.SystemSpacing.small)
                                .background(Capsule().fill(Color.theme.orange))
                                .foregroundColor(.theme.white)
                        }
                    }
                    .disabled(isRetrying)
                }
            }
            .padding(.horizontal, DesignTokens.SystemSpacing.elementLarge)
            .padding(.vertical, DesignTokens.SystemSpacing.medium)
            .background(.ultraThinMaterial)
            .cornerRadius(DesignTokens.SystemRadius.card)
            .shadow(color: .primary.opacity(DesignTokens.Opacity.subtle), radius: 6, x: 0, y: 3)
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius)
                    .stroke(Color.theme.orange.opacity(DesignTokens.Opacity.shadow), lineWidth: DesignTokens.SystemStroke.divider)
            )
        }
        .padding(.horizontal, DesignTokens.SystemSpacing.elementLarge)
        .padding(.top, DesignTokens.SystemSpacing.element)
    }
    
    /// 触发重新挂载与完整性校验逻辑
    private func triggerReverification() {
        isRetrying = true
        Task {
            do {
                let dbURL = try databaseManager.defaultSandboxDatabaseURL()

                // 重新执行 setup 挂载物理沙盒（通过 DI 注入的 databaseManager）
                try databaseManager.setup(at: dbURL)
                Logger.shared.info("[DatabaseCorruptedBanner] Reverification succeeded! Remounted physical database.")
            } catch {
                Logger.shared.error("[DatabaseCorruptedBanner] Reverification" + " failed: \(error)", error: error)
            }
            isRetrying = false
        }
    }
}

// MARK: - 主场景全屏覆盖弹窗修饰符
/// 针对 iOS/watchOS 挂载设置、AI设置、用户中心、订阅与插件等全屏 Sheet；
/// macOS 原生场景由 openWindow/SettingsLink 提供对应入口，不在此挂载全屏弹窗。
private struct MainOverlayCoversModifier: ViewModifier {
    let idiom: InterfaceIdiom
    @Bindable var router: Router
    let store: AppStore
    let appEnvironment: AppEnvironment
    let settingsStore: SettingsStore
    let onboardingService: OnboardingService
    let themeManager: ThemeManager
    let authService: AuthService

    /// 非 macOS 平台挂载全屏设置与登录覆盖层，macOS 平台透传原内容由独立窗口承载
    func body(content: Content) -> some View {
        if idiom == .mac {
            content
        } else {
            content
                .appFullScreenCover(item: activeOverlayBinding) { route in
                    overlayDestination(for: route)
                }
        }
    }

    /// 将全局浮层状态收敛为单一可识别路由，避免多个 FullScreenCover 争抢呈现
    private var activeOverlayBinding: Binding<GlobalOverlayRoute?> {
        Binding(
            get: { router.activeGlobalOverlay },
            set: { route in
                guard let route else {
                    router.dismissGlobalOverlay()
                    return
                }
                router.presentGlobalOverlay(route)
            }
        )
    }

    /// 单一宿主按路由分派具体浮层内容与环境注入
    @ViewBuilder
    private func overlayDestination(for route: GlobalOverlayRoute) -> some View {
        switch route {
        case .settings:
            SettingsView()
                .environment(store)
                .environment(router)
                .environment(appEnvironment)
                .environment(settingsStore)
                .environmentObject(onboardingService)
                .environment(themeManager)
                .environment(\.locale, router.currentLocale)
                .preferredColorScheme(themeManager.colorSchemeMode.preferredColorScheme)
        case .aiSettings:
            NavigationStack {
                AISettingsView()
            }
            .environment(store)
            .environment(router)
            .environment(themeManager)
            .preferredColorScheme(themeManager.colorSchemeMode.preferredColorScheme)
            .applyPagePresentationSizing()
        case .profile:
            NavigationStack {
                UserProfileView()
            }
            .environment(authService)
            .globalSheetTheme()
            .applyPresentationSizing()
        case .plan:
            NavigationStack {
                SubscriptionPlanView()
            }
            .environment(authService)
            .globalSheetTheme()
            .applyPagePresentationSizing()
        case .plugins:
            NavigationStack {
                PluginCenterView()
            }
            .environment(router)
            .globalSheetTheme()
            .applyPagePresentationSizing()
        case .about:
            NavigationStack {
                AboutView()
            }
            .environment(store)
            .globalSheetTheme()
            .applyPresentationSizing()
        }
    }
}
