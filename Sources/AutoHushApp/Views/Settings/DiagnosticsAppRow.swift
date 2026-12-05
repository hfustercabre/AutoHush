import AppKit
import SwiftUI

/// An app with its sound on, in Settings → Diagnostics: its icon, its name
/// with AutoHush's judgement under it, and what the judgement rests on at
/// the right. VoiceOver stops once on it, "name, judgement, evidence"
/// (2026-12-04, the user: one stop each, as the facts; it stopped on each part).
struct DiagnosticsAppRow: View {
    let app: DiagnosticsSnapshot.App
    let icon: NSImage

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)
            RowTitle(Text(verbatim: app.name), subtitle: Text(verbatim: app.judgement))
            Spacer(minLength: 8)
            if let evidence = app.evidence {
                Text(verbatim: evidence)
                    .monospacedDigit()
                    .foregroundStyle(.appSecondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(Text(verbatim: Self.spoken(app)))
    }

    /// What VoiceOver says: the name, the judgement, then what it rests on.
    static func spoken(_ app: DiagnosticsSnapshot.App) -> String {
        ([app.name, app.judgement] + [app.evidence].compactMap(\.self)).joined(separator: ", ")
    }
}
