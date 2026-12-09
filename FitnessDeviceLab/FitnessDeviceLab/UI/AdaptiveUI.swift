import SwiftUI
import AudioToolbox
#if canImport(UIKit)
import UIKit
#endif
#if canImport(AppKit)
import AppKit
#endif

// MARK: - Semantic View Modifiers
extension View {
    /// Hides the navigation bar on iOS/iPadOS while keeping it visible on macOS.
    @ViewBuilder
    func hideNavigationBarOnMobile() -> some View {
        #if os(iOS)
        self.toolbar(.hidden, for: .navigationBar)
        #else
        self
        #endif
    }
    
    /// Applies the standard grouped list style on iOS and inset on macOS.
    @ViewBuilder
    func adaptiveListStyle() -> some View {
        #if os(iOS)
        self.listStyle(.grouped)
        #else
        self.listStyle(.inset)
        #endif
    }
    
    /// Sets the navigation title display mode to inline on iOS, and does nothing on macOS.
    @ViewBuilder
    func inlineNavigationBarTitle() -> some View {
        #if os(iOS)
        self.navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}

// MARK: - Semantic Toolbar Placements
extension ToolbarItemPlacement {
    static var adaptiveTrailing: ToolbarItemPlacement {
        #if os(iOS)
        return .topBarTrailing
        #else
        return .confirmationAction
        #endif
    }
}

// MARK: - Cross-Platform Semantic Colors
extension Color {
    /// High-contrast adaptive amber for Power telemetry (WCAG AA legible in Light Mode, bright yellow in Dark Mode).
    static var powerAccent: Color {
        #if canImport(UIKit)
        return Color(uiColor: UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(red: 1.0, green: 0.84, blue: 0.04, alpha: 1.0)
            } else {
                return UIColor(red: 0.72, green: 0.44, blue: 0.0, alpha: 1.0)
            }
        })
        #elseif canImport(AppKit)
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            if isDark {
                return NSColor(red: 1.0, green: 0.84, blue: 0.04, alpha: 1.0)
            } else {
                return NSColor(red: 0.72, green: 0.44, blue: 0.0, alpha: 1.0)
            }
        })
        #else
        return .orange
        #endif
    }
    
    static var systemGroupedBackground: Color {
        #if canImport(UIKit)
        return Color(uiColor: .systemGroupedBackground)
        #else
        return Color(nsColor: .windowBackgroundColor)
        #endif
    }
    
    static var secondarySystemGroupedBackground: Color {
        #if canImport(UIKit)
        return Color(uiColor: .secondarySystemGroupedBackground)
        #else
        return Color(nsColor: .controlBackgroundColor)
        #endif
    }
    
    static var systemBackground: Color {
        #if canImport(UIKit)
        return Color(uiColor: .systemBackground)
        #else
        return Color(nsColor: .windowBackgroundColor)
        #endif
    }
}

// MARK: - Screen Wake Lock

/// Keeps the device screen awake during active workouts and restores system sleep afterward.
@MainActor
final class ScreenWakeManager {
    static let shared = ScreenWakeManager()
    
    #if os(macOS)
    private var macActivityToken: NSObjectProtocol?
    #endif
    private var isKeepingAwake = false
    
    private init() {}
    
    func setKeepAwake(_ shouldKeepAwake: Bool) {
        guard shouldKeepAwake != isKeepingAwake else { return }
        isKeepingAwake = shouldKeepAwake
        
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = shouldKeepAwake
        #elseif os(macOS)
        if shouldKeepAwake {
            macActivityToken = ProcessInfo.processInfo.beginActivity(
                options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled],
                reason: "Active indoor cycling workout"
            )
        } else if let token = macActivityToken {
            ProcessInfo.processInfo.endActivity(token)
            macActivityToken = nil
        }
        #endif
    }
}

// MARK: - Workout Haptic & Audio Cues

/// Centralizes subtle tactile and audio cues for live workouts.
@MainActor
enum WorkoutFeedback {
    static func adjustment() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }
    
    static func lap(audioEnabled: Bool) {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
        if audioEnabled {
            AudioServicesPlaySystemSound(1104)
        }
    }
    
    static func pauseToggle() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
    }
    
    static func countdownTick(audioEnabled: Bool) {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
        if audioEnabled {
            AudioServicesPlaySystemSound(1057)
        }
    }
    
    static func stepTransition(audioEnabled: Bool) {
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
        if audioEnabled {
            AudioServicesPlaySystemSound(1054)
        }
    }
}
