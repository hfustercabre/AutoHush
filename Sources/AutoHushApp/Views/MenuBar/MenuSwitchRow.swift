import SwiftUI

/// A row of the menu with a switch (Playing Now's and the ignored apps'
/// apps): its picture in the rows' picture column (`MenuSpacing.row`), its
/// title with a few words under it, and macOS's small switch at its right,
/// named by `label` with `hint` after it, so VoiceOver makes the row one
/// stop. `help`, a help tag, on the parts VoiceOver doesn't read, so it
/// never takes the switch's hint's place (A-1, the full check, 2026-11-27:
/// an empty one on the row cleared it). The arrow keys and the pointer
/// highlight the row, Return or Space turning it on or off, as a click
/// anywhere on it does (the user, 2026-10-21), and its switch takes the
/// keyboard's focus (F5).
struct MenuSwitchRow<Picture: View, Title: View>: View {
    let isOn: Binding<Bool>
    /// The switch's name for VoiceOver: the row's title, or the app's name.
    let label: Text
    /// What VoiceOver says after it: what it does.
    let hint: Text
    /// The help tag over the picture, the title and the room after it.
    let help: String?
    let picture: Picture
    let title: Title
    @FocusState private var isFocused: Bool
    /// VoiceOver's cursor on the row's control brings the highlight (K5-1).
    @AccessibilityFocusState private var controlHasVoiceOverCursor: Bool

    init(isOn: Binding<Bool>, label: Text, hint: Text, help: String? = nil,
         @ViewBuilder picture: () -> Picture, @ViewBuilder title: () -> Title) {
        self.isOn = isOn
        self.label = label
        self.hint = hint
        self.help = help
        self.picture = picture()
        self.title = title()
    }

    var body: some View {
        HStack(spacing: MenuSpacing.row.gap) {
            HStack(spacing: MenuSpacing.row.gap) {
                picture
                    .frame(width: MenuSpacing.row.picture)
                title
                Spacer(minLength: 8)
            }
            .contentShape(Rectangle())
            // Not around the switch: SwiftUI gives a help tag to VoiceOver
            // as the hint of what's inside, even an empty one.
            .help(Text(verbatim: help ?? ""))
            .accessibilityHidden(true) // the switch says it: one stop for VoiceOver
            Toggle(isOn: isOn) { label }
                .toggleStyle(PillToggleStyle())
                .controlSize(MenuSpacing.switchSize)
                .focused($isFocused)
                .focusEffectDisabled()
                .accessibilityHint(hint)
                .accessibilityFocused($controlHasVoiceOverCursor)
        }
        // A click anywhere in its tint turns it on or off, as one on the
        // switch (the user, 2026-11-03: a click at the tint's edge did nothing).
        .clickAnywhere { isOn.wrappedValue.toggle() }
        .highlightableRow(isFocused: isFocused, press: { isOn.wrappedValue.toggle() }, voiceOverTarget: $controlHasVoiceOverCursor)
    }
}
