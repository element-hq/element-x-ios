//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial
// Please see LICENSE files in the repository root for full details.
//

import Compound
import PhotosUI
import SwiftUI

struct BugReportScreen: View {
    @State private var selectedScreenshot: PhotosPickerItem?
    
    @Bindable var context: BugReportScreenViewModel.Context
    
    var canSendLogFiles: Bool {
        context.viewState.canSendLogFiles
    }
    
    var photosPickerTitle: String {
        context.viewState.screenshot == nil ? L10n.screenBugReportAttachScreenshot : L10n.screenBugReportEditScreenshot
    }
    
    var body: some View {
        Form {
            textFieldSection
            attachScreenshotSection
            sendLogsSection
            canContactSection
        }
        .disabled(context.viewState.shouldDisableInteraction)
        .scrollDismissesKeyboard(.immediately)
        .compoundList()
        .navigationTitle(L10n.commonReportAProblem)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .interactiveDismissDisabled()
        .task(id: selectedScreenshot) {
            guard let selectedScreenshot else { return }
            let data = try? await selectedScreenshot.loadTransferable(type: Data.self)
            guard !Task.isCancelled else { return }
            // Clear the selection so that picking the same item again triggers a new load.
            self.selectedScreenshot = nil
            if let data, let image = UIImage(data: data) {
                context.send(viewAction: .attachScreenshot(image))
            }
        }
    }
    
    private var textFieldSection: some View {
        Section {
            ListRow(label: .plain(title: L10n.screenBugReportEditorPlaceholder),
                    kind: .textField(text: $context.reportText, axis: .vertical))
                .lineLimit(4, reservesSpace: true)
                .accessibilityIdentifier(A11yIdentifiers.bugReportScreen.report)
        } footer: {
            Text(L10n.screenBugReportEditorDescription)
                .compoundListSectionFooter()
        }
    }
    
    private var sendLogsSection: some View {
        Section {
            if canSendLogFiles {
                ListRow(label: .plain(title: L10n.screenBugReportIncludeLogs),
                        kind: .toggle($context.includeLogs))
                    .disabled(!context.viewState.canChangeIncludeLogs)
                    .accessibilityIdentifier(A11yIdentifiers.bugReportScreen.sendLogs)
            }
            ListRow(label: .plain(title: L10n.screenBugReportViewLogs),
                    kind: .navigationLink { context.send(viewAction: .viewLogs) })
                .accessibilityIdentifier(A11yIdentifiers.bugReportScreen.sendLogs)
        } footer: {
            if canSendLogFiles {
                Text(L10n.screenBugReportLogsDescription)
                    .compoundListSectionFooter()
            } else {
                Label(L10n.screenBugReportIncludeLogsError, icon: \.errorSolid, iconSize: .xSmall, relativeTo: .compound.bodySM)
                    .foregroundStyle(.compound.textCriticalPrimary)
                    .compoundListSectionFooter()
            }
        }
    }
    
    private var canContactSection: some View {
        Section {
            ListRow(label: .plain(title: L10n.screenBugReportContactMeTitle),
                    kind: .toggle($context.canContact))
                .accessibilityIdentifier(A11yIdentifiers.bugReportScreen.canContact)
        } footer: {
            Text(L10n.screenBugReportContactMe)
                .compoundListSectionFooter()
        }
    }
    
    private var attachScreenshotSection: some View {
        Section {
            ListRow(kind: .custom {
                PhotosPicker(selection: $selectedScreenshot,
                             matching: .screenshots,
                             photoLibrary: .shared()) {
                    // The label builder isn't isolated in SwiftUI's signature but is only ever called on the main actor.
                    MainActor.assumeIsolated {
                        ListRowLabel.plain(title: photosPickerTitle)
                    }
                }
            })
            .accessibilityIdentifier(A11yIdentifiers.bugReportScreen.attachScreenshot)
        } footer: {
            if let screenshot = context.viewState.screenshot {
                Image(uiImage: screenshot)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 100)
                    .cornerRadius(4)
                    .accessibilityIdentifier(A11yIdentifiers.bugReportScreen.screenshot)
                    .accessibilityLabel(L10n.screenBugReportA11yScreenshot)
                    .overlay(alignment: .topTrailing) {
                        Button(action: removeScreenshot) {
                            CompoundIcon(\.close, size: .small, relativeTo: .compound.bodyMD)
                                .foregroundStyle(.compound.iconSecondary)
                                .background {
                                    Circle().fill(.compound.bgCanvasDefaultLevel1)
                                }
                        }
                        .offset(x: 10, y: -10)
                        .accessibilityLabel(UntranslatedL10n.screenBugReportA11yRemoveScreenshot)
                        .accessibilityIdentifier(A11yIdentifiers.bugReportScreen.removeScreenshot)
                    }
                    .padding(.vertical, 16)
                    .padding(.horizontal, 16)
                    .listRowInsets(ListRowPadding.insets)
            }
        }
    }
    
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if context.viewState.isModallyPresented {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.actionCancel) {
                    context.send(viewAction: .cancel)
                }
                .accessibilityIdentifier(A11yIdentifiers.bugReportScreen.cancel)
            }
        }
        
        ToolbarItem(placement: .confirmationAction) {
            Button(L10n.actionSend) {
                context.send(viewAction: .submit)
            }
            .disabled(context.reportText.count < 5)
            .disabled(context.viewState.shouldDisableInteraction)
        }
    }
    
    private func removeScreenshot() {
        // Cancels any in-flight load so it can't re-attach the screenshot.
        selectedScreenshot = nil
        context.send(viewAction: .removeScreenshot)
    }
}

// MARK: - Previews

struct BugReportScreen_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        ElementNavigationStack {
            BugReportScreen(context: BugReportScreenViewModel(flow: .userSession(UserSessionMock(.init())),
                                                              bugReportService: BugReportServiceMock(.init()),
                                                              bugReportHook: DefaultBugReportHook(),
                                                              screenshot: nil,
                                                              isModallyPresented: false).context)
        }
        .previewDisplayName("Without Screenshot")
        
        ElementNavigationStack {
            BugReportScreen(context: BugReportScreenViewModel(flow: .userSession(UserSessionMock(.init())),
                                                              bugReportService: BugReportServiceMock(.init()),
                                                              bugReportHook: DefaultBugReportHook(),
                                                              screenshot: Asset.Images.appLogo.image,
                                                              isModallyPresented: false).context)
        }
        .previewDisplayName("With Screenshot")
    }
}
