//
//  SynthesisControlSheet.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/08/01.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：合成前控制维度弹窗 Sheet（篇幅深度、目标受众、语气风格调节）。
//

import SwiftUI
import UFPDesignSystem

struct SynthesisControlSheet: View {
    let type: SynthesisStore.SynthesisType
    let onConfirm: (SynthesisControlOptions) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var options = SynthesisControlOptions()

    var body: some View {
        AppSheetContainer(
            title: L10n.AI.Synthesis.Control.title,
            mode: .form(
                primaryTitle: L10n.AI.Synthesis.Control.startSynthesis,
                onPrimary: {
                    onConfirm(options)
                    dismiss()
                }
            )
        ) {
            Form {
                Section {
                    TextField(type.customPromptPlaceholder, text: $options.customPrompt, axis: .vertical)
                        .lineLimit(3...6)
                        .font(.subheadline)
                } header: {
                    Text(L10n.AI.Synthesis.Control.describeSynthesisType(type.title))
                        .foregroundStyle(.appSecondary)
                }
                .appListRowBackground()

                Section {
                    segmentedPicker(header: L10n.AI.Synthesis.Control.depth, selection: $options.depth) {
                        Text(L10n.AI.Synthesis.Control.Depth.concise).tag(SynthesisControlOptions.Depth.concise)
                        Text(L10n.AI.Synthesis.Control.Depth.standard).tag(SynthesisControlOptions.Depth.standard)
                        Text(L10n.AI.Synthesis.Control.Depth.detailed).tag(SynthesisControlOptions.Depth.detailed)
                    }
                } header: {
                    Text(L10n.AI.Synthesis.Control.depth)
                        .foregroundStyle(.appSecondary)
                }
                .appListRowBackground()

                Section {
                    segmentedPicker(header: L10n.AI.Synthesis.Control.audience, selection: $options.audience) {
                        Text(L10n.AI.Synthesis.Control.Audience.beginner).tag(SynthesisControlOptions.Audience.beginner)
                        Text(L10n.AI.Synthesis.Control.Audience.professional).tag(SynthesisControlOptions.Audience.professional)
                        Text(L10n.AI.Synthesis.Control.Audience.executive).tag(SynthesisControlOptions.Audience.executive)
                    }
                } header: {
                    Text(L10n.AI.Synthesis.Control.audience)
                        .foregroundStyle(.appSecondary)
                }
                .appListRowBackground()

                Section {
                    segmentedPicker(header: L10n.AI.Synthesis.Control.tone, selection: $options.tone) {
                        Text(L10n.AI.Synthesis.Control.Tone.academic).tag(SynthesisControlOptions.Tone.academic)
                        Text(L10n.AI.Synthesis.Control.Tone.professional).tag(SynthesisControlOptions.Tone.professional)
                        Text(L10n.AI.Synthesis.Control.Tone.casual).tag(SynthesisControlOptions.Tone.casual)
                    }
                } header: {
                    Text(L10n.AI.Synthesis.Control.tone)
                        .foregroundStyle(.appSecondary)
                }
                .appListRowBackground()
            }
            .tint(Color.appAccent)
            .appGroupedFormStyle()
            .scrollContentBackground(.hidden)
        }
    }

    /// 分段选择器（消除重复的 Picker + .pickerStyle(.segmented) 链）
    private func segmentedPicker<SelectionValue: Hashable, Content: View>(
        header: String,
        selection: Binding<SelectionValue>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        Picker(header, selection: selection, content: content)
            .labelsHidden()
            .pickerStyle(.segmented)
    }
}
