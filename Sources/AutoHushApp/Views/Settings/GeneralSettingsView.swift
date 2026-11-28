import SwiftUI
import AutoHushKit

/// Settings → General, a grouped form: the media player, with the
/// Auto-Pause switch, the way to Sound Sources and Change… (every player is
/// on the Media Player page, W2, the user, 2026-10-25); then launch at
/// login and where the menu bar icon goes, saying when it's hidden. AutoHush opened again shows it.
struct GeneralSettingsView: View {
    let model: SettingsModel
    @Environment(KeyHighlight.self) private var keyboard: KeyHighlight?
    @Environment(\.voiceOver) private var voiceOver

    /// Under Keep icon next to system icons while the menu bar icon is hidden.
    private static var hiddenIconNote: String {
        String(localized: "The notch or other icons are hiding AutoHush’s icon in the menu bar.",
               table: "Settings", comment: "Settings → General, under Keep icon next to system icons, while AutoHush's menu bar icon is hidden: behind the notch, behind other apps' icons, or off the screen")
    }

    private static var approvalNote: String {
        String(localized: "macOS is waiting for you to allow AutoHush in Login Items.",
               table: "Settings", comment: "Settings → General, under Launch at login, while macOS waits for the user's approval in Login Items")
    }

    var body: some View {
        SettingsPageScroll {
            playerCard
            Card(Text("Startup and Menu Bar", tableName: "Settings", comment: "Settings → General: heading over the last section, with Launch at login and Keep icon next to system icons")) {
                SwitchRow(Text(verbatim: AutoHushText.launchAtLogin), isOn: Binding(
                    get: { model.launchAtLoginEnabled },
                    set: { model.setLaunchAtLogin($0) }
                ))
                if let note = model.launchAtLoginError ?? (model.launchAtLoginNeedsApproval ? Self.approvalNote : nil) {
                    NoteLabel(note)
                    Button { model.openLoginItemsSettings() } label: {
                        Text("Open Login Items Settings…", tableName: "Settings", comment: "Settings → General: button that opens System Settings → Login Items")
                    }
                        .buttonStyle(.chip)
                }
                CardDivider()
                SwitchRow(Text(verbatim: MenuBarIconPlace.title),
                          subtitle: Text("Where the notch or other apps’ icons can’t hide it. Turned off, ⌘‑drag it where you like.",
                                         tableName: "Settings", comment: "Settings → General, under Keep icon next to system icons; ⌘-drag is how macOS moves menu bar icons"),
                          isOn: Binding(get: { model.keepsMenuBarIconNearSystemIcons },
                                        set: { model.setKeepsMenuBarIconNearSystemIcons($0) }))
            // Its way in when AutoHush is opened again (the user, 2026-10-26).
            if model.menuBarIconHidden {
                NoteLabel(Self.hiddenIconNote, kind: .warning)
            }
            } footer: {
                RestoreDefaultsButton(model: model, card: .startup)
            }
        }
    }

    /// The media player's button: its word, and what VoiceOver hears, as
    /// the menu's card and Diagnostics say it (A-7, the full check,
    /// 2026-11-27: "Change…" alone).
    static func playerButton(hasPlayer: Bool) -> (title: String, spoken: String) {
        hasPlayer ? (ChooseText.change, CardPlayerRow.changeTitle) : (ChooseText.choose, CardPlayerRow.chooseTitle)
    }

    /// The chosen player with what it's doing (with Reopen, Unmute or Learn
    /// Controls…, as the menu's card has them) and what works, and Change…
    /// (Choose… while none is chosen), which shows the Media Player page;
    /// what it lacks and the way to allow it (`ControlPermissionNote`); a
    /// web app's controls; then the Auto-Pause switch, and the row that
    /// shows Sound Sources.
    private var playerCard: some View {
        Card(Text(verbatim: PlayerOption.mediaPlayerHeading)) {
            HStack(alignment: .center, spacing: 12) {
                PlayerIcon(player: model.chosenPlayer, size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: model.chosenPlayerName ?? PlayerOption.noneChosenLabel)
                        .font(.appHeadline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: model.statusLine)
                        .font(.appSubheadline)
                        .foregroundStyle(model.statusNeedsAttention ? AnyShapeStyle(.appWarning) : AnyShapeStyle(.appSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                    if model.offersReopenPlayer || model.offersUnmute || model.showsResumeFailure || model.offersLearnControls {
                        // As the menu's card has them.
                        HStack(spacing: 8) {
                            PlayerFixButtons(player: model.chosenPlayerName ?? "",
                                             reopen: model.offersReopenPlayer ? { model.actions?.reopenPlayer() } : nil,
                                             unmute: model.offersUnmute ? { model.actions?.unmutePlayer() } : nil,
                                             retryResume: model.showsResumeFailure ? { model.actions?.retryResume() } : nil,
                                             learnControls: model.offersLearnControls ? { model.actions?.learnControlsAgain() } : nil)
                        }
                        .padding(.vertical, 4)
                    }
                    // What works: the permission the player needs, once allowed, and whether it fades.
                    PlayerChecks(model: model).padding(.top, 2)
                }
                Spacer(minLength: 8)
                // Pressed by a key or VoiceOver, the new page's first control
                // lights up, VoiceOver's cursor with it (N8, 2026-11-06).
                let button = Self.playerButton(hasPlayer: model.chosenPlayer != nil)
                Button {
                    model.showPage(.mediaPlayer, byKeyboard: keyboard?.isPressing == true || voiceOver.isOn())
                } label: {
                    Text(verbatim: button.title)
                }
                .buttonStyle(.chip)
                .fixedSize()
                .accessibilityLabel(Text(verbatim: button.spoken))
                // Voice Control matches the word shown, too.
                .accessibilityInputLabels([Text(verbatim: button.title)])
            }
            // What the chosen player needs and lacks, and the way to allow it.
            ControlPermissionNote(model: model)
            // A web app's controls: learned or not, and the way to learn them
            // afresh in the learning window (the steps show only there). Not
            // while Learn Controls… is under the line.
            if let name = model.chosenPlayerName, model.showsControlsRow {
                CardDivider()
                ControlsRow(name: name, isLearned: model.learning?.isLearned == true) { model.actions?.learnControlsAgain() }
            }
            CardDivider()
            SwitchRow(
                Text(verbatim: AutoPauseText.title),
                subtitle: Text("Pauses your player while other apps play.",
                               tableName: "Settings", comment: "Settings → General, under the Auto-Pause switch: what it does"),
                isOn: Binding(get: { model.isAutoPauseOn }, set: { model.settings.setAutoPause($0) })
            )
            if let note = model.autoPauseNote {
                Text(verbatim: note).captionStyle()
            }
            // The apps that pause it, on their page (A1, the user's pick,
            // 2026-11-02), as Behavior's rows show Fine-Tuning.
            CardDivider()
            // Pressed by a key or VoiceOver, its first control lights up,
            // VoiceOver's cursor with it (N8, the a11y audit, 2026-11-06).
            Button { model.showSoundSources(byKeyboard: voiceOver.isOn()) } label: {
                ChevronRowLabel(symbol: SettingsPage.soundSources.symbol, title: SettingsPage.soundSources.title)
            }
            .buttonStyle(.plain)
            .highlightableRow(press: { model.showSoundSources(byKeyboard: true) })
            .accessibilityLabel(Text(verbatim: SettingsPage.soundSources.title))
            .accessibilityHint(Text("Opens the apps that pause your player",
                                    tableName: "Settings", comment: "VoiceOver hint of the Sound Sources row under the Auto-Pause switch in Settings → General: it opens the Sound Sources page, which lists the apps that pause the player"))
        }
    }
}
