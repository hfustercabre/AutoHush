import AppKit
import SwiftUI
import Testing
@testable import AutoHushApp
import AutoHushKit
import AutoHushTestSupport

/// What VoiceOver hears as a web app's learning goes on, in both windows
/// that show its steps.
@Suite("Learning, as VoiceOver hears it", .application, .waitsTimeLimit)
@MainActor
struct LearningAnnouncementTests {
    /// The windows that show the steps.
    enum Steps: CaseIterable {
        case learningWindow, addWebApp
    }

    @Test("the step where the user pauses it, which starts the countdown as it comes, is said, and so is the one after it (K3a-1)",
          arguments: Steps.allCases)
    func countdownStep(steps: Steps) async {
        let actions = FakeAppActions()
        let model = SettingsModel.forTests(actions: actions)
        model.state.status.choosePlayer(named: "Jukebox")
        model.state.status.learning = .learning(hasPlayed: true)
        model.state.status.learningPause = LearningPause(mode: .trying)
        let said = Locked<[String]>([])
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 460, height: 700), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view(steps, model).environment(\.stepAnnouncer, StepAnnouncer { said.append($0) }))
        window.orderFront(nil)
        defer { window.close() }
        window.contentView?.layoutSubtreeIfNeeded() // drawn before anything changes

        model.state.status.learningPause = LearningPause(mode: .failed)
        await TestWait.until { said.value.last?.hasPrefix(LearningText.autoPauseStep) == true }
        // Pause It Yourself: the step and its countdown come at once.
        model.state.status.learningPause = LearningPause(deadline: .now + 60, mode: .byHand)
        await TestWait.until(otherwise: { "\(said.value)" }) { said.value.last == LearningText.handPauseStep }
        // The minute is over: back to the first step, the countdown gone.
        model.state.status.learning = .learning(hasPlayed: false)
        model.state.status.learningPause = LearningPause(note: .timedOut)
        await TestWait.until { said.value.last?.hasPrefix(LearningText.playStep("Jukebox")) == true }
        #expect(said.value.count == 3, "\(said.value)")
    }

    @ViewBuilder private func view(_ steps: Steps, _ model: SettingsModel) -> some View {
        switch steps {
        case .learningWindow: LearningWindowView(model: model, later: {})
        case .addWebApp: AddWebAppView(model: madeWebApp(), settings: model, close: {})
        }
    }

    /// Add a Web App once it has made the Jukebox web app, which it learns.
    private func madeWebApp() -> AddWebAppModel {
        let model = AddWebAppModel()
        model.address = "jukebox.example"
        model.continueTapped()
        model.apply(.made(MadeWebApp(bundleID: "com.example.jukebox", name: "Jukebox",
                                     url: URL(filePath: "/Applications/Jukebox.app"), alreadyThere: false)))
        return model
    }
}
