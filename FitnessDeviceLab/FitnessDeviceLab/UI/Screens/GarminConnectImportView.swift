import SwiftUI
#if os(iOS)
import SafariServices
#elseif os(macOS)
import WebKit
import AppKit
#endif

/// Identifiable payload for presenting `GarminConnectImportView` from `.sheet(item:)`.
struct GarminImportPayload: Identifiable {
    let id = UUID()
    let workoutName: String
    let files: [URL]
}

/// Guides the athlete through uploading an exported `.FIT` or `.TCX` file to Garmin Connect's official web importer.
///
/// - On **macOS**, embeds a `WKWebView` pointed at `connect.garmin.com/modern/import-data` with **Reveal in Finder**
///   (for drag-and-drop) and an `NSOpenPanel` pre-navigated to the exported file's folder when clicking Browse.
/// - On **iOS**, presents the selected file, filename copy, single-file share, and launches `SFSafariViewController`
///   so Safari's existing Garmin session, iCloud Keychain, and Passkeys are preserved.
struct GarminConnectImportView: View {
    let workoutName: String
    let catalog: [SessionExportFile]
    
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    
    @State private var selectedFileID: URL?
    @State private var didCopyFilename = false
    #if os(iOS)
    @State private var showingSafari = false
    #elseif os(macOS)
    @State private var isLoadingWebPage = true
    @State private var reloadTrigger = UUID()
    @State private var loadErrorMessage: String?
    #endif
    
    init(workoutName: String, files: [URL]) {
        self.workoutName = workoutName
        let sorted = SessionExportFile.catalog(from: files).filter(\.format.isGarminSupported)
        self.catalog = sorted
        let initial = SessionExportFile.preferredGarminFile(from: sorted)?.url
        _selectedFileID = State(initialValue: initial)
    }
    
    private var selectedFile: SessionExportFile? {
        guard let selectedFileID else { return catalog.first }
        return catalog.first(where: { $0.id == selectedFileID }) ?? catalog.first
    }
    
    var body: some View {
        NavigationStack {
            Group {
                if let file = selectedFile {
                    #if os(macOS)
                    macOSBody(file: file)
                    #elseif os(iOS)
                    iOSBody(file: file)
                    #else
                    fallbackBody(file: file)
                    #endif
                } else {
                    ContentUnavailableView(
                        "No Garmin-Compatible Files",
                        systemImage: "exclamationmark.triangle",
                        description: Text("No .FIT or .TCX files were found on disk for this session.")
                    )
                }
            }
            .navigationTitle("Upload to Garmin Connect")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .accessibilityIdentifier("garmin_import_done_button")
                }
                
                ToolbarItemGroup(placement: .primaryAction) {
                    #if os(macOS)
                    Button {
                        loadErrorMessage = nil
                        reloadTrigger = UUID()
                    } label: {
                        Label("Reload", systemImage: "arrow.clockwise")
                    }
                    #endif
                    
                    Button {
                        openURL(SessionExportFile.garminImportURL)
                    } label: {
                        Label("Open in Browser", systemImage: "safari")
                    }
                    .accessibilityIdentifier("garmin_open_in_browser_button")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 780, idealWidth: 960, minHeight: 620, idealHeight: 740)
        #endif
    }
    
    // MARK: - iOS Layout
    
    #if os(iOS)
    private func iOSBody(file: SessionExportFile) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(workoutName)
                        .font(.title3.weight(.bold))
                    Text("Garmin does not offer a public upload API for personal apps. Use Garmin Connect's official importer below with your normal Garmin sign-in.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                fileSelectionCard(file: file)
                
                VStack(alignment: .leading, spacing: 10) {
                    Text("HOW TO IMPORT")
                        .font(.caption2.weight(.black))
                        .foregroundColor(.secondary)
                    
                    stepRow(number: 1, text: "Tap Open Garmin Connect and sign in (uses your Safari session, Keychain, and Passkeys).")
                    stepRow(number: 2, text: "Tap Browse, then open On My iPhone → FitnessDeviceLab.")
                    stepRow(number: 3, text: "Select \(file.fileName). If iOS greys out .fit files, choose .TCX above instead.")
                }
                .padding()
                .background(Color.secondary.opacity(0.06))
                .cornerRadius(14)
                
                VStack(spacing: 10) {
                    Button {
                        showingSafari = true
                    } label: {
                        Label("Open Garmin Connect", systemImage: "icloud.and.arrow.up")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)
                    .accessibilityIdentifier("garmin_launch_safari_button")
                    
                    HStack(spacing: 10) {
                        ShareLink(item: file.url, preview: SharePreview(file.fileName)) {
                            Label("Share \(file.shortLabel)", systemImage: "square.and.arrow.up")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.bordered)
                        
                        Button {
                            copyFilename(file.fileName)
                        } label: {
                            Label(didCopyFilename ? "Copied" : "Copy Name", systemImage: didCopyFilename ? "checkmark" : "doc.on.doc")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .padding()
        }
        .sheet(isPresented: $showingSafari) {
            GarminSafariView(url: SessionExportFile.garminImportURL)
                .ignoresSafeArea()
        }
    }
    
    private func fileSelectionCard(file: SessionExportFile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("FILE TO UPLOAD")
                    .font(.caption2.weight(.black))
                    .foregroundColor(.blue)
                Spacer()
                if file.format == .fit {
                    Text("RECOMMENDED")
                        .font(.caption2.weight(.black))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.blue.opacity(0.14))
                        .foregroundColor(.blue)
                        .cornerRadius(4)
                }
            }
            
            if catalog.count > 1 {
                Picker("Export File", selection: Binding(
                    get: { file.id },
                    set: { selectedFileID = $0 }
                )) {
                    ForEach(catalog) { item in
                        Text(item.shortLabel).tag(item.id)
                    }
                }
                .pickerStyle(.segmented)
            }
            
            HStack(spacing: 8) {
                Image(systemName: file.format.systemImage)
                    .foregroundColor(.blue)
                Text(file.fileName)
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(2)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
        }
        .padding()
        .background(Color.blue.opacity(0.05))
        .cornerRadius(14)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.blue.opacity(0.2), lineWidth: 1)
        )
    }
    
    private func stepRow(number: Int, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .foregroundColor(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.blue))
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
    #endif
    
    // MARK: - macOS Layout
    
    #if os(macOS)
    private func macOSBody(file: SessionExportFile) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(workoutName)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                    Text(file.fileName)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                
                Spacer(minLength: 8)
                
                if catalog.count > 1 {
                    Picker("File", selection: Binding(
                        get: { file.id },
                        set: { selectedFileID = $0 }
                    )) {
                        ForEach(catalog) { item in
                            Text(item.shortLabel).tag(item.id)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 140)
                }
                
                Button {
                    copyFilename(file.fileName)
                } label: {
                    Label(didCopyFilename ? "Copied" : "Copy Name", systemImage: didCopyFilename ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                
                ShareLink(item: file.url, preview: SharePreview(file.fileName)) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                
                Button {
                    SessionExportPlatform.revealInFinder([file.url])
                } label: {
                    Label("Reveal in Finder", systemImage: "folder")
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                .controlSize(.small)
                .accessibilityIdentifier("garmin_reveal_in_finder_button")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.secondary.opacity(0.06))
            
            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Text("Click Browse below (opens straight to your file's folder), or click Reveal in Finder and drag the file onto Garmin's dropzone.")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(Color.secondary.opacity(0.03))
            
            Divider()
            
            ZStack(alignment: .top) {
                GarminMacWebView(
                    url: SessionExportFile.garminImportURL,
                    initialDirectoryURL: file.url.deletingLastPathComponent(),
                    reloadTrigger: reloadTrigger,
                    isLoading: $isLoadingWebPage,
                    errorMessage: $loadErrorMessage
                )
                
                if isLoadingWebPage {
                    ProgressView()
                        .progressViewStyle(.linear)
                }
                
                if let loadErrorMessage {
                    VStack(spacing: 12) {
                        Image(systemName: "wifi.exclamationmark")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text("Could Not Load Garmin Connect")
                            .font(.headline)
                        Text(loadErrorMessage)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                        HStack(spacing: 10) {
                            Button("Try Again") {
                                self.loadErrorMessage = nil
                                reloadTrigger = UUID()
                            }
                            .buttonStyle(.borderedProminent)
                            
                            Button("Open in Browser") {
                                openURL(SessionExportFile.garminImportURL)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .windowBackgroundColor))
                }
            }
        }
    }
    #endif
    
    // MARK: - Fallback Layout
    
    #if !os(iOS) && !os(macOS)
    private func fallbackBody(file: SessionExportFile) -> some View {
        VStack(spacing: 16) {
            Text(workoutName).font(.headline)
            Text(file.fileName).font(.caption.monospaced())
            Button("Open Garmin Connect") {
                openURL(SessionExportFile.garminImportURL)
            }
            .buttonStyle(.borderedProminent)
            ShareLink(item: file.url, preview: SharePreview(file.fileName)) {
                Label("Share \(file.shortLabel)", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.bordered)
        }
        .padding()
    }
    #endif
    
    // MARK: - Helpers
    
    private func copyFilename(_ name: String) {
        SessionExportPlatform.copyToPasteboard(name)
        didCopyFilename = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            didCopyFilename = false
        }
    }
}

// MARK: - Platform Web Wrappers

#if os(iOS)
private struct GarminSafariView: UIViewControllerRepresentable {
    let url: URL
    
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let config = SFSafariViewController.Configuration()
        config.entersReaderIfAvailable = false
        let controller = SFSafariViewController(url: url, configuration: config)
        controller.dismissButtonStyle = .done
        return controller
    }
    
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
#elseif os(macOS)
private struct GarminMacWebView: NSViewRepresentable {
    let url: URL
    let initialDirectoryURL: URL
    let reloadTrigger: UUID
    @Binding var isLoading: Bool
    @Binding var errorMessage: String?
    
    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }
    
    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        context.coordinator.lastReloadTrigger = reloadTrigger
        webView.load(URLRequest(url: url))
        return webView
    }
    
    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.lastReloadTrigger != reloadTrigger {
            context.coordinator.lastReloadTrigger = reloadTrigger
            webView.load(URLRequest(url: url))
        }
    }
    
    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: GarminMacWebView
        var lastReloadTrigger: UUID?
        
        init(parent: GarminMacWebView) {
            self.parent = parent
        }
        
        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            parent.isLoading = true
            parent.errorMessage = nil
        }
        
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.isLoading = false
        }
        
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleError(error)
        }
        
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleError(error)
        }
        
        func webView(
            _ webView: WKWebView,
            runOpenPanelWith parameters: WKOpenPanelParameters,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping @MainActor ([URL]?) -> Void
        ) {
            let panel = NSOpenPanel()
            panel.canChooseFiles = true
            panel.canChooseDirectories = false
            panel.allowsMultipleSelection = parameters.allowsMultipleSelection
            panel.directoryURL = parent.initialDirectoryURL
            panel.begin { response in
                completionHandler(response == .OK ? panel.urls : nil)
            }
        }
        
        private func handleError(_ error: Error) {
            parent.isLoading = false
            let nsError = error as NSError
            guard nsError.code != NSURLErrorCancelled else { return }
            parent.errorMessage = error.localizedDescription
        }
    }
}
#endif
