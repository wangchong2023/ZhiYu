# 智宇 (ZhiYu) 跨平台协议分层架构设计

**版本**：2.0  
**日期**：2026-08-04  
**状态**：已实施验证 ✅

---

## 1. 设计目标

消除业务层（Features/Domain）的平台差异硬编码，通过 **协议抽象 + DI 注入 + Registrar 分发 + 运行时 Trait** 四层机制，实现业务逻辑与平台实现的彻底解耦。

### 核心原则

> **业务层绝不使用 `#if os()` / `#if !os()` 宏。平台差异通过协议在基础设施层封装，或通过运行时 Trait 在 ViewBuilder 中分支。**

---

## 2. 平台宏策略（最终确定）

### 2.1 禁止形式（Features/Domain 层）

以下宏形式在 `Sources/Features/` 与 `Sources/Domain/` 中**绝对禁止**，由 CI 静态分析 `check-code-platform-macros.py` 硬阻断：

| 禁止形式 | 替代方案 |
|---------|---------|
| `#if os(iOS)` / `#if os(macOS)` / `#if os(watchOS)` | 运行时 Trait (`interfaceIdiom`) 或 DI 容器 |
| `#if !os(watchOS)` | `#if canImport(UIKit)` 或 `hiddenOnWatch()` modifier |
| `#elseif os()` / `#elseif !os()` | ViewBuilder 运行时分支 |
| `#if targetEnvironment(macCatalyst)` | `InterfaceIdiom.macCatalyst` 运行时判断 |

### 2.2 允许形式

| 允许形式 | 适用场景 | 说明 |
|---------|---------|------|
| `#if canImport(框架)` | 框架依赖判断 | 如 Auth Strategy 依赖 `UIKit`/`AuthenticationServices`，watchOS 无此框架 |
| `#if targetEnvironment(simulator)` | 运行环境判断 | 模拟器 vs 真机（如 Keychain 测试桩、Metal 性能差异） |
| `#if os()` 在 `Shared/Platforms/Core/Infrastructure/App` | 基础设施层 | 平台 Registrar 分发、平台特定服务实现 |

### 2.3 复合条件简化原则

复合 `#if` 条件中若包含 `os()` 判定，应优先用 `canImport` 替代：

```swift
// ❌ 旧模式 — 复合条件含 os() 判定
#if canImport(AppAuth) && !os(watchOS)
import AppAuth
#endif

// ✅ 新模式 — AppAuth 本身不支持 watchOS，canImport 已足够
#if canImport(AppAuth)
import AppAuth
#endif
```

---

## 2. 协议分层体系

### 2.1 三层协议架构

```mermaid
graph TD
    subgraph "L2-L3 业务调用层"
        FEAT["Features 层 (208 文件)"]
        SHARED["Shared UI 层"]
    end

    subgraph "L0 协议定义层 (Core/Base/Protocols/)"
        DEV["DeviceInfoProtocol<br/>systemVersion / deviceModel / deviceName / deviceId / screenHeight"]
        URL["URLOpenerProtocol<br/>open(URL) async"]
        SHARE["ShareSheetProtocol<br/>presentShareSheet(items:)"]
        PASTE["PasteboardProtocol<br/>copy/paste string"]
        HAPTIC["HapticProtocol<br/>play feedback"]
    end

    subgraph "Platforms 平台实现层"
        subgraph "iOS"
            iOS_SVC["iOSDeviceInfoService<br/>iOSURLOpenerService<br/>iOSShareSheetService"]
            iOS_REG["iOSPlatformRegistrar"]
        end
        subgraph "macOS"
            MAC_SVC["MacDeviceInfoService<br/>MacURLOpenerService<br/>MacShareSheetService"]
            MAC_REG["MacPlatformRegistrar"]
        end
        subgraph "watchOS"
            WATCH_SVC["WatchDeviceInfoService<br/>WatchURLOpenerService<br/>WatchShareSheetService"]
            WATCH_REG["WatchPlatformRegistrar"]
        end
    end

    subgraph "L0 DI 容器"
        SC["ServiceContainer<br/>register / resolve"]
    end

    FEAT -->|"@Dependency(\\.deviceInfo)"| DEV
    SHARED -->|"PlatformModifiers<br/>adaptiveListStyle()"| SC
    DEV -.->|"register"| SC
    URL -.->|"register"| SC
    SHARE -.->|"register"| SC
    PASTE -.->|"register"| SC

    iOS_REG -->|"registerServices(in:)"| SC
    MAC_REG -->|"registerServices(in:)"| SC
    WATCH_REG -->|"registerServices(in:)"| SC

    iOS_SVC -->|"implements"| DEV
    iOS_SVC -->|"implements"| URL
    iOS_SVC -->|"implements"| SHARE
    MAC_SVC -->|"implements"| DEV
    MAC_SVC -->|"implements"| URL
    MAC_SVC -->|"implements"| SHARE
    WATCH_SVC -->|"implements"| DEV
    WATCH_SVC -->|"implements"| URL
    WATCH_SVC -->|"implements"| SHARE
```

### 2.2 协议清单

| 协议 | 路径 | 能力 | 平台实现（各 3 个） |
|------|------|------|------------------|
| `DeviceInfoProtocol` | `Core/Base/Protocols/` | `systemVersion`、`deviceModel`、`deviceName`、`deviceId`、`screenHeight` | `iOSDeviceInfoService` / `MacDeviceInfoService` / `WatchDeviceInfoService` |
| `URLOpenerProtocol` | `Core/Base/Protocols/` | `@MainActor func open(_ url: URL) async` | `iOSURLOpenerService` / `MacURLOpenerService` / `WatchURLOpenerService` |
| `ShareSheetProtocol` | `Core/Base/Protocols/` | `@MainActor func presentShareSheet(items: [Any]) async` | `iOSShareSheetService` / `MacShareSheetService` / `WatchShareSheetService` |
| `PasteboardProtocol` | `Core/Base/Protocols/` | 剪贴板读写（`AnyObject` 继承支持 mutation） | 各平台实现 |
| `KeyStoreProtocol` | `Core/Base/Protocols/` | 🆕 键值存储抽象（bool/string/data/integer/double/set/remove） | `UserDefaultsKeyStore` |

> 共 **5 个 L0 协议** + **13 个实现** + **3 个 Registrar**

---

## 3. DI 分发模式：PlatformRegistrar

### 3.1 传统方式 ❌

```swift
// 15 个分散的 #if os 块，散落在各处
#if os(iOS)
ServiceContainer.shared.register(DeviceInfoProtocol.self) { iOSDeviceInfoService() }
#endif
#if os(macOS)
ServiceContainer.shared.register(DeviceInfoProtocol.self) { MacDeviceInfoService() }
#endif
#if os(watchOS)
ServiceContainer.shared.register(DeviceInfoProtocol.self) { WatchDeviceInfoService() }
#endif
// ... 每个协议 3 个分支，4 个协议 = 12 个 #if os 块
```

### 3.2 Registrar 模式 ✅

```swift
// CoreModuleRegistrar 中：单一分发点
#if os(macOS)
MacPlatformRegistrar.registerServices(in: container)
#elseif os(watchOS)
WatchPlatformRegistrar.registerServices(in: container)
#else
iOSPlatformRegistrar.registerServices(in: container)
#endif
```

**各平台 Registrar 示例**（`Platforms/iOS/Registrar/iOSPlatformRegistrar.swift`）：
```swift
struct iOSPlatformRegistrar {
    static func registerServices(in container: ServiceContainer) {
        container.register(DeviceInfoProtocol.self) { iOSDeviceInfoService() }
        container.register(URLOpenerProtocol.self) { iOSURLOpenerService() }
        container.register(ShareSheetProtocol.self) { iOSShareSheetService() }
    }
}
```

**优势**：
- 每个平台的注册逻辑集中在一个文件中
- 新增平台能力时只需修改一个 Registrar
- 测试时可按平台精确 Mock

---

## 4. #if os() 宏协议化实战

### 4.1 问题规模演进

| 阶段 | Features/Domain 层 #if os() 数 | 变化 |
|------|------------------------------|------|
| 原始审计 | **46 处** | — |
| Phase 1 协议化 | **19 处** | -27 (-59%) |
| Phase 2 UI 组件化 | **10 处** | -9 |
| Phase 3 watchOS Trait 化 | **2 处** | -8 |
| **Phase 4 彻底清零** | **0 处** | **-46 (-100%)** ✅ |

### 4.2 Phase 4 彻底清零（2026-08-04）

最终阶段消除剩余 47 处 `#if !os(` + 2 处 `#if os(watchOS)` + 1 处 `#if targetEnvironment(macCatalyst)` + 1 处复合条件，按 5 类方案处理：

| 类型 | 处理数 | 替代方案 |
|------|--------|---------|
| View modifier 语义化 | 20+ | `PlatformModifiers`（`insetGroupedListStyleIfIOS()` / `segmentedPickerStyleIfAvailable()` / `skipOnWatch {}` / `hiddenOnWatch()` 等） |
| ViewBuilder 运行时分支 | 6 | `@Environment(\.interfaceIdiom) private var idiom` + `if idiom == .watch { ... } else { ... }` |
| 业务逻辑 DI 容器 | 12 | 移除宏包裹，依赖 `WatchPlatformRegistrar` 不注册 watchOS 不支持的服务 |
| 框架依赖 canImport | 8 | `#if canImport(UIKit)` 替代 `#if !os(watchOS)` |
| Mac Catalyst 运行时判断 | 1 | `InterfaceIdiom.macCatalyst` 替代 `#if targetEnvironment(macCatalyst)` |
| 复合条件简化 | 1 | `#if canImport(AppAuth)` 替代 `#if canImport(AppAuth) && !os(watchOS)` |

### 4.3 历史阶段消除明细

| 类型 | 消除数 | 方案 |
|------|--------|------|
| 系统 API（DeviceInfo/URLOpener/ShareSheet/Pasteboard） | 27 | 4 个新协议 + 12 个平台实现 |
| View 层 UI 差异（ListStyle/Keyboard/Navigation） | 6 | `PlatformModifiers` View extension |
| watchOS 结构性差异（NavigationStack/TabView） | 8 | 运行时 Trait `interfaceIdiom` + ViewBuilder 分支 |

### 4.4 CI 静态分析增强

`check-code-platform-macros.py` 正则漏洞修复，新增对以下形式的检测：

- `#if !os(` 反向判定
- `#elseif os()` / `#elseif !os()` 链式分支
- `#if targetEnvironment(macCatalyst)` Catalyst 判定
- 复合条件中嵌入 `os()` 判定（如 `canImport(X) && !os(watchOS)`）

该脚本已集成至 `Tools/ci/run-code-static-analysis.sh` 静态分析流水线，任一违规即熔断构建。

---

## 5. PlatformTraits 体系（运行时 Trait）

业务层通过 `@Environment` 注入运行时 Trait，在 ViewBuilder 中执行平台分支，**无需任何 `#if os()` 宏**。

### 5.1 四个核心 Trait

| Trait | 类型 | 说明 |
|-------|------|------|
| `interfaceIdiom` | `InterfaceIdiom` (enum) | `.phone` / `.pad` / `.mac` / `.macCatalyst` / `.watch` / `.tv` |
| `prefersTabNavigation` | `Bool` | iPad/Mac 偏好 TabView，iPhone/watch 偏好 NavigationStack |
| `supportsTouch` | `Bool` | iPhone/iPad/watch 支持触摸，Mac/Catalyst 不支持 |
| `supportsFullScreenImmersive` | `Bool` | iPhone/iPad 支持全屏沉浸，watch/Mac 不支持 |

### 5.2 使用示例

```swift
@MainActor
struct AdaptiveNavigationView: View {
    @Environment(\.interfaceIdiom) private var idiom
    @Environment(\.prefersTabNavigation) private var prefersTab

    var body: some View {
        if idiom == .watch {
            WatchCompactLayout()
        } else if prefersTab {
            TabView { ... }
        } else {
            NavigationStack { ... }
        }
    }
}
```

### 5.3 Mac Catalyst 运行时判断

```swift
// ❌ 旧模式 — 编译期宏
#if targetEnvironment(macCatalyst)
let isCatalyst = true
#endif

// ✅ 新模式 — 运行时 Trait
@Environment(\.interfaceIdiom) private var idiom
let isCatalyst = (idiom == .macCatalyst)
```

---

## 6. PlatformModifiers 体系

业务层 View 代码中的平台差异通过语义化 View Extension 消除：

```swift
// ❌ 旧模式
#if !os(watchOS)
    .listStyle(.sidebar)
#endif

// ✅ 新模式
    .adaptiveListStyle()
```

### 6.1 已实现的 PlatformModifiers（20+）

| Modifier | 作用 | 定义位置 |
|----------|------|---------|
| `adaptiveListStyle()` | iOS/macOS 侧边栏样式，watchOS 跳过 | `PlatformModifiers.swift` |
| `adaptiveNumberPadKeyboard()` | iOS 数字键盘，其他平台跳过 | `PlatformModifiers.swift` |
| `adaptiveTextEditorFont()` | 各平台合适的编辑器字体 | `PlatformModifiers.swift` |
| `adaptiveFullScreenImmersive()` | 全屏沉浸模式适配 | `PlatformModifiers.swift` |
| `keyboardDismissOnTapIfAvailable()` | iOS 键盘手势关闭 | `PlatformModifiers.swift` |
| `onHoverIfAvailable()` | macOS hover 效果 | `PlatformModifiers.swift` |
| `hiddenOnWatch()` | watchOS 隐藏 | `PlatformModifiers.swift` |
| `visibleOniOSOrMac()` | 非手表平台显示 | `PlatformModifiers.swift` |
| `insetGroupedListStyleIfIOS()` | iOS 专属 inset grouped 样式 | `PlatformModifiers.swift` |
| `segmentedPickerStyleIfAvailable()` | iOS/macOS 分段选择器 | `PlatformModifiers.swift` |
| `inlineNavigationBarTitleIfAvailable()` | iOS 内联导航标题 | `PlatformModifiers.swift` |
| `toolbarIfNotWatchOS()` | 非手表平台工具栏 | `PlatformModifiers.swift` |
| `adaptiveSidebarListStyle()` | macOS 自动 `.sidebar` | `PlatformModifiers.swift` |
| `skipOnWatch { $0.keyboardType(.numberPad) }` | watch 上安全跳过闭包 | `PlatformModifiers.swift` |
| `navigationStackIfAvailable()` | iOS 16+ NavigationStack | `PlatformModifiers.swift` |
| `searchableIfAvailable()` | iOS/macOS 搜索栏 | `PlatformModifiers.swift` |
| `symbolRenderingModeIfAvailable()` | SF Symbol 多色渲染 | `PlatformModifiers.swift` |
| `scrollDismissesKeyboardIfAvailable()` | iOS 16+ 滚动收键盘 | `PlatformModifiers.swift` |
| `presentationDetentsIfIOS()` | iOS 16+ sheet detents | `PlatformModifiers.swift` |
| `boldIfAvailable()` | macOS 12+ 加粗 | `PlatformModifiers.swift` |

> **位置**：`Sources/Shared/UIComponents/Modifiers/PlatformModifiers.swift`

### 6.2 skipOnWatch 闭包模式

对于无法用单一 modifier 表达的平台差异，使用 `skipOnWatch` 闭包安全包裹：

```swift
// ❌ 旧模式
#if !os(watchOS)
TextField("输入", text: $text)
    .keyboardType(.numberPad)
#endif

// ✅ 新模式
TextField("输入", text: $text)
    .skipOnWatch { $0.keyboardType(.numberPad) }
```

---

## 7. 业务层使用模式

```swift
// L2 Features 层 View
@MainActor
struct SettingsView: View {
    // 协议注入：无需 import 任何平台框架
    @Dependency(\.deviceInfo) private var deviceInfo: any DeviceInfoProtocol
    @Inject private var urlOpener: any URLOpenerProtocol
    @Inject private var shareSheet: any ShareSheetProtocol

    var body: some View {
        List {
            Text("系统版本: \(deviceInfo.systemVersion)")
            Text("设备型号: \(deviceInfo.deviceModel)")

            Button("打开官网") {
                Task { await urlOpener.open(AppConstants.URLs.officialSite) }
            }

            Button("分享") {
                Task { await shareSheet.presentShareSheet(items: ["分享内容"]) }
            }
        }
        .adaptiveListStyle()          // 平台自适应
        .keyboardDismissOnTapIfAvailable()
    }
}
```

---

## 8. CI 门禁体系

为防止平台宏问题回退，配置以下自动化检测：

| 脚本 | 检测内容 | 阻断条件 |
|------|---------|---------|
| `check-code-platform-macros.py` | Features/Domain 层 `#if os()` / `#if !os()` / `#elseif os()` / `#if targetEnvironment(macCatalyst)` 宏 | 发现新增即阻断 |
| `audit-code-magic-strings.py` | 硬编码 URL / UserDefaults key | 发现即阻断 |
| `check-code-file-headers.py` | 文件层级标注完整性 | 缺失 `系统层级` 即阻断 |

**`check-code-platform-macros.py` 检测范围（v2.0 增强）**：
- `#if os(` 正向判定
- `#if !os(` 反向判定
- `#elseif os(` / `#elseif !os(` 链式分支
- `#if targetEnvironment(macCatalyst)` Catalyst 判定
- 复合条件中嵌入 `os()` 判定（启发式正则）

**运行方式**：
```bash
# 单脚本运行
python3 Tools/ios/check-code-platform-macros.py

# 全量 CI 静态分析（15 项并行）
bash Tools/ci/run-code-static-analysis.sh
```

---

## 9. 最佳实践

### ✅ DO

- 在 `Core/Base/Protocols/` 定义平台能力协议
- 在 `Platforms/{platform}/Services/` 实现协议
- 在 `Platforms/{platform}/Registrar/` 统一注册
- 业务层通过 `@Inject var service: any Protocol` 注入
- View 层使用 `PlatformModifiers` 语义化 modifier
- ViewBuilder 分支使用 `@Environment(\.interfaceIdiom)` 运行时 Trait
- 框架依赖判断使用 `#if canImport(框架)`
- 新增协议前检查是否可复用已有协议

### ❌ DON'T

- 在 Features/Domain 层使用 `#if os()` / `#if !os()` 宏
- 在 Features/Domain 层使用 `#if targetEnvironment(macCatalyst)` 宏
- 在复合条件中嵌入 `os()` 判定（用 `canImport` 替代）
- 在业务层直接 `import UIKit` / `import AppKit`
- 在 View 中硬编码平台特定 API 调用
- 在协议中暴露平台特定类型（用 `Any` 或泛型替代）
- 跳过 CI Gatekeeper 检查

---

## 10. 场景级平台收敛（AppSceneBuilder + UserProfileMenu Mac 化）

### 10.1 AppSceneBuilder：场景根分发点

平台差异在场景（Scene）层面同样需要收敛。`Sources/App/Scenes/AppSceneBuilder.swift` 是**唯一 `#if os` 三平台场景分发点**，业务层 `ZhiYuApp.body` 仅调用它：

```swift
@MainActor
enum AppSceneBuilder {
    static func root(...) -> some Scene {
        #if os(macOS)
        MacSceneBuilder.main(...)      // 主窗口 + 环境注入 + MacMenuCommands
        MacSceneBuilder.settings()     // 原生 Settings 窗口
        MacSceneBuilder.windows()      // profile / plan / plugins / notebook-hub 辅助窗口
        #else
        iOSSceneBuilder.main(...)
        #endif
    }
}
```

macOS 分支进一步由 `MacSceneBuilder`（`Sources/Platforms/macOS/Scenes/MacSceneBuilder.swift`）组合三组 scene，环境注入抽取为公共 `SceneEnvironmentInjection` ViewModifier，两平台共用。

### 10.2 UserProfileMenu 的 macOS 分支

`UserProfileMenu`（`Sources/Shared/UIComponents/Menus/UserProfileMenu.swift`）针对 macOS 采用原生 `Menu` + 辅助窗口，替代 iOS 的 sheet 派发：

| 菜单项 | iOS/iPadOS | macOS |
|--------|-----------|-------|
| 个人资料 | `router.isShowingProfileSheet = true` | `openWindow(id: "profile")` |
| 设置 | `router.isShowingSettingsSheet = true` | **`SettingsLink`（原生 Settings 场景）** |
| 订阅计划 | `router.isShowingPlanSheet = true` | `openWindow(id: "plan")` |
| 插件中心 | `router.isShowingPluginsSheet = true` | `openWindow(id: "plugins")` |
| AI 设置 | `router.isShowingAISettingsSheet = true` | 并入 Settings 的 AI Section（无独立入口） |
| 退出 | `authService.logout()` | `authService.logout()` |

**登录态守卫**：辅助窗口入口统一通过纯函数 `UserProfileMenu.canOpenAuxWindow(isLoggedIn:isGuest:)` 守卫（`isLoggedIn || isGuest`），抽为纯函数便于跨平台单测断言。

---

## 11. 相关文档

- [`LAYERING_L0_L3.md`](./LAYERING_L0_L3.md) — 严格分层规范与 8 条红线
- [`HIGH_LEVEL_DESIGN.md`](./HIGH_LEVEL_DESIGN.md) — 概要设计 v2.1
- [`implementation-patterns.md`](../Guides/implementation-patterns.md) — 实现模式参考
- [审计报告](../../Tools/Audit/ZhiYu_Codebase_Audit_2026-06-22.md) — 全量代码审计（P0/P1 清零）

## 宽画布响应式 Trait（`isWideCanvas`）与分栏桥接约定

- **运行时 Trait**：[PlatformTraits.swift](file:///Users/constantine/Documents/work/code/projects/ZhiYu/Sources/Shared/Platforms/Adaptor/PlatformTraits.swift) 暴露 `@Environment(\.isWideCanvas)`（底层纯函数 `isWideCanvasLayout(idiom:isCompactWidth:)`），替代业务层硬编码 `idiom == .mac` 或 `#if os(macOS)`。针对折叠屏设备（如 `iPhone Duo`），`PrefersTabNavigationKey` 与 `isWideCanvasLayout` 需响应 `horizontalSizeClass != .compact`，不再将 `.iPhone` 静态锁定为窄屏单栏。
- **拖拽分栏降级**：[AdaptiveSplitPane.swift](file:///Users/constantine/Documents/work/code/projects/ZhiYu/Sources/Shared/UIComponents/Layout/AdaptiveSplitPane.swift) 在 macOS 启用可拖拽分隔条并按强类型 Key 持久化栏宽；在 iPadOS 与折叠屏展开态（`.regular` 宽画布）下自动退化为触控友好的固定比例 `HStack + Divider`。
- **拖拽导入兼容**：`IngestView` 使用跨平台 `.dropDestination(for: URL.self)`，同时支持 macOS Finder 与 iPadOS / 折叠屏文件 App 分屏拖入。
