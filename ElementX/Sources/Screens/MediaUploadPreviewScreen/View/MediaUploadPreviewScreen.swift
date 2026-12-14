//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AVFoundation
import Combine
import Compound
import GameController
import Mantis
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

struct MediaUploadPreviewScreen: View {
    @Bindable var context: MediaUploadPreviewScreenViewModel.Context
    
    @State private var captionWarningFrame: CGRect = .zero
    @State private var currentIndex = 0
    @FocusState private var isComposerFocussed
    
    private var title: String {
        ProcessInfo.processInfo.isiOSAppOnMac ? context.viewState.title ?? "" : ""
    }
    
    /// Matches the dark chrome of the QLPreviewController. Scoped to the sheet rather than
    /// using `preferredColorScheme` which leaks into the whole app if the sheet fails to present.
    private var colorSchemeOverride: ColorScheme? {
        ProcessInfo.processInfo.isiOSAppOnMac ? nil : .dark
    }
    
    var body: some View {
        ElementNavigationStack {
            mainContent
                .id(context.viewState.mediaURLs)
                .ignoresSafeArea(edges: [.horizontal])
                .overlay(alignment: .top) { galleryBadge }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    composer
                        .padding(.horizontal, 12)
                        .padding(.vertical, 16)
                        .background() // Don't use compound so we match the QLPreviewController.
                }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .disabled(context.viewState.shouldDisableInteraction)
                .interactiveDismissDisabled()
                .presentationBackground(.background) // Fix a bug introduced by the caption warning.
                .presentationColorScheme(colorSchemeOverride)
                .onAppear(perform: focusComposerIfHardwareKeyboardConnected)
                .alert(item: $context.alertInfo)
        }
        // Outside the stack: declared inside it, SwiftUI rebuilds the editor on rotation and when the app goes to or from the background.
        .sheet(item: $context.presentedEditor) { editor in
            editorSheet(for: editor)
        }
    }
    
    @ViewBuilder
    private func editorSheet(for editor: MediaUploadPreviewEditor) -> some View {
        switch editor {
        case .crop(let index):
            ImageEditorView(imageURL: context.viewState.mediaURLs[index]) { croppedImage in
                context.send(viewAction: .editedMedia(image: croppedImage, index: index))
                context.presentedEditor = nil
            } onCancel: {
                context.presentedEditor = nil
            }
            .ignoresSafeArea()
            .presentationColorScheme(colorSchemeOverride)
            // Make sure out of bound error alerts are shown even if the sheet is presented
            .alert(item: $context.alertInfo)
        case .draw(let index):
            ImageDrawingEditor(imageURL: context.viewState.mediaURLs[index]) {
                context.send(viewAction: .savingDrawing)
                context.presentedEditor = nil
            } onSaveFinished: { didDraw in
                context.send(viewAction: .savedDrawing(index: index, didDraw: didDraw))
            } onCancel: {
                context.presentedEditor = nil
            }
            .ignoresSafeArea()
            .interactiveDismissDisabled()
            .presentationColorScheme(colorSchemeOverride)
            .alert(item: $context.alertInfo)
        }
    }
    
    @ViewBuilder
    private var galleryBadge: some View {
        if context.viewState.mediaURLs.count > 1 {
            Text(L10n.screenMediaUploadPreviewItemCount(currentIndex + 1, context.viewState.mediaURLs.count))
                .font(.compound.bodySMSemibold)
                .foregroundStyle(.compound.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.compound.bgCanvasDefault.opacity(0.85), in: .capsule)
                .padding(.top, 12)
        }
    }
    
    @ViewBuilder
    private var mainContent: some View {
        if ProcessInfo.processInfo.isiOSAppOnMac {
            Text(title)
                .font(.compound.headingMD)
                .foregroundColor(.compound.textSecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            PreviewView(mediaURLs: context.viewState.mediaURLs,
                        title: context.viewState.title,
                        mediaEditVersion: context.viewState.mediaEditVersion,
                        currentIndex: $currentIndex)
        }
    }
    
    private var composer: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                MessageComposerTextField(placeholder: L10n.richTextEditorComposerCaptionPlaceholder,
                                         text: $context.caption,
                                         presendCallback: $context.presendCallback,
                                         selectedRange: $context.selectedRange,
                                         maxHeight: ComposerConstant.maxHeight,
                                         keyHandler: handleKeyPress) { _ in }
                    .focused($isComposerFocussed)
                
                if context.viewState.shouldShowCaptionWarning {
                    captionWarningButton
                }
            }
            .messageComposerStyle()
            
            SendButton {
                context.send(viewAction: .send)
            }
            .accessibilityLabel(L10n.actionSend)
            .accessibilityIdentifier(A11yIdentifiers.mediaUploadPreviewScreen.send)
        }
    }
    
    private var captionWarningButton: some View {
        Button {
            context.isPresentingMediaCaptionWarning = true
        } label: {
            CompoundIcon(\.infoSolid, size: .xSmall, relativeTo: .compound.bodyLG)
        }
        .accessibilityLabel(L10n.a11yInfo)
        .tint(.compound.iconCriticalPrimary)
        .popover(isPresented: $context.isPresentingMediaCaptionWarning, arrowEdge: .bottom) {
            captionWarningContent
                .presentationDetents([.height(captionWarningFrame.height)])
                .presentationDragIndicator(.visible)
                .padding(.top, 19) // For the drag indicator
                .presentationBackground(.compound.bgCanvasDefault)
                .presentationColorScheme(colorSchemeOverride)
        }
    }
    
    var captionWarningContent: some View {
        VStack(spacing: 0) {
            VStack(spacing: 16) {
                BigIcon(icon: \.infoSolid, style: .alertSolid)
                
                Text(L10n.screenMediaUploadPreviewCaptionWarning)
                    .font(.compound.bodyMD)
                    .foregroundStyle(.compound.textPrimary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(24)
            .padding(.bottom, 8)
            
            Button(L10n.actionOk) {
                context.isPresentingMediaCaptionWarning = false
            }
            .buttonStyle(.compound(.secondary))
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .readFrame($captionWarningFrame)
    }
    
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button { context.send(viewAction: .cancel) } label: {
                Text(L10n.actionCancel)
            }
            .accessibilityIdentifier(A11yIdentifiers.mediaUploadPreviewScreen.cancel)
        }
        
        if isCurrentMediaImage {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { context.presentedEditor = .crop(index: currentIndex) } label: {
                    CompoundIcon(\.crop)
                }
                
                if isCurrentMediaDrawable {
                    Button { context.presentedEditor = .draw(index: currentIndex) } label: {
                        CompoundIcon(\.edit)
                    }
                    .accessibilityLabel(L10n.screenMediaUploadPreviewA11yDraw)
                }
            }
        }
    }
    
    private var isCurrentMediaImage: Bool {
        guard context.viewState.mediaURLs.indices.contains(currentIndex) else {
            return false
        }
        
        let url = context.viewState.mediaURLs[currentIndex]
        
        guard let type = UTType(filenameExtension: url.pathExtension) else {
            return false
        }
        
        return type.conforms(to: .image)
    }
    
    private var isCurrentMediaDrawable: Bool {
        context.viewState.drawableMediaIndices.contains(currentIndex)
    }
    
    private func handleKeyPress(_ key: UIKeyboardHIDUsage) {
        switch key {
        case .keyboardReturnOrEnter:
            context.send(viewAction: .send)
        case .keyboardEscape:
            context.send(viewAction: .cancel)
        default:
            break
        }
    }
    
    private func focusComposerIfHardwareKeyboardConnected() {
        // The simulator always detects the hardware keyboard as connected
        #if !targetEnvironment(simulator)
        if GCKeyboard.coalesced != nil {
            MXLog.info("Hardware keyboard is connected")
            isComposerFocussed = true
        }
        #endif
    }
}

private struct PreviewView: UIViewControllerRepresentable {
    let mediaURLs: [URL]
    let title: String?
    let mediaEditVersion: Int
    @Binding var currentIndex: Int
    
    func makeUIViewController(context: Context) -> UIViewController {
        let previewController = PreviewViewController(currentIndex: $currentIndex)
        previewController.dataSource = context.coordinator
        previewController.delegate = context.coordinator
        
        if ProcessInfo.processInfo.isiOSAppOnMac {
            return previewController
        } else {
            return UINavigationController(rootViewController: previewController)
        }
    }
    
    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        guard context.coordinator.mediaEditVersion != mediaEditVersion else {
            return
        }
        
        context.coordinator.mediaEditVersion = mediaEditVersion
        
        let previewController = (uiViewController as? UINavigationController)?.viewControllers.first as? QLPreviewController
            ?? uiViewController as? QLPreviewController
        previewController?.reloadData()
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(view: self)
    }
    
    class Coordinator: NSObject, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
        let view: PreviewView
        var mediaEditVersion: Int
        
        init(view: PreviewView) {
            self.view = view
            mediaEditVersion = view.mediaEditVersion
        }
        
        // MARK: - QLPreviewControllerDataSource
        
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
            view.mediaURLs.count
        }
        
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            let url = view.mediaURLs[index]
            // Use a descriptive title instead of the file name so VoiceOver doesn't read a cryptic name.
            return PreviewItem(previewItemURL: url, previewItemTitle: previewItemTitle(for: url))
        }
        
        private func previewItemTitle(for url: URL) -> String? {
            guard let type = UTType(filenameExtension: url.pathExtension) else { return view.title }
            if type.conforms(to: .image) {
                return L10n.a11yPhotoPreview
            }
            if type.conforms(to: .movie) || type.conforms(to: .video) {
                return L10n.a11yVideoPreview
            }
            return view.title
        }
        
        // MARK: - QLPreviewControllerDelegate
        
        func previewController(_ controller: QLPreviewController, editingModeFor previewItem: QLPreviewItem) -> QLPreviewItemEditingMode {
            .disabled
        }
    }
}

private class PreviewItem: NSObject, QLPreviewItem {
    nonisolated let previewItemURL: URL? // nonisolated as QuickLook can call from any thread (macOS 26).
    nonisolated let previewItemTitle: String? // nonisolated as QuickLook can call from any thread (macOS 26).
    
    init(previewItemURL: URL?, previewItemTitle: String?) {
        self.previewItemURL = previewItemURL
        self.previewItemTitle = previewItemTitle
    }
}

private class PreviewViewController: QLPreviewController {
    private var cancellables: Set<AnyCancellable> = []
    
    init(currentIndex: Binding<Int>) {
        super.init(nibName: nil, bundle: nil)
        
        // Observation of currentPreviewItem doesn't work, so use the index instead.
        publisher(for: \.currentPreviewItemIndex)
            .sink { index in
                DispatchQueue.main.async {
                    if index != Int.max { // Because reasons
                        currentIndex.wrappedValue = index
                    }
                }
            }
            .store(in: &cancellables)
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }
    
    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        
        // Remove top file details bar
        navigationController?.navigationBar.isHidden = true
        
        // Hide toolbar share button
        toolbarItems?.first?.isHidden = true
        
        // The chrome is hidden visually but its buttons remain in VoiceOver's focus order,
        // so keep the navigation bar and toolbar out of the accessibility tree too.
        navigationController?.navigationBar.accessibilityElementsHidden = true
        navigationController?.toolbar?.accessibilityElementsHidden = true
    }
}

// MARK: - ImageCropView

private struct ImageEditorView: UIViewControllerRepresentable {
    let imageURL: URL
    var onCrop: (UIImage) -> Void
    var onCancel: () -> Void
    
    func makeUIViewController(context: Context) -> CropViewController {
        let image = UIImage(contentsOfFile: imageURL.path) ?? UIImage()
        
        var config = Mantis.Config()
        let toolbarOptions: ToolbarButtonOptions = [.default, .horizontallyFlip, .verticallyFlip]
        config.cropToolbarConfig.toolbarButtonOptions = toolbarOptions
        
        let cropViewController = Mantis.cropViewController(image: image, config: config)
        cropViewController.delegate = context.coordinator
        return cropViewController
    }
    
    func updateUIViewController(_ uiViewController: CropViewController, context: Context) { }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(onCrop: onCrop, onCancel: onCancel)
    }
    
    class Coordinator: NSObject, CropViewControllerDelegate {
        var onCrop: (UIImage) -> Void
        var onCancel: () -> Void
        
        init(onCrop: @escaping (UIImage) -> Void, onCancel: @escaping () -> Void) {
            self.onCrop = onCrop
            self.onCancel = onCancel
        }
        
        func cropViewControllerDidCrop(_ cropViewController: CropViewController,
                                       cropped: UIImage,
                                       transformation: Transformation,
                                       cropInfo: CropInfo) {
            onCrop(cropped)
        }
        
        func cropViewControllerDidCancel(_ cropViewController: CropViewController, original: UIImage) {
            onCancel()
        }
    }
}

// MARK: - Previews

struct MediaUploadPreviewScreen_Previews: PreviewProvider, TestablePreview {
    static let snapshotURL = URL.picturesDirectory
    
    static let viewModel = MediaUploadPreviewScreenViewModel(mediaURLs: [snapshotURL],
                                                             caption: nil,
                                                             title: "App Icon.png",
                                                             shouldShowCaptionWarning: true,
                                                             galleryEnabled: true,
                                                             mediaUploadingPreprocessor: MediaUploadingPreprocessor(userSettings: .mock()),
                                                             mediaSenders: [TimelineControllerMock(.init())],
                                                             clientProxy: ClientProxyMock(.init()),
                                                             userIndicatorController: UserIndicatorControllerMock())
    static var previews: some View {
        MediaUploadPreviewScreen(context: viewModel.context)
        
        MediaUploadPreviewScreen(context: viewModel.context)
            .captionWarningContent
            .previewDisplayName("Caption warning")
    }
}
