//
//  UserProfileView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/06/11.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：个人资料展示与编辑视图，包含头像选择与上传、昵称修改，以及套餐限额监控。
//

import SwiftUI
import PhotosUI
import UFPDesignSystem
import Dependencies
import UFPCore

/// 个人资料及套餐详情视图
@MainActor
public struct UserProfileView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.interfaceIdiom) private var idiom
    @Environment(AuthService.self) private var authService
    @Environment(ThemeManager.self) var themeManager
    @Environment(AppStore.self) private var store
    @Environment(KnowledgeStore.self) private var knowledgeStore
    @Environment(VaultService.self) private var vaultService
    @Environment(SynthesisStore.self) private var synthesisStore
    @Dependency(\.keyStore) private var keyStore: (any KeyStoreProtocol)?

    // MARK: - 状态属性

    /// 头像彩虹呼吸渐变发光的动画状态，用于触发头像外边框特效
    @State private var isAnimatingGlow = false

    /// 当前编辑的昵称
    @State private var nickname: String = ""
    /// 当前选择的性别（0:未知, 1:男, 2:女）
    @State private var gender: Int = 0
    /// 当前选择的生日
    @State private var birthday: Date = Date()
    /// 用户通过 PhotosPicker 选中的图片项
    @State private var selectedItem: PhotosPickerItem?
    /// 是否正在上传头像
    @State private var isUploading = false
    /// 是否正在保存资料
    @State private var isSaving = false
    /// Toast 提示文字
    @State private var toastMessage: String?
    /// 是否显示 Toast
    @State private var showToastOverlay = false

    // MARK: - 初始化

    public init() {}

    // MARK: - 头像选择标签

    /// 打开相册的胶囊按钮标签
    /// - Note: `nonisolated` 使属性可在 `@Sendable` 闭包（PhotosPicker label）中引用。
    ///   内部仅使用 `nonisolated` 的 `Text`/`font`/`foregroundStyle`/`padding`/`background`/`clipShape`，
    ///   不调用 `@MainActor` 方法。
    private nonisolated var avatarPickerLabel: some View {
        Text(L10n.Auth.avatar)
            .font(.caption.bold())
            .foregroundStyle(.appAccent)
            .padding(.horizontal, DesignTokens.Spacing.medium)
            .padding(.vertical, DesignTokens.Spacing.tiny)
            .background(Color.appAccent.opacity(DesignTokens.Opacity.subtle))
            .clipShape(Capsule())
    }

    // MARK: - 视图主体

    public var body: some View {
        ZStack {
            themeManager.pageBackground()
                .ignoresSafeArea()

            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: DesignTokens.Spacing.large) {
                        // 1. 头像区
                        avatarSection

                        // 2. 基本信息表单
                        infoFormSection
                        
                        // 3. 知识资产统计与活跃度看板（用于充实大屏设备底部的留白空间）
                        statisticsSection

                        // 4. 成就勋章墙内嵌区块（与资产大盘同风格，iOS / macOS 独立窗口直接展示）
                        ProfileMedalWallSection()
                    }
                    .padding(DesignTokens.Spacing.medium)
                    .appDesktopReadableWidth(DesignTokens.Metrics.macReadableContentWidth)
                }

            }

            // 提示弹窗（使用正确签名：isLoading + message）
            AppLoadingOverlay(
                isLoading: showToastOverlay,
                message: toastMessage
            )
            .transition(.opacity)
        }
        .navigationTitle(L10n.Auth.profileAndQuota)
        .appNavigationBarTitleDisplayMode(.inline)
        .toolbar {
            if idiom != .mac {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Common.cancel) {
                        dismiss()
                    }
                    .disabled(isSaving)
                }
            }

            ToolbarItem(placement: .confirmationAction) {
                if isSaving {
                    ProgressView()
                } else {
                    Button(idiom == .mac ? L10n.Common.save : L10n.Common.done) {
                        handleProfileSave()
                    }
                }
            }
        }
        .onAppear {
            // 从当前登录用户初始化昵称、性别、生日
            if let user = authService.currentUser {
                nickname = user.name
                gender = user.gender ?? 0
                
                if let birthdayString = user.birthday,
                   let date = DateFormatterFactory.shared.date(from: birthdayString, format: "yyyy-MM-dd") {
                    birthday = date
                }
            }
            // 确保首次启动时间已记录（副作用隔离，不在计算属性中执行）
            ensureFirstLaunchRecorded()
        }
        .onChange(of: selectedItem) { _, newItem in
            if let item = newItem {
                handleAvatarUpload(item)
            }
        }
    }

    // MARK: - 子视图组件

    /// 头像修改区域（包含 PhotosPicker 触发与上传 Loading 覆层）
    private var avatarSection: some View {
        VStack(spacing: DesignTokens.Spacing.small) {
            ZStack {
                // 显示现有头像或默认占位图
                if let avatarURL = authService.currentUser?.avatarURL {
                    AsyncImage(url: avatarURL) { image in
                        image
                            .resizable()
                            .scaledToFill()
                    } placeholder: {
                        ProgressView()
                    }
                    .frame(width: DesignTokens.ComponentSpacing.emptyStateImageHalf, height: DesignTokens.ComponentSpacing.emptyStateImageHalf)
                    .clipShape(Circle())
                } else {
                    Image(systemName: DesignTokens.Icons.personCropFill)
                        .resizable()
                        .scaledToFit()
                        .frame(width: DesignTokens.ComponentSpacing.emptyStateImageHalf, height: DesignTokens.ComponentSpacing.emptyStateImageHalf)
                        .foregroundStyle(.appSecondary)
                }

                // 上传过程中显示遮罩
                if isUploading {
                    Circle()
                        .fill(Color.theme.black.opacity(DesignTokens.Opacity.disabled))
                        .frame(width: DesignTokens.ComponentSpacing.emptyStateImageHalf, height: DesignTokens.ComponentSpacing.emptyStateImageHalf)
                    ProgressView()
                        .tint(.white)
                }
            }
            .overlay(
                Circle()
                    // 使用彩虹色线性渐变绘制外环，打造暗黑高科技星空设计感
                    .stroke(
                        LinearGradient(
                            colors: [Color.theme.red, Color.theme.orange, Color.theme.yellow, Color.theme.green, Color.theme.blue, Color.theme.purple],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: DesignTokens.SystemStroke.selected
                    )
                    // 绑定发光呼吸动效：通过动态切换阴影的透明度模拟发光呼吸
                    .shadow(
                        color: Color.appAccent.opacity(isAnimatingGlow ? DesignTokens.Colors.Opacity.glassOpacity : DesignTokens.Colors.subtleOpacity),
                        radius: 6
                    )
            )
            .onAppear {
                // 开启无限循环的呼吸缓动动画，控制发光强弱
                withAnimation(.easeInOut(duration: DesignTokens.Animations.ambientBreathDuration).repeatForever(autoreverses: true)) {
                    isAnimatingGlow = true
                }
            }

            // 打开相册的胶囊按钮
            PhotosPicker(
                selection: $selectedItem,
                matching: .images,
                photoLibrary: .shared()
            ) {
                avatarPickerLabel
            }
            .disabled(isUploading)
        }
        .padding(.vertical, DesignTokens.Spacing.medium)
    }

    /// 昵称修改表单区域
    private var infoFormSection: some View {
        AppCard {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.large) {
                // 账号 ID (不可修改)
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                    FormLabelRow(icon: DesignTokens.Icons.entity, title: L10n.Auth.accountId, iconColor: Color.theme.gray)
                    Text(authService.currentUser?.id.uuidString ?? "-")
                        .font(.subheadline)
                        .foregroundStyle(.appText)
                        .textSelection(.enabled)
                }
                
                // 手机号（如果通过短信登录则展示，不可修改）
                if let phone = authService.currentUser?.phone, !phone.isEmpty {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                        FormLabelRow(icon: DesignTokens.Icons.phoneFill, title: L10n.Auth.phoneLabel, iconColor: Color.theme.gray)
                        Text(phone)
                            .font(.subheadline)
                            .foregroundStyle(.appText)
                    }
                }

                // 昵称修改
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                    FormLabelRow(icon: DesignTokens.Icons.person, title: L10n.Auth.nickname, iconColor: Color.theme.accent)

                    // AppTextField 正确参数顺序：placeholder: 在前，text: 在后
                    AppTextField(
                        placeholder: L10n.Auth.nicknamePlaceholder,
                        text: $nickname
                    )
                    .accessibilityIdentifier("nicknameTextField")
                }
                
                // 性别选择
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                    FormLabelRow(icon: DesignTokens.Icons.persons, title: L10n.Auth.gender, iconColor: Color.theme.accent)
                    
                    Picker("", selection: $gender) {
                        Text(L10n.Auth.genderSecret).tag(0)
                        Text(L10n.Auth.genderMale).tag(1)
                        Text(L10n.Auth.genderFemale).tag(2)
                    }
                    .pickerStyle(.segmented)
                }
                
                // 生日选择
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                    FormLabelRow(icon: DesignTokens.Icons.calendar, title: L10n.Auth.birthday, iconColor: Color.theme.accent)
                    
                    DatePicker("", selection: $birthday, displayedComponents: .date)
                        .labelsHidden()
                        .environment(\.locale, Locale.current)
                }
            }
            .padding(DesignTokens.Spacing.medium)
        }
    }

    /// 知识资产统计与活跃度仪表卡 (用以充实页面大屏留白，提供真实的资产和活跃指标)
    private var statisticsSection: some View {
        AppCard {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                // 模块页头
                HStack(spacing: DesignTokens.SystemSpacing.element) {
                    Image(systemName: DesignTokens.Icons.chartLine)
                        .foregroundStyle(Color.theme.accent)
                    Text(L10n.Auth.statsBoard)
                        .font(.headline.bold())
                        .foregroundStyle(.primary)
                }
                .padding(.bottom, DesignTokens.SystemSpacing.tiny)
                
                // 2x2 网格，清晰统计用户的知识库状况
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: DesignTokens.Spacing.medium) {
                    MetricTile(
                        title: L10n.Auth.statsNotebooks,
                        value: "\(vaultService.vaults.count)",
                        icon: DesignTokens.Icons.booksVerticalFill,
                        iconColor: Color.theme.blue,
                        valueColor: .primary
                    )
                    MetricTile(
                        title: L10n.Auth.statsPages,
                        value: "\(knowledgeStore.totalPages)",
                        icon: DesignTokens.Icons.docTextFill,
                        iconColor: Color.theme.green,
                        valueColor: .primary
                    )
                    MetricTile(
                        title: L10n.Auth.statsSynthesis,
                        value: "\(synthesisStore.allSortedDocuments.count)",
                        icon: DesignTokens.Icons.sparkles,
                        iconColor: Color.theme.purple,
                        valueColor: .primary
                    )
                    MetricTile(
                        title: L10n.Auth.statsActiveDays,
                        value: "\(activeDays)",
                        icon: DesignTokens.Icons.calendarDayTimeline,
                        iconColor: Color.theme.orange,
                        valueColor: .primary
                    )
                }
            }
            .padding(DesignTokens.Spacing.medium)
        }
    }

    /// 活跃天数逻辑：初次启动时在本地存储中打点，自动计算距今的累积使用天数
    /// - Note: 副作用（写入 firstLaunchTime）已迁移至 `ensureFirstLaunchRecorded()`，由 `onAppear` 调用，
    ///   计算属性本身保持纯函数语义。
    private var activeDays: Int {
        let key = AppConstants.Keys.Storage.firstLaunchTime
        guard let time = keyStore?.object(forKey: key) as? Date else {
            return 1
        }
        let diff = Calendar.current.dateComponents([.day], from: time, to: Date())
        let rawDays = (diff.day ?? 0) + 1
        // 时间回拨时 rawDays 可能为负或零，返回 1 表示「至少 1 天」并记录异常
        return max(1, rawDays)
    }

    /// 确保首次启动时间已记录（副作用隔离，由 onAppear 调用）
    private func ensureFirstLaunchRecorded() {
        let key = AppConstants.Keys.Storage.firstLaunchTime
        if keyStore?.object(forKey: key) == nil {
            keyStore?.set(Date(), forKey: key)
        }
    }

    // MARK: - 业务操作

    /// 从 PhotosPicker 选取图片后触发上传流程
    private func handleAvatarUpload(_ item: PhotosPickerItem) {
        Task {
            isUploading = true
            presentToast(L10n.Auth.uploadingAvatar)
            do {
                if let data = try await item.loadTransferable(type: Data.self) {
                    // 头像已由 uploadAvatar 内部本地持久化为 Base64 Data URL 并更新本地用户，不再回传后端
                    if await authService.uploadAvatar(imageData: data) != nil {
                        presentToast(L10n.Auth.uploadSuccess)
                    } else {
                        presentToast(L10n.Auth.uploadFailed)
                    }
                }
            } catch {
                presentToast(L10n.Auth.uploadFailed)
            }
            isUploading = false
        }
    }

    /// 点击"保存修改"后触发昵称（及现有头像 URL）、性别和生日更新
    private func handleProfileSave() {
        Task {
            isSaving = true
            let birthdayString = DateFormatterFactory.shared.string(from: birthday, format: "yyyy-MM-dd")
            
            let success = await authService.updateUserProfile(
                nickname: nickname,
                avatar: nil,
                gender: gender,
                birthday: birthdayString
            )
            isSaving = false
            if success {
                presentToast(L10n.Auth.saveSuccess)
                // 延迟 1.2 秒后自动关闭 Sheet
                let autoDismissDelaySeconds: Double = 1.2
                try? await Task.sleep(for: .seconds(autoDismissDelaySeconds))
                dismiss()
            } else {
                presentToast(L10n.Auth.saveFailed)
            }
        }
    }

    /// 展示 Toast 覆层（2 秒后自动消失）
    private func presentToast(_ message: String) {
        toastMessage = message
        withAnimation {
            showToastOverlay = true
        }
        Task {
            let toastDisplayDurationSeconds: Double = 2.0
            try? await Task.sleep(for: .seconds(toastDisplayDurationSeconds))
            withAnimation {
                showToastOverlay = false
                toastMessage = nil
            }
        }
    }
}
