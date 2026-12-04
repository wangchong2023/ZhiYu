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
    @Dependency(\.toastService) private var toastManager
    @Binding var selection: SidebarSelection?
    @Binding var selectedTab: AppTab
    @Environment(AppStore.self) var store
    @Environment(Router.self) var router
    @Environment(SynthesisStore.self) var synthesisStore
    @EnvironmentObject var llmService: LLMService
    @Dependency(\.taskCenter) var taskCenter
    @State private var showOutput = false
    @State private var outputType: SynthesisStore.SynthesisType = .mindmap
    @State private var selectedDoc: SynthesisStore.SynthesisDocument?
    @Environment(ThemeManager.self) var themeManager
    @Environment(\.interfaceIdiom) private var idiom
    @Environment(\.openWindow) private var openWindow
    @State private var pdfURL: IdentifiableURL?

    @State private var exportError: String?
    @State private var showExportError = false
    @State private var docToRename: SynthesisStore.SynthesisDocument?
    @State private var newDocName = ""
    @State private var docToDelete: SynthesisStore.SynthesisDocument?
    @State private var showDeleteDocConfirm = false
    @State private var showRenameDialog = false
    
    @State private var editMode: SynthesisDocRow.EditMode = .inactive
    @State private var selectedDocIDs = Set<UUID>()
    @State private var showLimitAlert = false
    @State private var showNoPagesAlert = false
    @State private var expandedSynthesisSections: Set<SynthesisStore.SynthesisType> = Set(SynthesisStore.SynthesisType.allCases)
    @State private var showClearAllConfirm = false
    @State private var showBatchDeleteConfirm = false
    @State private var showLLMAlert = false
    @State private var selectedFilterType: SynthesisStore.SynthesisType?
    @State private var showPromptWorkshop = false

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
        VStack(spacing: .zero) {
            VStack(spacing: DesignTokens.Spacing.medium) {
                synthesisEntryView(columns: FeatureConstants.IngestGrid.macColumns)
                SynthesisTimelineView(taskCenter: taskCenter)
            }
            .padding(.horizontal, DesignTokens.Spacing.standardPadding)
            .padding(.top, DesignTokens.Spacing.standardPadding)
            .padding(.bottom, DesignTokens.Spacing.medium)

            Divider()

            if synthesisStore.allSortedDocuments.isEmpty {
                macEmptyDocumentsStage
            } else {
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 宽画布暂无已合成文档时的全宽居中引导舞台（避免左空框 + 右空画布的双空态割裂感）
    private var macEmptyDocumentsStage: some View {
        ScrollView {
            VStack(spacing: DesignTokens.Spacing.wide) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.appAccent.opacity(DesignTokens.Opacity.glass),
                                    Color.theme.purple.opacity(DesignTokens.Opacity.subtle)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: DesignTokens.IconSize.xxlarge, height: DesignTokens.IconSize.xxlarge)
                    Image(systemName: DesignTokens.Icons.sparkles)
                        .font(.title.weight(.semibold))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.appAccent, Color.theme.purple],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }

                VStack(spacing: DesignTokens.Spacing.small) {
                    Text(L10n.AI.Synthesis.noDocs)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.appText)
                    Text("\(store.pages.count) \(L10n.Vault.pageCountSuffix)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.appSecondary)
                }

                HStack(spacing: DesignTokens.Spacing.small) {
                    ForEach(SynthesisStore.SynthesisType.allCases) { type in
                        Label(type.title, systemImage: type.icon)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(type.formatColor)
                            .padding(.horizontal, DesignTokens.Spacing.medium)
                            .padding(.vertical, DesignTokens.Spacing.tiny)
                            .background(type.formatColor.opacity(DesignTokens.Opacity.subtle))
                            .clipShape(Capsule())
                    }
                }
            }
            .padding(DesignTokens.Spacing.giant)
            .frame(maxWidth: DesignTokens.Metrics.macReadableContentWidth)
            .appContainer(
                background: Color.appCard.opacity(DesignTokens.Opacity.dim),
                cornerRadius: DesignTokens.Metrics.dashboardRadius,
                padding: false
            )
            .padding(.horizontal, DesignTokens.Spacing.wide)
            .padding(.vertical, DesignTokens.Spacing.giant)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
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
    
    @ViewBuilder
    private var outputSheet: some View {
        AppSheetContainer(title: selectedDoc?.name ?? L10n.AI.Synthesis.title, mode: .inspector()) {
            Group {
                if let doc = selectedDoc {
                    SynthesisOutputContent(doc: doc)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let doc = selectedDoc, !doc.sourcePageIDs.isEmpty {
                    SynthesisSourcePagesBar(
                        sourcePageIDs: doc.sourcePageIDs,
                        store: store,
                        onNavigate: { pageID in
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
                    )
                }
            }
        } headerActions: {
            HStack(spacing: DesignTokens.Spacing.small) {
                Button {
                    if let doc = selectedDoc {
                        AppPasteboard.string = doc.content
                        HapticFeedback.shared.trigger(.success)
                    }
                } label: {
                    Image(systemName: DesignTokens.Icons.copy)
                }
                .buttonStyle(.plain)
                Button { exportAction() } label: {
                    Image(systemName: DesignTokens.Icons.export)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func exportAction() {
        guard let doc = selectedDoc else { return }
        Task {
            do {
                let url = try await synthesisStore.exportSynthesisDocument(doc)
                await MainActor.run { 
                    self.pdfURL = IdentifiableURL(url: url)
                    HapticFeedback.shared.trigger(.success) 
                }
            } catch {
                await MainActor.run { 
                    self.exportError = error.localizedDescription
                    self.showExportError = true 
                }
            }
        }
    }

    private func synthesisEntryView(columns: Int) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            AppSectionHeader(
                title: L10n.AI.Synthesis.actions,
                icon: DesignTokens.Icons.wand,
                trailing: AnyView(
                    Button(action: {
                        HapticFeedback.shared.trigger(.selection)
                        showPromptWorkshop = true
                    }) {
                        HStack(spacing: DesignTokens.Spacing.tiny) {
                            Image(systemName: DesignTokens.Icons.promptWorkshop)
                            Text(L10n.AI.Prompt.Factory.title)
                                .font(.caption.bold())
                        }
                        .foregroundStyle(Color.appAccent)
                    }
                    .buttonStyle(.plain)
                )
            )
            .padding(.horizontal, DesignTokens.Spacing.tiny)
            
            AppAdaptiveGrid(
                desktopColumns: columns,
                spacing: DesignTokens.Spacing.medium
            ) {
                ForEach(SynthesisStore.SynthesisType.allCases) { type in
                    SynthesisActionButton(type: type, 
                                         store: store, 
                                         showNoPagesAlert: $showNoPagesAlert, 
                                         showLimitAlert: $showLimitAlert,
                                         showLLMAlert: $showLLMAlert,
                                         selectedFilterType: $selectedFilterType,
                                         selectedDoc: $selectedDoc,
                                         showOutput: $showOutput)
                }
            }
            .appContainer(padding: true)
        }
        .appAdaptiveSheet(isPresented: $showPromptWorkshop, preset: .standard) {
            AppSheetContainer(title: L10n.AI.Prompt.Factory.title, mode: .inspector()) {
                PromptWorkshopView()
            }
        }
    }
}

// MARK: - 列表行内边距辅助
private extension View {
    /// 标准列表行内边距（消除 SynthesisView 内重复的 listRowInsets + listRowBackground 链）
    func standardListRowInsets() -> some View {
        self.listRowInsets(EdgeInsets(top: 0, leading: DesignTokens.Spacing.standardPadding, bottom: DesignTokens.Spacing.loosePadding, trailing: DesignTokens.Spacing.standardPadding))
            .listRowBackground(Color.clear)
    }

    /// 紧凑列表行内边距（bottom=0，用于空状态与条目行）
    func compactListRowInsets() -> some View {
        self.listRowInsets(EdgeInsets(top: 0, leading: DesignTokens.Spacing.standardPadding, bottom: 0, trailing: DesignTokens.Spacing.standardPadding))
    }

}
