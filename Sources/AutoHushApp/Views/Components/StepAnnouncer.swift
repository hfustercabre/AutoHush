import SwiftUI

/// Says a checklist's step to do now (`announcesCurrentStep`): VoiceOver
/// hears it, unless the window's owner gives its own (tests, which listen
/// instead). A class, so the environment compares it by identity, as
/// `VoiceOverSetting`.
final class StepAnnouncer: Sendable {
    let say: @MainActor @Sendable (String) -> Void

    init(say: @escaping @MainActor @Sendable (String) -> Void) {
        self.say = say
    }

    /// To VoiceOver.
    static let system = StepAnnouncer { postStepAnnouncement($0) }
}

extension EnvironmentValues {
    /// What says the step to do now (`StepAnnouncer`).
    @Entry var stepAnnouncer = StepAnnouncer.system
}
