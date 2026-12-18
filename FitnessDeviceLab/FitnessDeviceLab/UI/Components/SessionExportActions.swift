import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// Platform helpers for sharing, copying filenames, and revealing exported session files.
public enum SessionExportPlatform {
    /// True on platforms that can reveal exported files directly in Finder.
    public static var supportsRevealInFinder: Bool {
        #if os(macOS)
        return true
        #else
        return false
        #endif
    }
    
    /// Copies text to the system pasteboard.
    public static func copyToPasteboard(_ string: String) {
        #if os(macOS)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(string, forType: .string)
        #elseif os(iOS)
        UIPasteboard.general.string = string
        #endif
    }
    
    #if os(macOS)
    /// Opens Finder with the given exported files selected so they can be dragged into Garmin Connect or other tools.
    public static func revealInFinder(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }
    #endif
}

/// Reusable export menu providing individual `.FIT`/`.TCX` sharing, bulk sharing, and macOS Finder reveal.
struct SessionExportMenu: View {
    let files: [URL]
    var title: String = "Export"
    var isCompact: Bool = false
    
    private var catalog: [SessionExportFile] {
        SessionExportFile.catalog(from: files)
    }
    
    var body: some View {
        Menu {
            ForEach(catalog) { file in
                ShareLink(item: file.url, preview: SharePreview(file.fileName)) {
                    Label("Share \(file.shortLabel)", systemImage: file.format.systemImage)
                }
            }
            
            if catalog.count > 1 {
                Divider()
                ShareLink(items: catalog.map(\.url)) {
                    Label("Share All (\(catalog.count) files)", systemImage: "square.and.arrow.up.on.square")
                }
            }
            
            #if os(macOS)
            if !catalog.isEmpty {
                Divider()
                Button {
                    SessionExportPlatform.revealInFinder(catalog.map(\.url))
                } label: {
                    Label("Reveal in Finder", systemImage: "folder")
                }
            }
            #endif
        } label: {
            if isCompact {
                Label(title, systemImage: "square.and.arrow.up")
                    .font(.caption.weight(.bold))
            } else {
                Label(title, systemImage: "square.and.arrow.up")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
        }
        .disabled(catalog.isEmpty)
    }
}
