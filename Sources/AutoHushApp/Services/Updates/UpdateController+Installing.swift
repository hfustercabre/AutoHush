import AppKit
import AutoHushKit

// UpdateController: downloading and installing.
extension UpdateController {
    /// Downloads `release` and keeps it, then lets the user know. A setting
    /// changed meanwhile (Notify me, automatic checks off) applies once it
    /// ends: the download is then deleted, and not announced. A failed
    /// download is tried again at the next automatic run.
    func download(_ release: AppRelease) async {
        guard !isDownloading else { return }
        let task = Task { await runDownload(release) }
        downloading = (release.version, task)
        await task.value
    }

    /// Its end says nothing while an update installs (one asked for
    /// meanwhile): the status and the notifications are the install's then.
    private func runDownload(_ release: AppRelease) async {
        let version = release.version.description
        logger.info("Downloading \(version, privacy: .public)")
        showStatus(String(localized: "Downloading version \(version)…",
                          table: "Updates", comment: "Update status in Settings; %@ is a version number"))
        do {
            try await downloads.store(release, at: now(), allowsConstrainedNetwork: false)
            logger.info("Downloaded \(version, privacy: .public), kept for 7 days")
            preferences.expiredUpdateVersion = nil
            downloading = nil
            tidy() // a setting changed meanwhile
            reportOffer()
            guard !isInstalling else { return }
            showStatus(availableStatus(release))
            if downloads.isKept(release) { announce(.downloaded(release.version)) }
        } catch {
            downloading = nil
            logger.error("Downloading \(version, privacy: .public) failed: \(error)")
            guard !isInstalling else { return }
            showStatus(String(localized: "Couldn’t download version \(version).",
                              table: "Updates", comment: "Update status in Settings; %@ is a version number"))
        }
    }

    /// At launch: cleans up after an update AutoHush quit while preparing.
    func putBackWhatWasLeft() {
        Task { await installer.putBackWhatWasLeft() }
    }

    /// Installs `release`, from a kept download when there's an intact one
    /// (one under way is waited for), then quits so that the new version
    /// opens. An automatic install gives
    /// up quietly when AutoHush got busy meanwhile; a failed one is reported:
    /// in an alert when the user asked for it, otherwise in a notification.
    func install(_ release: AppRelease, userInitiated: Bool) async {
        guard !isInstalling else { return }
        isInstalling = true
        let version = release.version.description
        if let downloading, downloading.version == release.version {
            logger.info("\(version, privacy: .public) is being downloaded: it installs after that")
            await downloading.task.value
        }
        let image = await downloads.image(for: release)
        logger.info("Installing \(version, privacy: .public) (\(userInitiated ? "asked for" : "automatic", privacy: .public), \(image == nil ? "downloading it" : "from the kept download", privacy: .public))")
        showStatus(String(localized: "Installing version \(version)…",
                          table: "Updates", comment: "Update status in Settings; %@ is a version number"))
        do {
            // Automatic installs, like automatic downloads, wait out Low Data Mode.
            let update = try await installer.prepare(release, image: image, allowsConstrainedNetwork: userInitiated)
            guard userInitiated || isQuietMoment() else {
                logger.info("AutoHush got busy while \(version, privacy: .public) was prepared: it installs at the next quiet moment")
                installer.discard(update)
                isInstalling = false
                showStatus(availableStatus(release))
                tidy() // a setting changed meanwhile
                return
            }
            try installer.install(update)
            downloads.remove()
            logger.info("Installed \(version, privacy: .public); relaunching")
            quit()
        } catch {
            // A kept download that didn't install isn't trusted again.
            if image != nil { downloads.remove() }
            isInstalling = false
            tidy() // a setting changed meanwhile
            logger.error("Installing \(version, privacy: .public) failed: \(error)")
            showStatus(String(localized: "Couldn’t install version \(version).",
                              table: "Updates", comment: "Update status in Settings; %@ is a version number"))
            if userInitiated {
                let reason = error.localizedDescription
                showAlert { self.presentInstallError(reason, release: release) }
            } else {
                failedAutomaticInstall = release.version
                announce(.installFailed(release.version))
            }
        }
    }
}
