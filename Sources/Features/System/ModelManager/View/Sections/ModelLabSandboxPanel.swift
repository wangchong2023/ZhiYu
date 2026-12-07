//
//  ModelLabSandboxPanel.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/06/12.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：实验室沙盒面板的顶部导航栏（返回、模型选择、配置入口）与通用单轮沙盒交互视图
//  （Prompt 编辑、运行控制按键），按用例类型分发特殊输入源组件。
//

import SwiftUI
import UFPDesignSystem

// MARK: - 沙盒面板

extension ModelLabView {

    // MARK: - 实验室专属沙盒交互面板

    func useCaseDetailPanel(for useCase: UseCaseType) -> some View {
        NavigationStack {
            ZStack {
                // 配色与系统保持一致，背景铺满全屏，强制忽略所有安全区
                PageBackgroundView(accentColor: .appAccent)
                    .ignoresSafeArea(.all)

                VStack(spacing: DesignTokens.Spacing.medium) {
                    if useCase == .aiChat {
                        aiChatSandboxView
                    } else if useCase == .instantMediaSearch {
                        instantMediaSearchSandboxView
                    } else if useCase == .videoMomentSearch {
                        videoMomentSearchSandboxView
                    } else if useCase == .benchmark {
                        benchmarkSandboxView
                    } else {
                        // 使用 ScrollView 包裹标准交互沙盒，防止多参数导致内容溢出挤压安全区
                        ScrollView(.vertical, showsIndicators: false) {
                            standardSandboxView(for: useCase)
                                .padding(.top, DesignTokens.Spacing.small)
                                .padding(.bottom, DesignTokens.SystemSpacing.element)
                        }
                    }
                }
                .padding(.horizontal, DesignTokens.Spacing.medium)
                .padding(.bottom, DesignTokens.SystemSpacing.element)
            }
            .navigationTitle(useCase.title)
            .appNavigationBarTitleDisplayMode(.inline)
            .appToolbarBackgroundHidden()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Common.done) {
                        HapticFeedback.shared.trigger(.selection)
                        simulationTask?.cancel()
                        simulationTask = nil
                        labManager.stopSimulation()
                        labManager.switchUseCase(to: nil)
                    }
                    .bold()
                }
            }
        }
        .ignoresSafeArea(.keyboard) // 仅忽略键盘，不忽略容器安全区
    }

    /// 实验室沙盒面板的模型选择下拉菜单视图，仅列出本地已下载就绪的模型
    /// - Parameter useCase: 当前使用的用例类型
    /// - Returns: 模型选择的 Menu 下拉视图
    func modelSelectionMenu(for useCase: UseCaseType) -> some View {
        Menu {
            Picker("", selection: Binding(
                get: {
                    let activeId = modelManager.activeModelId
                    let readyIds = modelManager.remoteManifests
                        .filter { modelManager.isModelLocalReady(for: $0.modelId) }
                        .map(\.modelId)
                    if readyIds.contains(activeId) {
                        return activeId
                    }
                    return getActiveModel()?.modelId ?? activeId
                },
                set: { (newId: String) in
                    HapticFeedback.shared.trigger(.selection)
                    modelManager.activeModelId = newId
                    loadParametersForModel(newId)
                }
            )) {
                ForEach(modelManager.remoteManifests.filter { modelManager.isModelLocalReady(for: $0.modelId) }) { model in
                    Text(model.displayName).tag(model.modelId)
                }
            }
        } label: {
            HStack(spacing: DesignTokens.SystemSpacing.tiny) {
                Text(getActiveModel()?.displayName ?? useCase.title)
                    .font(.headline)
                    .foregroundStyle(.appText)
                Image(systemName: DesignTokens.Icons.chevronDown)
                    .font(.caption)
                    .foregroundStyle(Color.theme.cyan)
            }
            .pillStyle()
        }
    }

    /// 设置特定用例场景的初始预设 prompt，实现用例间输入与输出彻底隔离
    func setupDefaultPrompt(for useCase: UseCaseType) {
        if let savedPrompt = useCasePrompts[useCase.rawValue] {
            testPrompt = savedPrompt
        } else {
            let initial = useCase.defaultPresetPrompt
            useCasePrompts[useCase.rawValue] = initial
            testPrompt = initial
        }
        hasSetupPrompt.insert(useCase.rawValue)
        labManager.switchUseCase(to: useCase)
    }

    /// 通用 Prompt 文本域（如适用）
    @ViewBuilder
    func promptEditorView(for useCase: UseCaseType) -> some View {
        if useCase != .audioScribe {
            TextEditor(text: Binding(
                get: { testPrompt },
                set: {
                    testPrompt = $0
                    useCasePrompts[useCase.rawValue] = $0
                }
            ))
                .scrollContentBackground(.hidden)
                .focused($isPromptFocused)
                .padding(DesignTokens.Spacing.standardPadding)
                .frame(minHeight: DesignTokens.ComponentSpacing.colossal, maxHeight: DesignTokens.Metrics.boxHeight)
                .background(Color.theme.white.opacity(DesignTokens.Opacity.ghost))
                .cornerRadius(DesignTokens.SystemRadius.small)
                .overlay(
                    RoundedRectangle(cornerRadius: DesignTokens.SystemRadius.small)
                        .stroke(
                            isPromptFocused ?
                            LinearGradient(colors: [Color.theme.cyan, Color.theme.purple, Color.theme.blue], startPoint: .topLeading, endPoint: .bottomTrailing) :
                            LinearGradient(colors: [Color.theme.white.opacity(DesignTokens.Opacity.glass)], startPoint: .topLeading, endPoint: .bottomTrailing),
                            lineWidth: isPromptFocused ? DesignTokens.SystemStroke.emphasis : DesignTokens.SystemStroke.border
                        )
                )
                .shadow(color: isPromptFocused ? Color.theme.cyan.opacity(DesignTokens.Colors.Opacity.disabledOpacity) : .clear, radius: isPromptFocused ? DesignTokens.SystemShadow.radiusSmall : 0, x: 0, y: 0)
                .overlay(
                    Group {
                        if testPrompt.isEmpty {
                            Text(L10n.ModelManager.Lab.placeholderInput)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, DesignTokens.SystemSpacing.content)
                                .padding(.vertical, DesignTokens.SystemSpacing.content)
                        }
                    },
                    alignment: .topLeading
                )
                .font(.body)
                .foregroundStyle(Color.theme.text)
        }
    }

    /// 运行控制按键组件
    @ViewBuilder
    func controlButton(for useCase: UseCaseType) -> some View {
        if labManager.isGenerating {
            stopButtonView
        } else {
            runTestButtonView(for: useCase)
        }
    }

    private var stopButtonView: some View {
        Button(action: {
            simulationTask?.cancel()
            simulationTask = nil
            labManager.stopSimulation()
        }) {
            Text(L10n.ModelManager.Lab.stopInference)
                .padding(.horizontal, DesignTokens.SystemSpacing.small)
                .padding(.vertical, DesignTokens.SystemSpacing.content)
                .background(Color.theme.red.opacity(DesignTokens.Opacity.shadow))
                .foregroundStyle(Color.theme.red)
                .cornerRadius(DesignTokens.SystemRadius.small)
        }
    }

    private func runTestButtonView(for useCase: UseCaseType) -> some View {
        Button(action: {
            guard let model = getActiveModel() else { return }
            startSimulationTask(for: useCase, model: model)
        }) {
            Text(L10n.ModelManager.Lab.runTest)
                .bold()
                .padding(.horizontal, DesignTokens.SystemSpacing.element)
                .padding(.vertical, DesignTokens.SystemSpacing.content)
                .background(
                    LinearGradient(
                        colors: [Color.theme.cyan, Color.theme.blue],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .foregroundStyle(Color.theme.white)
                .cornerRadius(DesignTokens.SystemRadius.small)
                .shadow(color: Color.theme.cyan.opacity(DesignTokens.Opacity.shadow), radius: DesignTokens.Spacing.shadowRadius)
        }
        .disabled(testPrompt.isEmpty && useCase != .audioScribe)
        .opacity((testPrompt.isEmpty && useCase != .audioScribe) ? DesignTokens.Opacity.soft : DesignTokens.Opacity.solid)
    }

    private func startSimulationTask(for useCase: UseCaseType, model: LLMManifest) {
        simulationTask = Task {
            HapticFeedback.shared.trigger(.selection)
            if useCase == .askImage && !isImageSelected {
                if let firstSample = LabVisualSampleProvider.shared.presetSamples.first {
                    loadVisualSample(firstSample)
                }
            }
            if useCase == .audioScribe && !isAudioCompleted {
                if let firstAudio = LabAudioSampleProvider.shared.presetSamples.first {
                    loadAudioSample(firstAudio)
                }
            }
            if useCase == .mobileActions {
                if let action = MobileActionExecutor.shared.parseIntent(from: testPrompt) {
                    await MobileActionExecutor.shared.execute(action: action)
                }
            }
            useCasePrompts[useCase.rawValue] = testPrompt
            await labManager.runSimulation(
                for: useCase,
                model: model,
                prompt: testPrompt,
                imageData: useCase == .askImage ? selectedImageData : nil,
                temperature: tempTemperature,
                topP: tempTopP,
                sampleId: selectedSampleId
            )
            simulationTask = nil
        }
    }

    /// 大模型选择与配置控制栏组件，供实验室各测试面板使用
    func modelAndConfigControlBar(for useCase: UseCaseType) -> some View {
        HStack {
            modelSelectionMenu(for: useCase)
            
            Spacer()
            
            Button(action: {
                HapticFeedback.shared.trigger(.selection)
                showConfigSheet = true
            }) {
                HStack(spacing: DesignTokens.SystemSpacing.tiny) {
                    Image(systemName: DesignTokens.Icons.sliderHorizontal)
                        .font(.caption)
                    Text(L10n.ModelManager.parametersTitle)
                        .font(.caption)
                }
                .foregroundStyle(Color.theme.cyan)
                .pillStyle()
            }
            .buttonStyle(.plain)
        }
    }

    /// 单轮沙盒交互测试视图
    @ViewBuilder
    func standardSandboxView(for useCase: UseCaseType) -> some View {
        VStack(spacing: DesignTokens.Spacing.medium) {
            // 大模型选择与参数配置栏
            modelAndConfigControlBar(for: useCase)
                .padding(.top, DesignTokens.SystemSpacing.tight)

            // 实时性能评估看板
            metricsMonitorBoard

            // 核心功能测试交互区
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                Text(L10n.ModelManager.Lab.configureInputs)
                    .font(.subheadline.bold())
                    .foregroundStyle(.appText)

                // 根据用例分发特殊输入源组件
                switch useCase {
                case .askImage:
                    askImageInputs
                case .audioScribe:
                    audioScribeInputs
                case .promptLab:
                    promptLabSliders
                case .mobileActions:
                    mobileActionsInputs
                default:
                    EmptyView()
                }

                promptEditorView(for: useCase)

                HStack {
                    Spacer()
                    controlButton(for: useCase)
                }
            }
            .cardStyle(horizontalPadding: DesignTokens.Spacing.medium, verticalPadding: DesignTokens.Spacing.medium)

            // 推理流输出展示板
            outputScribeBoard
        }
        .id(useCase.rawValue)
        .onAppear {
            setupDefaultPrompt(for: useCase)
        }
    }
}

// MARK: - 胶囊 pill 样式修饰符
private extension View {
    /// 胶囊 pill 样式修饰符，消除重复的 padding+background+clipShape(Capsule) 链
    func pillStyle() -> some View {
        self
            .padding(.horizontal, DesignTokens.SystemSpacing.medium)
            .padding(.vertical, DesignTokens.SystemSpacing.small)
            .background(Color.appCard.opacity(DesignTokens.Opacity.dim))
            .clipShape(Capsule())
    }
}
