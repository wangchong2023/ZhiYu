//
//  LLMSettingsView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：构建 LLMSettings 界面的 UI 视图层组件。
//
import SwiftUI
import UFPDesignSystem

// MARK: - LLM Settings View
@MainActor
struct LLMSettingsView: View {
    @Environment(AppStore.self) var store
    @Environment(ThemeManager.self) var themeManager
    @Environment(Router.self) var router
    @EnvironmentObject var llmService: LLMService
    @Environment(LLMConfigManager.self) var config
    @State private var testing = false
    @State private var testResult: TestResult?
    @State private var showAPIKey = false
    @State private var isProvidersExpanded = true  // 默认展开方便用户直观查看与切换提供商
    @State private var isCustomModelInput = false  // 非自定义提供商下是否切为手动输入模式
    @State private var showAlert = false
    @State private var alertMessage = ""
    
    enum TestResult {
        case success(latency: Int, streamOK: Bool, streamTested: Bool)
        case failure(code: String, message: String, latency: Int?, streamTested: Bool)
    }
    
    var body: some View {
        @Bindable var config = config
        // swiftlint:disable:next redundant_discardable_let
        let _ = (showAPIKey, isProvidersExpanded)
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.large) {
                serviceStatusSection
                providerSection
                validationSection
            }
            .padding(.horizontal, DesignTokens.Spacing.giant)
            .padding(.vertical, DesignTokens.Spacing.medium)
        }
        .alert(L10n.Common.configureAI, isPresented: $showAlert) {
            Button(L10n.Common.ok, role: .cancel) { }
        } message: {
            Text(alertMessage)
        }
    }

    // MARK: - 服务状态

    private var serviceStatusSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            sectionHeader(L10n.AI.LLM.serviceStatus)

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                Toggle(isOn: Binding(
                    get: { config.isEnabled },
                    set: { newValue in
                        if newValue {
                            let validation = config.provider.validateAPIKeyFormat(config.apiKey)
                            if !validation.isValid {
                                HapticFeedback.shared.trigger(.error)
                                alertMessage = validation.message ?? L10n.AI.LLM.Error.notConfigured
                                showAlert = true
                                return
                            }
                            if config.provider == .custom && config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                HapticFeedback.shared.trigger(.error)
                                alertMessage = L10n.AI.LLM.Error.invalidURL
                                showAlert = true
                                return
                            }
                        }
                        config.isEnabled = newValue
                    }
                )) {
                    Label(L10n.AI.LLM.enableAssistant, systemImage: DesignTokens.Icons.sparkles)
                        .foregroundStyle(.appText)
                }
                .tint(.appAccent)

                Toggle(isOn: Binding(
                    get: { config.autoScan && config.autoRefactor },
                    set: { newValue in
                        if newValue {
                            if !config.isEnabled {
                                HapticFeedback.shared.trigger(.error)
                                alertMessage = L10n.AI.LLM.Error.notConfigured
                                showAlert = true
                                return
                            }
                            let validation = config.provider.validateAPIKeyFormat(config.apiKey)
                            if !validation.isValid {
                                HapticFeedback.shared.trigger(.error)
                                alertMessage = validation.message ?? L10n.AI.LLM.Error.notConfigured
                                showAlert = true
                                return
                            }
                        }
                        config.autoScan = newValue
                        config.autoRefactor = newValue
                    }
                )) {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.tiny) {
                        Text(L10n.AI.OnDevice.assistMode)
                            .font(.body.bold())
                            .foregroundStyle(.appText)
                        Text(L10n.AI.OnDevice.assistDesc)
                            .font(.caption)
                            .foregroundStyle(.appText.opacity(DesignTokens.Colors.subtleOpacity))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, DesignTokens.Spacing.tiny)
                }
                .tint(.appAccent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle(
                horizontalPadding: DesignTokens.Spacing.standardPadding,
                verticalPadding: DesignTokens.Spacing.standardPadding
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(FeatureConstants.AccessibilityID.llmServiceStatusCard)
        }
    }

    // MARK: - 提供商配置

    private var providerSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            HStack {
                Text(L10n.AI.LLM.providerConfig)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.appText)
                Spacer()
                Button(action: {
                    testResult = nil
                    config.provider = .deepSeek
                    isCustomModelInput = false
                }) {
                    Text(L10n.Common.reset)
                        .font(.caption)
                        .foregroundStyle(.appAccent)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, DesignTokens.Spacing.small)

            VStack(alignment: .leading, spacing: 0) {
                DisclosureGroup(isExpanded: $isProvidersExpanded) {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                        ForEach(LLMProvider.allCases) { provider in
                            Button(action: {
                                testResult = nil
                                config.provider = provider
                                isCustomModelInput = false
                                if !provider.suggestedModels.contains(config.model) {
                                    config.model = provider.defaultModel
                                }
                            }) {
                                HStack {
                                    Image(systemName: provider.icon)
                                        .frame(width: DesignTokens.Spacing.titleIconSize, alignment: .center)
                                        .foregroundStyle(config.provider == provider ? .appAccent : .appSecondary)
                                    Text(provider.displayName)
                                        .foregroundStyle(.appText)
                                    Spacer()
                                    if config.provider == provider {
                                        Image(systemName: DesignTokens.Icons.check)
                                            .font(.body.bold())
                                            .foregroundStyle(.appAccent)
                                    }
                                }
                                .padding(.vertical, DesignTokens.Spacing.tiny)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        Divider()
                            .padding(.vertical, DesignTokens.Spacing.small)

                        // 联动参数配置块
                        configurationContent
                    }
                    .padding(.top, DesignTokens.Spacing.small)
                } label: {
                    HStack {
                        Label(L10n.AI.LLM.Provider.title, systemImage: DesignTokens.Icons.cpuOutline)
                            .foregroundStyle(.appText)
                        Spacer()
                        Text(config.provider.displayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.appAccent)
                    }
                }
            }
            .cardStyle(
                horizontalPadding: DesignTokens.Spacing.standardPadding,
                verticalPadding: DesignTokens.Spacing.standardPadding
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(FeatureConstants.AccessibilityID.llmProviderConfigCard)

            Text(L10n.AI.LLM.info.localKey)
                .font(.caption)
                .foregroundStyle(.appSecondary)
                .padding(.horizontal, DesignTokens.Spacing.small)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 连通性测试

    private var validationSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            sectionHeader(L10n.AI.LLM.validation)

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                Button(action: testConnection) {
                    HStack {
                        if testing {
                            ProgressView()
                                .tint(.appAccent)
                        } else {
                            Image(systemName: DesignTokens.Icons.bolt)
                                .foregroundStyle(.appAccent)
                        }
                        Text(testing ? L10n.AI.LLM.testing : L10n.AI.LLM.testConnection)
                            .foregroundStyle(.appText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(testing || config.apiKey.isEmpty || (config.provider == .custom && config.baseURL.isEmpty))
                .opacity(config.apiKey.isEmpty ? DesignTokens.Opacity.soft : 1.0)

                if let result = testResult {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                        switch result {
                        case .success(let latency, _, _):
                            HStack {
                                Image(systemName: DesignTokens.Icons.checkCircle)
                                    .foregroundStyle(Color.theme.green)
                                Text(L10n.AI.OnDevice.connected)
                                    .font(.subheadline.bold())
                                    .foregroundStyle(Color.theme.green)
                                Spacer()
                                latencyText(latency)
                            }
                        case .failure(let code, let message, let latency, _):
                            HStack(alignment: .top) {
                                Image(systemName: DesignTokens.Icons.errorCircle)
                                    .foregroundStyle(Color.theme.red)
                                VStack(alignment: .leading, spacing: DesignTokens.Spacing.tiny) {
                                    Text(L10n.AI.OnDevice.errorFormat("\(code)"))
                                        .font(.subheadline.bold())
                                    Text(message)
                                        .font(.caption)
                                        .foregroundStyle(.appSecondary)
                                }
                                Spacer()
                                if let latency = latency {
                                    latencyText(latency)
                                }
                            }
                        }
                    }
                    .padding(.vertical, DesignTokens.Spacing.tiny)
                }
            }
            .cardStyle(
                horizontalPadding: DesignTokens.Spacing.standardPadding,
                verticalPadding: DesignTokens.Spacing.standardPadding
            )
        }
    }

    /// 区块标题头样式，与「大模型策略」页保持一致
    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.appText)
            .padding(.horizontal, DesignTokens.Spacing.small)
    }

    /// 配置内容视图（API Key / Base URL / Model 选择与编辑）
    private var configurationContent: some View {
        @Bindable var config = config
        let validation = config.provider.validateAPIKeyFormat(config.apiKey)
        
        return VStack(spacing: DesignTokens.Spacing.wide) {
            // API Key
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.tightPadding) {
                HStack {
                    Text(L10n.AI.LLM.apiKey)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.appSecondary)
                    Spacer()
                    if !config.apiKey.isEmpty, let msg = validation.message, !validation.isValid {
                        Text(msg)
                            .font(.caption2)
                            .foregroundStyle(Color.appAlert)
                    }
                }
                APIKeyInputField(
                    placeholder: config.provider.apiKeyPlaceholder,
                    text: $config.apiKey,
                    isShown: $showAPIKey,
                    isValid: validation.isValid
                )
            }
            
            // Base URL (仅自定义 API 模式下展示可编辑输入框，官方厂商使用内置标准服务网关)
            if config.provider == .custom {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.tightPadding) {
                    Text(L10n.AI.LLM.apiAddress)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.appSecondary)
                    monospacedTextField(FeatureConstants.Placeholder.apiBaseURL, text: $config.baseURL, keyboardType: .url)
                }
            }
            
            // Model (非自定义模式呈现 Picker 下拉菜单，自定义模式或手动模式呈现 TextField)
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.tightPadding) {
                HStack {
                    Text(L10n.AI.LLM.model)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.appSecondary)
                    Spacer()
                    if config.provider != .custom && !config.provider.suggestedModels.isEmpty {
                        Button(action: {
                            isCustomModelInput.toggle()
                            if !isCustomModelInput && !config.provider.suggestedModels.contains(config.model) {
                                config.model = config.provider.defaultModel
                            }
                        }) {
                            Text(isCustomModelInput ? L10n.AI.LLM.Model.preset : L10n.AI.LLM.Model.custom)
                                .font(.caption2)
                                .foregroundStyle(.appAccent)
                        }
                    }
                }
                
                if config.provider == .custom || isCustomModelInput || config.provider.suggestedModels.isEmpty {
                    // 自定义输入框
                    monospacedTextField(FeatureConstants.Placeholder.modelName, text: $config.model, keyboardType: nil)
                } else {
                    // 官方提供商 Dropdown 下拉选择菜单
                    Menu {
                        ForEach(config.provider.suggestedModels, id: \.self) { modelName in
                            Button {
                                config.model = modelName
                            } label: {
                                if modelName == config.model {
                                    Label(modelName, systemImage: DesignTokens.Icons.check)
                                } else {
                                    Text(modelName)
                                }
                            }
                        }
                    } label: {
                        HStack {
                            Text(config.model.isEmpty ? config.provider.defaultModel : config.model)
                                .font(.system(.body, design: .monospaced))
                                .foregroundStyle(.appText)
                            Spacer()
                            Image(systemName: DesignTokens.Icons.chevronUpDown)
                                .font(.caption)
                                .foregroundStyle(.appSecondary)
                        }
                        .borderedCardStyle(horizontalPadding: DesignTokens.Spacing.standardPadding, verticalPadding: DesignTokens.Spacing.standardPadding, backgroundOpacity: DesignTokens.Opacity.prominent, cornerRadius: DesignTokens.SystemRadius.small)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.AI.LLM.model)
                }
            }
        }
        .padding(.vertical, DesignTokens.Spacing.small)
    }

    /// 等宽字体 TextField + borderedCardStyle，消除 baseURL 与 model 输入框的重复
    @ViewBuilder
    private func monospacedTextField(_ placeholder: String, text: Binding<String>, keyboardType: AppKeyboardType?) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(.body, design: .monospaced))
            .foregroundStyle(.appText)
            .borderedCardStyle(horizontalPadding: DesignTokens.Spacing.standardPadding, verticalPadding: DesignTokens.Spacing.standardPadding, backgroundOpacity: DesignTokens.Opacity.prominent, cornerRadius: DesignTokens.SystemRadius.small)
            .appAutocapitalizationDisabled()
            .appKeyboardType(keyboardType)
    }

    func testConnection() {
        testing = true
        testResult = nil
        
        Task {
            do {
                let res = try await llmService.validateAPIKey()
                await MainActor.run {
                    testing = false
                    if res.isSuccess {
                        testResult = .success(latency: res.latencyMS, streamOK: res.streamOK, streamTested: res.streamTested)
                        HapticFeedback.shared.trigger(.success)
                    } else {
                        testResult = .failure(code: res.errorCode ?? CoreConstants.ErrorCode.llmTestUnclassified, message: res.errorMessage ?? CoreConstants.ErrorCode.llmTestUnknownError, latency: res.latencyMS, streamTested: res.streamTested)
                    }
                }
            } catch {
                await MainActor.run {
                    testing = false
                    testResult = .failure(code: CoreConstants.ErrorCode.llmTestCatchAll, message: error.localizedDescription, latency: nil, streamTested: false)
                }
            }
        }
    }

    /// 延迟文本展示，消除 success 与 failure 分支的重复
    private func latencyText(_ latency: Int) -> some View {
        Text(L10n.AI.LLM.latency("\(latency) \(L10n.Dashboard.unitMs)"))
            .font(.caption.monospaced())
            .foregroundStyle(.appSecondary)
    }
}
