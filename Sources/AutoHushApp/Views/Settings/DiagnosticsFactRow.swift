import SwiftUI

/// One fact of Settings → Diagnostics: its label on the left, its mark and
/// value on the right, then its fix's button, if it has one. VoiceOver stops
/// once on the fact, "label, value" (A-5, 2026-12-04: it stopped on the label,
/// then on the value), and once on the button.
struct DiagnosticsFactRow: View {
    let row: DiagnosticsSnapshot.Row
    let perform: (DiagnosticsSnapshot.Row.Fix) -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(verbatim: row.label).foregroundStyle(.appSecondary)
                Spacer(minLength: 8)
                if let mark = row.mark {
                    Group {
                        switch mark {
                        case .ok:      Image(systemName: "checkmark.circle.fill").foregroundStyle(.appSuccess)
                        case .problem: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.appWarning)
                        case .neutral: Image(systemName: "minus.circle").foregroundStyle(.appSecondary)
                        }
                    }
                    .accessibilityHidden(true)
                }
                Text(verbatim: row.value)
                    .multilineTextAlignment(.trailing)
                    .textSelection(.enabled)
            }
            // Children ignored, not combined: a selectable text is left out of
            // an element made of its children (A-4, 2026-11-27).
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(Text(verbatim: Self.spoken(row)))
            if let fix = row.fix {
                Button { perform(fix) } label: { Text(verbatim: DiagnosticsSettingsView.title(of: fix)) }
                    .buttonStyle(.chip)
                    .fixedSize()
                    .accessibilityLabel(Text(verbatim: DiagnosticsSettingsView.spokenTitle(of: fix)))
                    // Voice Control matches the word shown, too.
                    .accessibilityInputLabels([Text(verbatim: DiagnosticsSettingsView.title(of: fix))])
            }
        }
    }

    /// The fact as VoiceOver says it, in one stop: its label, then its value.
    /// One label, as About's header: a text's value is said before its label
    /// ("2 s Pause playback after", heard 2026-12-04).
    static func spoken(_ row: DiagnosticsSnapshot.Row) -> String {
        "\(row.label), \(row.value)"
    }
}
