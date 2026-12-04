//
//  IngestView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：构建 Ingest 界面的 UI 视图层组件。
//
import SwiftUI
import ZhiYuDomain
import UFPCore
import UniformTypeIdentifiers
import Dependencies
import UFPDesignSystem

// 导入面板最小高度（组件特定值）
private let ingestPanelMinHeight: CGFloat = 246

// MARK: - 视图核心
struct IngestView: View {
    @Environment(KnowledgeStore.self) var store
    @Environment(IngestStore.self) var ingestStore
    @Environment(Router.self) var router
    @EnvironmentObject var llmService: LLMService
    @Dependency(\.taskCenter) private var taskCenter
    @Environment(ThemeManager.self) var themeManager
    @Environment(\.interfaceIdiom) private var idiom
    @Environment(\.isWideCanvas) private var isWideCanvas
    @Environment(\.openWindow) private var openWindow
    @Binding var selectedTab: AppTab

    private enum ManualEditorMode: Hashable {
        case edit
        case preview
        case split
    }

    // 使用专门的协调器管理状态与流程
    @State private var coordinator = IngestCoordinator()
    /// macOS 双栏工作台右侧即时预览载荷
    @State private var inlinePreview: InlineImportPreview?
    @State private var manualEditorMode: ManualEditorMode = .edit
    @State private var isDropTargeted = false

    var body: some View {
        ZStack {
            themeManager.pageBackground().ignoresSafeArea()
            if isWideCanvas {
                macWorkbenchBody
            } else {
                mobileScrollBody
            }
        }
        .appTabToolbar(title: L10n.Ingest.title)
        .alert(L10n.Ingest.error, isPresented: $coordinator.showError) {
            Button(L10n.Ingest.ok) { coordinator.showError = false }
        } message: { Text(coordinator.errorMessage ?? "") }
        .alertLLMNotConfigured(isPresented: $coordinator.showLLMAlert) {
            presentAISettings(router: router, idiom: idiom, openWindow: openWindow)
        }
        .fileImporter(
            isPresented: $coordinator.showFileImporter,
            allowedContentTypes: [.pdf, .text, .plainText, UTType("net.daringfireball.markdown")].compactMap({$0}),
            allowsMultipleSelection: true
        ) { coordinator.handleFileImport($0) }
        .appAdaptiveSheet(isPresented: $coordinator.showVoiceNote, preset: .standard, onDismiss: {
            // Bug #66 修复：用 hasNewContent 标志替代 newTitle.isEmpty 判断，
            // 避免上次导入残留的 newTitle 导致取消 VoiceNote 时误触发手动表单。
            if coordinator.hasNewContent {
                coordinator.showManualForm = true
            }
            coordinator.hasNewContent = false
        }) {
            VoiceNoteView(onFinish: { title, text, audioURL in
                coordinator.sourceHint = .voice
                coordinator.newTitle = title
                coordinator.newContent = text
                coordinator.manualFormTitle = L10n.Voice.Speech.title
                coordinator.pendingVoiceFileURL = audioURL
                coordinator.hasNewContent = true
            })
        }
        .appAdaptiveSheet(isPresented: $coordinator.showOCRScan, preset: .large, onDismiss: {
            // Bug #66 修复：同上，用 hasNewContent 标志判断。
            if coordinator.hasNewContent {
                coordinator.showManualForm = true
            }
            coordinator.hasNewContent = false
        }) {
            OCRScanView(onFinish: { title, text, imageData in
                coordinator.sourceHint = .ocr
                coordinator.newTitle = title
                coordinator.newContent = text
                coordinator.manualFormTitle = L10n.Ingest.OCR.title
                if let data = imageData {
                    coordinator.pendingImageData = data
                }
                coordinator.hasNewContent = true
            })
        }
        .appAdaptiveSheet(isPresented: $coordinator.showURLImport, preset: .compact) {
            URLImportSheet(urlText: $coordinator.newURL, onImport: { urls in coordinator.handleBatchURLImport(urls) })
        }
        .appAdaptiveSheet(isPresented: $coordinator.showManualForm, preset: .standard) {
            manualFormSheet
        }
        .onReceive(NotificationCenter.default.publisher(for: .importFromClipboard)) { _ in coordinator.performClipboardImport() }
        .appToolbarBackgroundHidden()
        .background(PageBackgroundView(accentColor: .appSource))
        .dropDestination(for: URL.self) { items, _ in
            guard !items.isEmpty else { return false }
            coordinator.handleFileImport(.success(items))
            return true
        } isTargeted: { targeted in
            withAnimation(.appStandard) {
                isDropTargeted = targeted
            }
        }
        .overlay {
            if isDropTargeted {
                ZStack {
                    Color.appBackground.opacity(DesignTokens.Opacity.prominent)
                    VStack(spacing: DesignTokens.Spacing.medium) {
                        Image(systemName: DesignTokens.Icons.trayArrowDownFill)
                            .font(.largeTitle)
                            .foregroundStyle(Color.appAccent)
                        Text(L10n.Common.Workspace.dropFilesHint)
                            .font(.headline)
                            .foregroundStyle(.appText)
                    }
                    .padding(DesignTokens.Spacing.loosePadding)
                    .background(Color.appCard)
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius))
                    .overlay(
                        RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius)
                            .stroke(
                                Color.appAccent,
                                style: StrokeStyle(
                                    lineWidth: FeatureConstants.WorkspaceV2.dragOverlayLineWidth,
                                    dash: FeatureConstants.DashedBorder.pattern
                                )
                            )
                    )
                }
                .allowsHitTesting(false)
            }
        }
    }

    // MARK: - 跨平台主骨架（macOS 双栏工作台 / 移动端单列滚动）

    private var macWorkbenchBody: some View {
        VStack(spacing: DesignTokens.Spacing.medium) {
            VStack(spacing: DesignTokens.Spacing.medium) {
                ingestProgressPanel
                actionsSection
            }
            .padding(.horizontal, DesignTokens.Spacing.standardPadding)
            .padding(.top, DesignTokens.Spacing.standardPadding)

            Divider()

            AdaptiveSplitPane(
                persistenceKey: FeatureConstants.WorkspaceV2.SplitPersistenceKey.ingest,
                minLeadingWidth: FeatureConstants.WorkspaceV2.splitMinWidth,
                defaultLeadingWidth: FeatureConstants.WorkspaceV2.splitDefaultWidth,
                maxLeadingWidth: FeatureConstants.WorkspaceV2.splitMaxWidth
            ) {
                ScrollView {
                    VStack(spacing: DesignTokens.ComponentSpacing.sectionLarge) {
                        ImportRecordSection(
                            onAITag: { record in coordinator.triggerAITagging(for: record) },
                            onManualEdit: { record in coordinator.openManualForm(with: record) },
                            onSelectInlinePreview: { preview in inlinePreview = preview },
                            resolvePageContent: { id in store.pages.first(where: { $0.id == id })?.content }
                        )
                        if !taskCenter.tasks.filter({ $0.type == .ingest }).isEmpty { taskCenterLinkSection }
                        recentActivitiesSection
                    }
                    .padding(DesignTokens.Spacing.standardPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } trailing: {
                macInlinePreviewPane
            }
        }
    }

    @ViewBuilder
    private var macInlinePreviewPane: some View {
        if let preview = inlinePreview {
            VStack(spacing: .zero) {
                HStack(spacing: DesignTokens.Spacing.small) {
                    Image(systemName: DesignTokens.Icons.docRichtext)
                        .foregroundStyle(.appAccent)
                    Text(preview.record.title)
                        .font(.headline)
                        .foregroundStyle(.appText)
                        .lineLimit(1)
                    Spacer()
                    if let size = preview.record.fileSize {
                        Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                            .font(.caption)
                            .foregroundStyle(.appSecondary)
                    }
                    if preview.record.category == ImportCategory.manual.rawValue {
                        Button {
                            coordinator.openManualForm(with: preview.record)
                        } label: {
                            Label(L10n.Common.edit, systemImage: DesignTokens.Icons.squareAndPencil)
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.horizontal, DesignTokens.Spacing.standardPadding)
                .padding(.vertical, DesignTokens.Spacing.medium)

                Divider()

                macInlinePreviewContent(preview)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            VStack(spacing: DesignTokens.Spacing.medium) {
                Image(systemName: DesignTokens.Icons.docRichtext)
                    .font(.largeTitle)
                    .foregroundStyle(.appSecondary.opacity(DesignTokens.Colors.Opacity.dimmedOpacity))
                Text(L10n.Ingest.rawContentTitle)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.appSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func macInlinePreviewContent(_ preview: InlineImportPreview) -> some View {
        #if canImport(PDFKit)
        if let pdfURL = preview.pdfURL {
            PDFPreviewWrapper(url: pdfURL)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            macInlineTextOrAudioPreview(preview)
        }
        #else
        macInlineTextOrAudioPreview(preview)
        #endif
    }

    @ViewBuilder
    private func macInlineTextOrAudioPreview(_ preview: InlineImportPreview) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                if preview.record.category == FeatureConstants.SourceType.voice {
                    VoiceAudioPlayerView(
                        title: preview.record.title,
                        audioPath: preview.filePath,
                        transcribedText: preview.text ?? ""
                    )
                } else {
                    if let path = preview.filePath, let appImage = AppImage(contentsOfFile: path) {
                        Image(appImage: appImage)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.standardRadius))
                            .overlay(
                                RoundedRectangle(cornerRadius: DesignTokens.Spacing.standardRadius)
                                    .stroke(Color.appBorder, lineWidth: DesignTokens.SystemStroke.hairline)
                            )
                    }
                    if let text = preview.text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        FormattedMarkdownText(text: WikiLinkTextSanitizer.convertToQuoted(text))
                    } else if let path = preview.filePath, AppImage(contentsOfFile: path) == nil {
                        FileTextPreviewView(filePath: path)
                    }
                }
            }
            .padding(DesignTokens.Spacing.standardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var mobileScrollBody: some View {
        ScrollView {
            VStack(spacing: DesignTokens.ComponentSpacing.sectionLarge) {
                ingestProgressPanel
                actionsSection
                ImportRecordSection(
                    onAITag: { record in coordinator.triggerAITagging(for: record) },
                    onManualEdit: { record in coordinator.openManualForm(with: record) }
                )
                if !taskCenter.tasks.filter({ $0.type == .ingest }).isEmpty { taskCenterLinkSection }
                recentActivitiesSection
            }
            .padding(.horizontal)
            .padding(.top, DesignTokens.Spacing.standardPadding)
            .padding(.bottom, DesignTokens.Spacing.huge)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 动态渲染的玻璃态 Ingest 细粒度子状态反馈面板
    private var ingestProgressPanel: some View {
        let runningIngestTasks = taskCenter.tasks.filter { $0.type == .ingest && isRunning(status: $0.status) }
        guard let activeTask = runningIngestTasks.first else { return AnyView(EmptyView()) }
        
        let (progress, currentStage) = {
            if case .running(let p, let s) = activeTask.status { return (p, s) }
            return (0.0, TaskStage.pending)
        }()
        
        return AnyView(
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                HStack {
                    Image(systemName: DesignTokens.Icons.wand)
                        .font(.title3)
                        .foregroundStyle(Color.appAccent)
                    
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.atomic) {
                        Text(L10n.Ingest.smartIngest)
                            .font(.subheadline.bold())
                            .foregroundStyle(.appText)
                        Text(activeTask.target)
                            .font(.caption2)
                            .foregroundStyle(.appSecondary)
                            .lineLimit(1)
                    }
                    
                    Spacer()
                    
                    Text("\(Int(progress * 100))%")
                        .font(.system(size: DesignTokens.Typography.captionFontSize, weight: .bold, design: .monospaced))
                        .padding(.horizontal, DesignTokens.Spacing.small)
                        .padding(.vertical, DesignTokens.Spacing.tiny)
                        .background(Color.appAccent.opacity(DesignTokens.Opacity.glass))
                        .foregroundStyle(Color.appAccent)
                        .clipShape(Capsule())
                }
                
                Divider()
                
                IngestTimelineView(currentStage: currentStage, subLogs: activeTask.subLogs)
                    .padding(.top, DesignTokens.Spacing.tiny)
            }
            .appContainer(padding: true)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius)
                    .stroke(Color.appAccent.opacity(DesignTokens.Opacity.shadow), lineWidth: 1)
            )
            .shadow(color: Color.appAccent.opacity(DesignTokens.Opacity.subtle), radius: 10, x: 0, y: 5)
        )
    }

    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            AppSectionHeader(title: L10n.Ingest.actions, icon: DesignTokens.Icons.trayArrowDown).padding(.horizontal, DesignTokens.Spacing.tiny)
            IngestEntryCardsSection(
                showManualForm: Binding(get: { coordinator.showManualForm }, set: { if $0 { coordinator.sourceHint = .manual; coordinator.manualFormTitle = L10n.Ingest.manualEntry }; coordinator.showManualForm = $0 }),
                showOCRScan: $coordinator.showOCRScan, 
                newType: $coordinator.newType, 
                showFileImporter: $coordinator.showFileImporter, 
                showVoiceNote: $coordinator.showVoiceNote, 
                showURLImport: $coordinator.showURLImport,
                isLLMConfigured: coordinator.isLLMConfigured,
                onLLMNotConfigured: {
                    HapticFeedback.shared.trigger(.warning)
                    coordinator.showLLMAlert = true
                }
            )
            .appContainer(padding: true)
        }
    }

    private var taskCenterLinkSection: some View {
        Button(action: { HapticFeedback.shared.trigger(.selection); router.navigateToTool(.taskCenter) }) {
            HStack {
                Image(systemName: DesignTokens.Icons.history).font(.subheadline.bold()).foregroundStyle(.appAccent)
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.atomic) {
                    let runningCount = taskCenter.tasks.filter({ $0.type == .ingest && isRunning(status: $0.status) }).count
                    Text(L10n.Ingest.activeTasks(runningCount)).font(.caption.weight(.bold)).foregroundStyle(.appText)
                    Text(L10n.Ingest.recentActivity).font(.system(size: DesignTokens.Typography.microFontSize)).foregroundStyle(.appSecondary)
                }
                Spacer()
                Image(systemName: DesignTokens.Icons.forward).font(.caption2).foregroundStyle(.appSecondary)
            }
            .appContainer(padding: true)
        }.buttonStyle(.plain)
    }

    private var recentActivitiesSection: some View {
        let ingestTasks = taskCenter.tasks.filter { $0.type == .ingest }
        return VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            AppSectionHeader(title: L10n.Ingest.recent, icon: DesignTokens.Icons.listBulletRectangle).padding(.horizontal, DesignTokens.Spacing.tiny)
            if ingestTasks.isEmpty {
                VStack(spacing: DesignTokens.Spacing.tightPadding) {
                    Image(systemName: DesignTokens.Icons.clock).font(.title2).foregroundStyle(.appSecondary.opacity(DesignTokens.Colors.Opacity.dimmedOpacity))
                    Text(L10n.Ingest.noActivities).font(.caption).foregroundStyle(.appSecondary)
                }.frame(maxWidth: .infinity).padding(.vertical, DesignTokens.Spacing.loosePadding).appContainer()
            } else {
                VStack(spacing: 0) {
                    ForEach(ingestTasks.prefix(DesignTokens.Metrics.maxRecentItems)) { task in
                        ActivityRow(task: task)
                        if task.id != ingestTasks.prefix(DesignTokens.Metrics.maxRecentItems).last?.id { Divider().padding(.leading, DesignTokens.Metrics.largeIconBoxSize) }
                    }
                }.appContainer(padding: false)
            }
        }
    }

    private var manualFormSheet: some View {
        AppSheetContainer(
            title: coordinator.manualFormTitle,
            mode: .form(
                primaryTitle: L10n.Common.Misc.import,
                isPrimaryDisabled: coordinator.newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || coordinator.newContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || coordinator.isIngesting,
                onCancel: { coordinator.showManualForm = false },
                onPrimary: { coordinator.performIngest() }
            )
        ) {
            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.standardPadding) {
                    Text(L10n.Creation.basicInfo).font(.headline).foregroundStyle(.appText)
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                        Text(L10n.Creation.pageTitle).font(.caption.weight(.medium)).foregroundStyle(.appSecondary)
                        TextField(L10n.Creation.pageTitle, text: $coordinator.newTitle)
                            .textFieldStyle(.roundedBorder)
                    }
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                        Text(L10n.Creation.pageType).font(.caption.weight(.medium)).foregroundStyle(.appSecondary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: DesignTokens.Spacing.small) {
                                // 遍历用户可见页面类型，屏蔽 raw 选项
                                ForEach(PageType.allVisibleCases, id: \.self) { type in
                                    Button(action: { HapticFeedback.shared.trigger(.selection); withAnimation(.appStandard) { coordinator.newType = type } }) {
                                        HStack(spacing: DesignTokens.Spacing.tightPadding) { Image(systemName: type.icon); Text(type.displayName) }
                                        .font(.subheadline.weight(coordinator.newType == type ? .bold : .medium)).padding(.horizontal, DesignTokens.Spacing.medium).padding(.vertical, DesignTokens.Spacing.small)
                                        .background(coordinator.newType == type ? Color.fromModelColorName(type.colorName).opacity(DesignTokens.Opacity.medium) : Color.appCard.opacity(DesignTokens.Opacity.prominent))
                                        .foregroundStyle(coordinator.newType == type ? Color.fromModelColorName(type.colorName) : .appSecondary)
                                        .clipShape(Capsule())
                                        .overlay(Capsule().stroke(coordinator.newType == type ? Color.fromModelColorName(type.colorName).opacity(DesignTokens.Opacity.shadow) : Color.appBorder, lineWidth: 1))
                                    }.buttonStyle(.plain)
                                }
                            }.padding(.horizontal, DesignTokens.SystemSpacing.divider)
                        }
                    }.padding(.vertical, DesignTokens.Spacing.tiny)
                    NavigationLink(destination: IconPickerView(selectedIcon: $coordinator.newCustomIcon)) {
                        HStack {
                            Label(L10n.Creation.customIcon, systemImage: DesignTokens.Icons.starSquareFill)
                            Spacer()
                            if let icon = coordinator.newCustomIcon { Image(systemName: icon).font(.title3).foregroundStyle(.appAccent).padding(DesignTokens.Spacing.tiny).background(Color.appAccent.opacity(DesignTokens.Opacity.subtle)).clipShape(Circle())
                            } else { Text(L10n.Common.none).foregroundColor(.appSecondary).font(.subheadline) }
                        }
                    }
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                        HStack {
                            Label(L10n.Ingest.smartIngest, systemImage: DesignTokens.Icons.sparkles).font(.subheadline.bold()).foregroundStyle(.appAccent)
                            Spacer(); Toggle("", isOn: $coordinator.useSmartIngest).labelsHidden().tint(.appAccent)
                        }
                        if coordinator.useSmartIngest { Text(L10n.Ingest.smartIngestDesc).font(.system(size: DesignTokens.Typography.captionFontSize)).foregroundStyle(.appSecondary).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
                    }.padding(.vertical, DesignTokens.Spacing.tiny)
                    HStack(spacing: DesignTokens.Spacing.small) {
                        Text(L10n.Creation.content).font(.headline).foregroundStyle(.appText)
                        Spacer()
                        Menu {
                            Button(L10n.Common.Workspace.mermaidFlowchart) {
                                appendMermaidTemplate(FeatureConstants.WorkspaceV2.MermaidTemplate.flowchart)
                            }
                            Button(L10n.Common.Workspace.mermaidMindmap) {
                                appendMermaidTemplate(FeatureConstants.WorkspaceV2.MermaidTemplate.mindmap)
                            }
                            Button(L10n.Common.Workspace.mermaidSequence) {
                                appendMermaidTemplate(FeatureConstants.WorkspaceV2.MermaidTemplate.sequence)
                            }
                        } label: {
                            Label(L10n.Common.Workspace.insertMermaid, systemImage: DesignTokens.Icons.sparkles)
                                .font(.caption.weight(.medium))
                        }
                        .menuStyle(.borderlessButton)

                        Picker("", selection: $manualEditorMode) {
                            Text(L10n.Common.edit).tag(ManualEditorMode.edit)
                            Text(L10n.Common.preview).tag(ManualEditorMode.preview)
                            if isWideCanvas {
                                Text(L10n.Common.Workspace.splitMode).tag(ManualEditorMode.split)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: DesignTokens.Spacing.Sidebar.popoverDefaultWidth)
                    }
                    manualContentEditorArea
                }
                .padding(DesignTokens.Spacing.standardPadding)
            }
        }
    }

    private func appendMermaidTemplate(_ template: String) {
        if coordinator.newContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            coordinator.newContent = template
        } else {
            coordinator.newContent += "\n\n" + template
        }
    }

    @ViewBuilder
    private var manualContentEditorArea: some View {
        let effectiveMode: ManualEditorMode = (manualEditorMode == .split && !isWideCanvas) ? .edit : manualEditorMode
        switch effectiveMode {
        case .edit:
            rawTextEditorBox
        case .preview:
            liveMarkdownPreviewBox
        case .split:
            HStack(alignment: .top, spacing: DesignTokens.Spacing.medium) {
                rawTextEditorBox
                liveMarkdownPreviewBox
            }
        }
    }

    private var rawTextEditorBox: some View {
        ZStack(alignment: .topLeading) {
            @Dependency(\.appEnvironment) var appEnv: any AppEnvironmentProtocol
            if appEnv.interactionStyle == InteractionStyle.crown {
                TextField("", text: $coordinator.newContent, axis: .vertical)
            } else {
                TextEditor(text: $coordinator.newContent)
                    .scrollContentBackground(.hidden)
                if coordinator.newContent.isEmpty {
                    Text(L10n.Editor.placeholder)
                        .foregroundStyle(.appSecondary)
                        .padding(DesignTokens.Spacing.small)
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: ingestPanelMinHeight)
        .background(Color.appCard)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.smallRadius))
    }

    private var liveMarkdownPreviewBox: some View {
        ScrollView {
            FormattedMarkdownText(text: WikiLinkTextSanitizer.convertToQuoted(coordinator.newContent))
                .padding(DesignTokens.Spacing.medium)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, minHeight: ingestPanelMinHeight)
        .background(Color.appCard)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.smallRadius))
    }

    private func isRunning(status: TaskStatus) -> Bool { if case .running = status { return true }; return false }
}
