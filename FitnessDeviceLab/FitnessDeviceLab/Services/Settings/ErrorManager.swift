import Foundation
import Observation

@Observable
public class ErrorManager {
    public var currentError: AppError?
    public private(set) var currentErrorID: UUID = UUID()
    
    public init() {}
    
    @MainActor
    public func report(_ error: AppError) {
        self.currentErrorID = UUID()
        self.currentError = error
    }
    
    @MainActor
    public func dismiss() {
        self.currentError = nil
    }
}
