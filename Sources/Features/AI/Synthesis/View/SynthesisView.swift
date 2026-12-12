//
//  SynthesisView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：合成视图入口容器，管理 Tab 切换、状态、文档列表与输出导航。
//

import SwiftUI
import UFPCore
import Dependencies
import UFPDesignSystem

// MARK: - 合成视图入口

private enum SynthesisGridConstants {
    /// macOS 桌面宽屏合成操作网格列数
    static let desktopColumns = 3
}

struct SynthesisView: View {
    @Dependency(\.toastService) var toastManager
    @Binding var selection: SidebarSelection?
    @Binding var selectedTab: AppTab
    @Environment(AppStore.self) var store
    @Environment(Router.self) var router
    @Environment(SynthesisStore.self) var synthesisStore
    @EnvironmentObject var llmService: LLMService
    @Dependency(\.taskCenter) var taskCenter
    @State var showOutput = false
    @State private var outputType: SynthesisStore.SynthesisType = .mindmap
    @State var selectedDoc: SynthesisStore.SynthesisDocument?
    @Environment(ThemeManager.self) var themeManager
    @Environment(\.interfaceIdiom) private var idiom
    @Environment(\.openWindow) private var openWindow
    @State var pdfURL: IdentifiableURL?
    /// 输出 Sheet 关闭后再呈现的 PDF 预览，避免同一宿主同时呈现两个 Sheet。
    @State var pendingPDFURL: IdentifiableURL?

    @State var exportError: String?
    @State var showExportError = false
    @State private var docToRename: SynthesisStore.SynthesisDocument?
    @State private var newDocName = ""
    @State private var docToDelete: SynthesisStore.SynthesisDocument?
    @State private var showDeleteDocConfirm = false
    @State private var showRenameDialog = false
    
    @State private var editMode: SynthesisDocRow.EditMode = .inactive
    @State private var selectedDocIDs = Set<UUID>()
    @State var showLimitAlert = false
    @State var showNoPagesAlert = false
    @State private var expandedSynthesisSections: Set<SynthesisStore.SynthesisType> = Set(SynthesisStore.SynthesisType.allCases)
    @State private var showClearAllConfirm = false
    @State private var showBatchDeleteConfirm = false
    @State var showLLMAlert = false
    @State var selectedFilterType: SynthesisStore.SynthesisType?
    @State var showPromptWorkshop = false

    var body: some View {
        @Bindable var synthesisStore = synthesisStore

        ZStack {
            themeManager.pageBackground()
                .ignoresSafeArea()

            if idiom == .mac {
                macSplitWorkspace
            } else {
                mainList
            }
        }
        .appToolbarBackgroundHidden()
        .appTabToolbar(title: L10n.AI.Synthesis.title)
        .synthesisViewPresentations(
            showOutput: $showOutput,
            pdfURL: $pdfURL,
            showNoPagesAlert: $showNoPagesAlert,
            showLimitAlert: $showLimitAlert,
            showRenameDialog: $showRenameDialog,
            showLLMAlert: $showLLMAlert,
            showBatchDeleteConfirm: $showBatchDeleteConfirm,
            showDeleteDocConfirm: $showDeleteDocConfirm,
            newDocName: $newDocName,
            docToRename: docToRename,
            docToDelete: docToDelete,
            batchDelete: batchDelete,
            onConfigureAI: { presentAISettings(router: router, idiom: idiom, openWindow: openWindow) },
            synthesisStore: synthesisStore,
            onOutputDismiss: presentPendingPDFIfNeeded,
            outputSheet: outputSheet
        )
        .onTaskStatusChange(taskCenter)
        .task {
            await store.refresh()
            if idiom == .mac, selectedDoc == nil {
                selectedDoc = synthesisStore.allSortedDocuments.first?.1
            }
        }
    }

    private var macSplitWorkspace: some View {
        Group {
            if synthesisStore.allSortedDocuments.isEmpty {
                macEmptyDocumentsStage
            } else {
                VStack(spacing: .zero) {
                    VStack(spacing: DesignTokens.Spacing.medium) {
                        synthesisEntryView(
                            columns: SynthesisGridConstants.desktopColumns,
                            style: .compactStrip,
                            wrapsInContainer: false
                        )
                        SynthesisTimelineView(taskCenter: taskCenter)
                    }
                    .padding(.horizontal, DesignTokens.Spacing.wide)
                    .padding(.top, DesignTokens.Spacing.standardPadding)
                    .padding(.bottom, DesignTokens.Spacing.medium)

                    Divider()

                    AdaptiveSplitPane(
                        persistenceKey: FeatureConstants.WorkspaceV2.SplitPersistenceKey.synthesis,
                        minLeadingWidth: FeatureConstants.WorkspaceV2.splitMinWidth,
                        defaultLeadingWidth: FeatureConstants.WorkspaceV2.splitDefaultWidth,
                        maxLeadingWidth: FeatureConstants.WorkspaceV2.splitMaxWidth
                    ) {
                        List {
                            mainContentSection
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                        .scrollIndicators(.hidden)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } trailing: {
                        macDocumentReaderPane
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 宽画布暂无已合成文档时的桌面工作室启动台（3×2 卡片网格 + 精简文档区空态，消除顶栏拉伸与重复胶囊）
    private var macEmptyDocumentsStage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.wide) {
                HStack(alignment: .center, spacing: DesignTokens.Spacing.medium) {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.tiny) {
                        Text(L10n.AI.Synthesis.title)
                            .font(.title2.bold())
                            .foregroundStyle(.appText)
                        HStack(spacing: DesignTokens.Spacing.tiny) {
                            Image(systemName: DesignTokens.Icons.docText)
                                .font(.caption2)
                                .foregroundStyle(Color.appAccent)
                            Text("\(store.pages.count) \(L10n.Vault.pageCountSuffix)")
                                .font(.caption.weight(.medium).monospacedDigit())
                                .foregroundStyle(.appSecondary)
                        }
                    }

                    Spacer()

                    promptWorkshopButton
                }

                SynthesisTimelineView(taskCenter: taskCenter)

                AppAdaptiveGrid(
                    desktopColumns: SynthesisGridConstants.desktopColumns,
                    spacing: DesignTokens.Spacing.standardPadding
                ) {
                    ForEach(SynthesisStore.SynthesisType.allCases) { type in
                        SynthesisActionButton(
                            type: type,
                            store: store,
                            style: .studioCard,
                            showNoPagesAlert: $showNoPagesAlert,
                            showLimitAlert: $showLimitAlert,
                            showLLMAlert: $showLLMAlert,
                            selectedFilterType: $selectedFilterType,
                            selectedDoc: $selectedDoc,
                            showOutput: $showOutput
                        )
                    }
                }

                VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                    AppSectionHeader(
                        title: L10n.AI.Synthesis.documentList,
                        icon: DesignTokens.Icons.docText
                    )

                    HStack(spacing: DesignTokens.Spacing.medium) {
                        Image(systemName: DesignTokens.Icons.sparkles)
                            .font(.title3.weight(.medium))
                            .foregroundStyle(Color.appAccent.opacity(DesignTokens.Opacity.prominent))
                            .frame(width: DesignTokens.IconSize.xlarge, height: DesignTokens.IconSize.xlarge)
                            .background(Color.appAccent.opacity(DesignTokens.Opacity.subtle))
                            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.medium))

                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.tiny) {
                            Text(L10n.AI.Synthesis.noDocs)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.appText)
                            Text(L10n.AI.Task.guideSynthesisDesc)
                                .font(.caption)
                                .foregroundStyle(.appSecondary)
                        }

                        Spacer()
                    }
                    .padding(DesignTokens.Spacing.standardPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.appCard.opacity(DesignTokens.Opacity.dim))
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Metrics.dashboardRadius))
                    .overlay(
                        RoundedRectangle(cornerRadius: DesignTokens.Metrics.dashboardRadius)
                            .strokeBorder(Color.appBorder.opacity(DesignTokens.Opacity.dim), lineWidth: DesignTokens.SystemStroke.hairline)
                    )
                }
            }
            .frame(maxWidth: DesignTokens.Metrics.macWideContentWidth, alignment: .leading)
            .padding(.horizontal, DesignTokens.Spacing.wide)
            .padding(.vertical, DesignTokens.Spacing.wide)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .appAdaptiveSheet(isPresented: $showPromptWorkshop, preset: .standard) {
            AppSheetContainer(title: L10n.AI.Prompt.Factory.title, mode: .inspector()) {
                PromptWorkshopView()
            }
        }
    }

    @ViewBuilder
    private var macDocumentReaderPane: some View {
        if let doc = selectedDoc {
            VStack(spacing: .zero) {
                HStack(spacing: DesignTokens.Spacing.small) {
                    Text(doc.name)
                        .font(.headline)
                        .foregroundStyle(.appText)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        AppPasteboard.string = doc.content
                        HapticFeedback.shared.trigger(.success)
                    } label: {
                        Image(systemName: DesignTokens.Icons.copy)
                    }
                    .buttonStyle(.plain)
                    Button { exportAction() } label: {
                        Image(systemName: DesignTokens.Icons.export)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, DesignTokens.Spacing.standardPadding)
                .padding(.vertical, DesignTokens.Spacing.medium)

                Divider()

                SynthesisOutputContent(doc: doc)
                    .safeAreaInset(edge: .bottom) {
                        if !doc.sourcePageIDs.isEmpty {
                            SynthesisSourcePagesBar(
                                sourcePageIDs: doc.sourcePageIDs,
                                store: store,
                                onNavigate: { pageID in navigateToSourcePage(pageID) }
                            )
                        }
                    }
            }
        } else {
            VStack(spacing: DesignTokens.Spacing.medium) {
                Image(systemName: DesignTokens.Icons.docRichtext)
                    .font(.largeTitle)
                    .foregroundStyle(.appSecondary.opacity(DesignTokens.Colors.Opacity.dimmedOpacity))
                Text(L10n.AI.Synthesis.documentList)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.appSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func presentPendingPDFIfNeeded() {
        guard let pending = pendingPDFURL else { return }
        pendingPDFURL = nil
        pdfURL = pending
    }

    private func navigateToSourcePage(_ pageID: UUID) {
        showOutput = false
        if store.pages.contains(where: { $0.id == pageID }) {
            router.selectedTab = .knowledge
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: AppConstants.Keys.ImportLimits.navigationTransitionDelayNS)
                router.navigateToPage(id: pageID)
            }
        } else {
            toastManager.show(type: .info, message: L10n.AI.Synthesis.Error.pageNotFound)
        }
    }

    private var mainList: some View {
        List {
            entrySection
            runningTasksContainer
            mainContentSection
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .padding(.top, DesignTokens.Spacing.widePadding)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var runningTasksContainer: some View {
        SynthesisTimelineView(taskCenter: taskCenter)
            .listRowSeparator(.hidden)
            .standardListRowInsets()
    }

    private var entrySection: some View {
        Section {
            synthesisEntryView(columns: SynthesisGridConstants.desktopColumns)
        }
        .skipOnWatch { $0.listRowSeparator(.hidden) }
        .standardListRowInsets()
    }

    private var mainContentSection: some View {
        Section {
            listHeader
                .listRowInsets(EdgeInsets(top: DesignTokens.Spacing.medium, leading: DesignTokens.Spacing.standardPadding, bottom: DesignTokens.Spacing.small, trailing: DesignTokens.Spacing.standardPadding))
            
            filterPillsBar
                .listRowInsets(EdgeInsets(top: 0, leading: DesignTokens.Spacing.standardPadding, bottom: DesignTokens.Spacing.small, trailing: DesignTokens.Spacing.standardPadding))

            documentRows
        }
        .skipOnWatch { $0.listRowSeparator(.hidden) }
        .listRowBackground(Color.clear)
    }

    private var filterPillsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DesignSystem.Chip.spacing) {
                FilterPill(title: L10n.Search.all, isSelected: selectedFilterType == nil) {
                    withAnimation(.spring()) { selectedFilterType = nil }
                }
                ForEach(SynthesisStore.SynthesisType.allCases) { type in
                    FilterPill(title: type.title, icon: type.icon, color: type.formatColor, isSelected: selectedFilterType == type) {
                        withAnimation(.spring()) { selectedFilterType = type }
                    }
                }
            }
            .padding(.vertical, DesignTokens.Spacing.tiny)
        }
        .scrollIndicators(.hidden)
    }

    private var filteredDocs: [(SynthesisStore.SynthesisType, SynthesisStore.SynthesisDocument)] {
        if let type = selectedFilterType {
            return synthesisStore.allSortedDocuments.filter { $0.0 == type }
        }
        return synthesisStore.allSortedDocuments
    }

    @ViewBuilder
    private var documentRows: some View {
        let docs = filteredDocs
        
        if docs.isEmpty {
            VStack(spacing: DesignTokens.Spacing.medium) {
                Image(systemName: DesignTokens.Icons.weeklyInsight)
                    .font(.system(size: DesignSystem.Timeline.emptyIconSize))
                    .foregroundStyle(.appSecondary.opacity(DesignTokens.Metrics.emptyStateIconOpacity))
                Text(L10n.AI.Synthesis.noDocs)
                    .font(.subheadline)
                    .foregroundStyle(.appSecondary)
                
                if selectedFilterType != nil {
                    Button(action: {
                        HapticFeedback.shared.trigger(.selection)
                        withAnimation(.spring()) {
                            selectedFilterType = nil
                        }
                    }) {
                        HStack(spacing: DesignTokens.Spacing.tiny) {
                            Text(L10n.Search.all)
                                .font(.caption.bold())
                            Image(systemName: DesignTokens.Icons.arrowUturnLeft)
                                .font(.caption2)
                        }
                        .padding(.horizontal, DesignTokens.Spacing.medium)
                        .padding(.vertical, DesignTokens.Spacing.tightPadding)
                        .background(Capsule().fill(Color.appAccent.opacity(DesignTokens.SystemOpacity.disabled)))
                        .foregroundStyle(Color.appAccent)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, DesignTokens.Metrics.emptyStateVerticalPadding)
            .appContainer(background: DesignSystem.containerMaterial)
            .listRowBackground(Color.clear)
            .compactListRowInsets()
        } else {
            ForEach(docs, id: \.1.id) { type, doc in
                SynthesisDocRow(
                    doc: doc,
                    type: type,
                    editMode: editMode,
                    isSelected: selectedDocIDs.contains(doc.id),
                    onTap: {
                        if editMode == .active {
                            if selectedDocIDs.contains(doc.id) {
                                selectedDocIDs.remove(doc.id)
                            } else {
                                selectedDocIDs.insert(doc.id)
                            }
                        } else {
                            selectedDoc = doc
                            if idiom != .mac {
                                showOutput = true
                            }
                        }
                    },
                    onRename: {
                        docToRename = doc
                        newDocName = doc.name
                        showRenameDialog = true
                    },
                    onDelete: {
                        docToDelete = doc
                        showDeleteDocConfirm = true
                    }
                )
                .compactListRowInsets()
                .listRowBackground(
                    ZStack {
                        DesignSystem.containerMaterial
                        if doc.id != docs.last?.1.id {
                            VStack {
                                Spacer()
                                Divider()
                                    .background(Color.appBorder.opacity(DesignTokens.Colors.Opacity.secondaryOpacity))
                                    .padding(.horizontal, DesignTokens.Spacing.standardPadding)
                            }
                        }
                    }
                    .padding(.horizontal, DesignTokens.Spacing.standardPadding)
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.standardRadius))
                )
            }
        }
    }
    
    private var listHeader: some View {
        AppSectionHeader(
            title: L10n.AI.Synthesis.documentList,
            icon: DesignTokens.Icons.docText,
            trailing: AnyView(
                HStack(spacing: DesignTokens.Spacing.medium) {
                    if editMode == .active {
                        Button(action: {
                            HapticFeedback.shared.trigger(.warning)
                            showBatchDeleteConfirm = true
                        }) {
                            Text(L10n.Common.delete)
                                .font(.subheadline.bold())
                                .foregroundStyle(selectedDocIDs.isEmpty ? .appSecondary.opacity(DesignTokens.Colors.Opacity.disabledOpacity) : .red)
                        }
                        .disabled(selectedDocIDs.isEmpty)
                        .buttonStyle(.plain)

                        Button(action: {
                            HapticFeedback.shared.trigger(.warning)
                            showClearAllConfirm = true
                        }) {
                            Text(L10n.Common.Misc.clear)
                                .font(.subheadline.bold())
                                .foregroundStyle(.appSecondary)
                        }
                        .buttonStyle(.plain)
                        .confirmationDialog(L10n.AI.Synthesis.clearAllConfirm, isPresented: $showClearAllConfirm, titleVisibility: .visible) {
                            Button(L10n.Common.Misc.clear, role: .destructive) {
                                synthesisStore.clearAll()
                                HapticFeedback.shared.trigger(.success)
                            }
                            Button(L10n.Common.cancel, role: .cancel) { }
                        }
                    }

                    Button(action: {
                        HapticFeedback.shared.trigger(.selection)
                        withAnimation(DesignTokens.Animations.Interaction.standardAnimation) {
                            if editMode == .inactive {
                                editMode = .active
                            } else {
                                editMode = .inactive
                                selectedDocIDs.removeAll()
                            }
                        }
                    }) {
                        Text(editMode == .active ? L10n.Common.done : L10n.Common.edit)
                            .font(.subheadline.bold())
                            .foregroundStyle(Color.appAccent)
                    }
                    .buttonStyle(.plain)
                }
            )
        )
        .padding(.horizontal, DesignTokens.Spacing.tiny)
    }

    private func batchDelete() {
        synthesisStore.batchDeleteSynthesisDocs(ids: selectedDocIDs)
        selectedDocIDs.removeAll()
        editMode = .inactive
        HapticFeedback.shared.trigger(.success)
    }
}
