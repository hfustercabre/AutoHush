import AppKit
import SwiftUI
import AutoHushKit
import CheckedPlayers

/// Settings → Fine-Tuning's first card (F4 + F5, the user's pick,
/// 2026-11-05; Media Player's before, B1), titled with the chosen player's
/// name: "Main control", a pop-up of the controls that can be its main one
/// (`PlayerControls.choices`, the recommended one so named, each with its
/// check's result in words and its mark), the chosen one's note under it as Add an App says it; its
/// one control read only when there's nothing to choose. Then "Use backup
/// controls" and, under it while the panel is a backup, "Use the Now
/// Playing panel while muted" (dimmed, with a note, while the first is off), Details… (its controls
/// in a sheet), and Restore Defaults once one differs. An app added before
/// backup controls were kept: dimmed, with Check Again…; a web app not
/// learned yet: dimmed, with "Controls not learned" and Learn Controls…
/// (`Unusable`). While its backups stand in for its own permission, the
/// note General and Media Player show is under "Use backup controls" too,
/// as turning it off leaves the player uncontrolled (D5, 2026-11-07). No
/// card while no player is chosen, nor for one that's only muted. Media
/// Player's Controls row opens the page scrolled to it
/// (`SettingsModel.showFineTuning`).
struct PlayerControlsCard: View {
    let model: SettingsModel
    @State private var showsDetails = false
    /// Opens the main control's pop-up from the keys.
    @State private var popUp = PopUpOpener()
    /// VoiceOver's cursor on a row's control brings the highlight (K5-1).
    @AccessibilityFocusState private var popUpHasVoiceOverCursor: Bool

    var body: some View {
        if let controls = model.chosenControls, let name = model.chosenPlayerName {
            let unusable = Unusable(controls)
            let unavailable = unusable != nil
            Card(Text(verbatim: name)) {
                Group {
                    if controls.listedChoices.count > 1, !unavailable {
                        mainControlPopUp(controls, player: name)
                    } else {
                        PlainMainControlRow(control: controls.main.kind).unavailable(unavailable)
                    }
                }
                // Where Media Player's Controls row scrolls the page to.
                .background { ScrollAnchor(id: AnyHashable(SettingsCard.playerControls)) }
                if let unusable {
                    SwitchRow(Text(verbatim: BackupText.uses), isOn: .constant(false)).unavailable(true)
                    NoteLabel(unusable.note(name), kind: .info)
                    Button { unusable.fix(model.actions) } label: { Text(verbatim: unusable.button) }
                        .buttonStyle(.chip)
                } else {
                    SwitchRow(Text(verbatim: BackupText.uses), subtitle: Text(verbatim: BackupText.usesSubtitle),
                              isOn: switchBinding(controls, \.usesBackups), isCurrent: isFocus)
                    if controls.hasPanelBackup {
                        DependentRow {
                            VStack(alignment: .leading, spacing: 4) {
                                SwitchRow(Text(verbatim: BackupText.panelWhileMuted), subtitle: Text(verbatim: BackupText.panelSubtitle),
                                          isOn: switchBinding(controls, \.panelWhileMuted))
                                    .unavailable(!controls.switches.usesBackups)
                                if !controls.switches.usesBackups { NoteLabel(BackupText.off, kind: .info) }
                            }
                        }
                    }
                    // Turning them off would leave it uncontrolled: said here too (D5), under
                    // the rows that depend on the switch.
                    if let permission = model.backupsStandIn {
                        NoteLabel(ControlPermissionNote.standInNote(permission, player: name))
                    }
                }
                Button { showsDetails = true } label: { Text(verbatim: BackupText.details) }
                    .buttonStyle(.chip)
            } footer: {
                RestoreDefaultsButton(model: model, card: .playerControls)
            }
            .sheet(isPresented: $showsDetails) {
                ControlDetailsView(player: name, controls: model.chosenControls ?? controls) { showsDetails = false }
            }
        }
    }

    /// "Main control" and its pop-up, as About's update pop-up (borderless,
    /// Return or Space shows the choices, ← and → choose), the chosen
    /// control's note under it. A click anywhere in it shows the choices.
    private func mainControlPopUp(_ controls: PlayerControls, player: String) -> some View {
        // The panel last, apart: it opens on screen for a moment.
        // A control not learned yet among them, dimmed (the user, 2026-11-05).
        let quiet = controls.listedChoices.filter { $0.kind != .panel }
        let panel = controls.listedChoices.first { $0.kind == .panel }
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(verbatim: BackupText.mainControlRow) // a row's title
                    .accessibilityHidden(true) // the pop-up says it, as its label
                Spacer(minLength: 8)
                Picker(selection: Binding(
                    get: { (model.chosenControls ?? controls).main.kind },
                    set: { model.chooseMainControl($0) }
                )) {
                    ForEach(quiet, id: \.kind) { item($0, controls: controls) }
                    if let panel {
                        Divider()
                        item(panel, controls: controls)
                    }
                } label: {
                    Text(verbatim: BackupText.mainControlRow)
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .buttonStyle(.borderless)
                .fixedSize()
                .opened(by: popUp)
                .accessibilityFocused($popUpHasVoiceOverCursor)
            }
            ChosenControlNote(control: controls.main, player: player)
        }
        // A click anywhere in the row shows the choices, as one on a switch row turns it.
        .clickAnywhere { popUp.open() }
        .highlightableRow(press: { popUp.open() }, adjust: { step in
            if let kind = Self.steppedMainControl(model.chosenControls ?? controls, by: step) { model.chooseMainControl(kind) }
        }, isCurrent: isFocus, arrivalSpeech: PopUpOpener.arrivalSpeech(BackupText.mainControlRow) {
            let now = model.chosenControls ?? controls
            return BackupText.item(now.main, recommended: now.main.kind == controls.recommended,
                                  notYet: controls.notYetChoices.contains(now.main))
        }, voiceOverTarget: $popUpHasVoiceOverCursor)
    }

    /// The main control ← (-1) or → (1) chooses, in the order the pop-up
    /// shows the choices: the panel last; one not learned yet isn't among
    /// them. At either end, the one there.
    static func steppedMainControl(_ controls: PlayerControls, by step: Int) -> WayOrder.Kind? {
        let shown = controls.choices.filter { $0.kind != .panel } + controls.choices.filter { $0.kind == .panel }
        return shown.map(\.kind).stepping(from: controls.main.kind, by: step)
    }

    /// A pop-up item: the control's name with how its check found it, in
    /// words and its mark (`BackupText.item`).
    /// One not learned yet ("… (not learned yet)") is dimmed and can't be chosen.
    private func item(_ control: PlayerControls.Control, controls: PlayerControls) -> some View {
        let notYet = controls.notYetChoices.contains(control)
        let title = BackupText.item(control, recommended: control.kind == controls.recommended, notYet: notYet)
        return Label {
            Text(verbatim: title)
        } icon: {
            Image(nsImage: Self.markImage(control.found?.mark ?? .notTried))
        }
        .tag(control.kind)
        .selectionDisabled(notYet)
    }

    /// The card's rows stand for what Media Player's Controls row opened:
    /// the highlight goes to the first one that can take it.
    private var isFocus: () -> Bool {
        { [model] in model.fineTuningFocus == .playerControls }
    }

    /// One of its switches, set through AutoHush (an added app's setup keeps it).
    private func switchBinding(_ controls: PlayerControls, _ path: WritableKeyPath<BackupSwitches, Bool>) -> Binding<Bool> {
        Binding(get: { (model.chosenControls ?? controls).switches[keyPath: path] }, set: { value in
            var switches = (model.chosenControls ?? controls).switches
            switches[keyPath: path] = value
            model.actions?.setBackupSwitches(switches)
        })
    }

    /// A check's mark as a pop-up item's image, in `WayRow`'s symbols and
    /// colors (`CheckMarkSymbol`): drawn as they are (a menu draws a
    /// template image in its text's color).
    static func markImage(_ mark: CheckResult.Mark) -> NSImage {
        let symbol = CheckMarkSymbol(mark)
        let image = NSImage(systemSymbolName: symbol.name, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [symbol.nsColor])) ?? NSImage()
        image.isTemplate = false
        return image
    }
}

extension PlayerControlsCard {
    /// Why the chosen player's controls can't be used yet, with the note
    /// and the chip under it that fixes that, as Check Again… for an app
    /// added before backup controls were kept, so Learn Controls… for a web
    /// app not learned yet (D4, the release review, 2026-11-07).
    enum Unusable: Equatable {
        case needsCheckAgain, notLearned

        init?(_ controls: PlayerControls) {
            if controls.needsCheckAgain {
                self = .needsCheckAgain
            } else if controls.notLearned {
                self = .notLearned
            } else {
                return nil
            }
        }

        func note(_ player: String) -> String {
            switch self {
            case .needsCheckAgain: BackupText.checkAgain(player)
            case .notLearned: AppStatus.controlsNotLearnedLine
            }
        }

        var button: String {
            switch self {
            case .needsCheckAgain: ControlErrorFix.checkAgain.title
            case .notLearned: LearnControlsText.learnButton
            }
        }

        /// Its chip: Add an App on the player, or the window that learns its controls.
        @MainActor func fix(_ actions: (any AppActions)?) {
            switch self {
            case .needsCheckAgain: actions?.checkPlayerAgain()
            case .notLearned: actions?.learnControlsAgain()
            }
        }
    }
}

/// "Main control" and its one control, read only: nothing to choose.
private struct PlainMainControlRow: View {
    let control: WayOrder.Kind

    var body: some View {
        HStack {
            Text(verbatim: BackupText.mainControlRow)
            Spacer(minLength: 8)
            Text(verbatim: WayText.control(control)).foregroundStyle(.appSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Under the pop-up: how its check found the chosen control, as Add an App
/// and Details say it (`WayRow`'s note), a caption, or a warning where it
/// doesn't work in every window state; none for one kept before checks
/// tried window states.
private struct ChosenControlNote: View {
    let control: PlayerControls.Control
    let player: String

    var body: some View {
        if let found = control.found {
            // A check with the app's windows closed tried only that state.
            let note = AddAppText.wayNote(found, app: player, windowsClosed: found.states.contains { $0.state == .windowsClosed })
            if found.mark == .some {
                NoteLabel(note, font: .appCaption)
            } else {
                Text(verbatim: note).captionStyle()
            }
        }
    }
}
