import AppIntents
import Foundation
import Observation

// Handoff survives a cold launch in memory only. Never start sharing later
// from an old shortcut request or resume an explicitly paused session.
@MainActor @Observable final class SkydiveLaunch {
    struct Request: Equatable {
        let at: Date
        let prompt: String?
        let muteMic: Bool?
    }

    static let shared = SkydiveLaunch()
    private(set) var pending: Request?
    @ObservationIgnored weak var activeLive: GlideLive?

    func request(prompt: String? = nil, muteMic: Bool? = nil) {
        let trimmed = prompt?.trimmingCharacters(in:.whitespacesAndNewlines)
        pending = Request(at:Date(), prompt:trimmed?.isEmpty == true ? nil : trimmed, muteMic:muteMic)
    }

    func consume() -> Request? {
        guard let pending else { return nil }
        self.pending = nil
        return (0...15).contains(-pending.at.timeIntervalSinceNow) ? pending : nil
    }

    func deliverInBackground(prompt: String, muteMic: Bool) -> Bool {
        guard let live = activeLive, live.connected, live.streaming else { return false }
        live.scheduleBackgroundText(prompt, muteMic:muteMic)
        return true
    }
}

struct StartSkydiveIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Skydive"
    static let description = IntentDescription("Open Skydive and start sharing your screen and microphone with OpenAI using your sharing preferences.")
    static var supportedModes: IntentModes { .foreground(.immediate) }
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }

    @MainActor func perform() async throws -> some IntentResult {
        SkydiveLaunch.shared.request()
        return .result()
    }
}

struct SendSkydiveTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Skydive (Text)"
    static let description = IntentDescription("Send a typed instruction to Skydive in the background when a session is active, or open Skydive to start one automatically.")
    static var supportedModes: IntentModes { [.background, .foreground(.dynamic)] }
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }

    @Parameter(
        title: "Instruction",
        description: "What you want Skydive to do on your iPhone.",
        requestValueDialog: IntentDialog("What should Skydive do?")
    )
    var instruction: String

    @Parameter(
        title: "Mute Microphone",
        description: "Keep the microphone muted while sending a typed instruction.",
        default: true
    )
    var muteMicrophone: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Ask Skydive \(\.$instruction)") {
            \.$muteMicrophone
        }
    }

    @MainActor func perform() async throws -> some IntentResult {
        let trimmed = instruction.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .result() }
        if SkydiveLaunch.shared.deliverInBackground(prompt:trimmed, muteMic:muteMicrophone) {
            return .result()
        }
        SkydiveLaunch.shared.request(prompt:trimmed, muteMic:muteMicrophone)
        if systemContext.currentMode.canContinueInForeground {
            try await continueInForeground(alwaysConfirm:false)
        }
        return .result()
    }
}

struct SkydiveShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartSkydiveIntent(), phrases: [
            "Start \(.applicationName)",
            "Start a session in \(.applicationName)"
        ], shortTitle: "Start Skydive", systemImageName: "waveform")
    }
}
