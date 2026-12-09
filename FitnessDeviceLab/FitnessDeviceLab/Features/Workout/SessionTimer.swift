import Foundation
import Combine
import Observation

/// A timer dedicated to a workout session, managing 1Hz ticks and accumulated duration.
@Observable
public class SessionTimer {
    public private(set) var isActive: Bool = false
    public private(set) var isPaused: Bool = false
    
    /// Total elapsed time in the session (excluding pauses).
    public private(set) var elapsedTime: TimeInterval = 0
    
    /// Triggered every 1 second when the timer is active and not paused.
    public var onTick: (() -> Void)?
    
    private var timerCancellable: AnyCancellable?
    private var lastTickDate: Date?
    private let autoStartSystemTimer: Bool
    private let now: () -> Date
    
    /// Creates a session timer.
    /// - Parameters:
    ///   - autoStartSystemTimer: When `false`, disables the 1Hz RunLoop `Timer` so unit tests can drive ticks deterministically via `advanceOneSecond()` or `advance(by:)`.
    ///   - now: Injectable clock source for deterministic elapsed-time calculation.
    public init(autoStartSystemTimer: Bool = true, now: @escaping () -> Date = Date.init) {
        self.autoStartSystemTimer = autoStartSystemTimer
        self.now = now
    }
    
    public func start() {
        guard !isActive else { return }
        isActive = true
        isPaused = true // Start in paused state (pulse only, no counting)
        elapsedTime = 0
        lastTickDate = nil
        if autoStartSystemTimer {
            setupTimer()
        }
    }
    
    public func pause() {
        guard isActive, !isPaused else { return }
        isPaused = true
        lastTickDate = nil
    }
    
    public func resume() {
        guard isActive, isPaused else { return }
        isPaused = false
        lastTickDate = now()
    }
    
    public func stop() {
        isActive = false
        isPaused = false
        lastTickDate = nil
        stopTimer()
    }
    
    public func reset() {
        isActive = false
        isPaused = false
        elapsedTime = 0
        lastTickDate = nil
        stopTimer()
    }
    
    /// For testing purposes: manually triggers a 1-second tick.
    public func advanceOneSecond() {
        advance(by: 1.0)
    }
    
    /// For testing purposes: manually advances elapsed time (when unpaused) and invokes `onTick`.
    public func advance(by seconds: TimeInterval) {
        guard isActive else { return }
        if !isPaused, seconds > 0 {
            elapsedTime += seconds
        }
        onTick?()
    }
    
    private func setupTimer() {
        stopTimer() // Ensure no double timers
        timerCancellable = Timer.publish(every: 1.0, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.tick()
            }
    }
    
    private func tick() {
        if !isPaused {
            let current = now()
            if let last = lastTickDate {
                elapsedTime += current.timeIntervalSince(last)
            }
            lastTickDate = current
        }
        onTick?()
    }
    
    private func stopTimer() {
        timerCancellable?.cancel()
        timerCancellable = nil
    }
}
