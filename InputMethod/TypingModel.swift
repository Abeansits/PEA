import FoundationModels

/// Apple's on-device language model, which does the fixing. This file is in both targets.
enum TypingModel {
    /// Why there is no model, or nil when it is ready.
    static var missing: String? {
        guard #available(macOS 26, *) else { return "Needs macOS 26" }
        switch SystemLanguageModel.default.availability {
        case .available: return nil
        case .unavailable(.appleIntelligenceNotEnabled): return "Apple Intelligence is off in System Settings"
        case .unavailable(.modelNotReady): return "macOS is still downloading the model"
        case .unavailable: return "This Mac doesn't have Apple Intelligence"
        }
    }
}
