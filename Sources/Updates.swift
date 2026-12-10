import AppKit

/// Where releases are published; the update check reads the latest release from here.
let repositorySlug = "kolbicz/ChargeMenu"
let repositoryURL = URL(string: "https://github.com/\(repositorySlug)")!

var appVersion: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
}

/// Checks GitHub for a newer release: quietly once a day, or on request from the menu.
final class UpdateChecker: ObservableObject {
    /// Set when a release newer than the running app exists.
    @Published var availableVersion: String?
    private var releasePage = repositoryURL.appendingPathComponent("releases/latest")
    private var timer: Timer?

    init() {
        check(userInitiated: false)
        let timer = Timer(timeInterval: 24 * 60 * 60, repeats: true) { [weak self] _ in
            self?.check(userInitiated: false)
        }
        timer.tolerance = 60 * 60
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func check(userInitiated: Bool) {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repositorySlug)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: request) { data, response, _ in
            struct Release: Decodable {
                let tag_name: String
                let html_url: URL
            }
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            let release = ok ? data.flatMap { try? JSONDecoder().decode(Release.self, from: $0) } : nil
            DispatchQueue.main.async {
                guard let release else {
                    if userInitiated { self.showCheckFailed() }
                    return
                }
                let latest = release.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
                let isNewer = latest.compare(appVersion, options: .numeric) == .orderedDescending
                self.availableVersion = isNewer ? latest : nil
                self.releasePage = release.html_url
                if userInitiated {
                    isNewer ? self.showUpdateAvailable(latest) : self.showUpToDate()
                }
            }
        }.resume()
    }

    func openReleasePage() {
        NSWorkspace.shared.open(releasePage)
    }

    // MARK: Dialogs

    func showUpdateAvailable(_ version: String) {
        let alert = NSAlert()
        alert.messageText = String(localized: "A New Version Is Available")
        alert.informativeText = String(localized: "ChargeMenu \(version) is available. You have version \(appVersion).")
        alert.addButton(withTitle: String(localized: "Download"))
        alert.addButton(withTitle: String(localized: "Later"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { openReleasePage() }
    }

    private func showUpToDate() {
        let alert = NSAlert()
        alert.messageText = String(localized: "ChargeMenu Is Up to Date")
        alert.informativeText = String(localized: "Version \(appVersion) is the latest version.")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func showCheckFailed() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Could Not Check for Updates")
        alert.informativeText = String(localized: "Check your internet connection and try again.")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

/// The standard macOS About panel: icon, name and version, plus a short description and a link.
func showAboutPanel() {
    let centered = NSMutableParagraphStyle()
    centered.alignment = .center
    let base: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
        .foregroundColor: NSColor.labelColor,
        .paragraphStyle: centered,
    ]
    let credits = NSMutableAttributedString(
        string: String(localized: "Battery levels of your mouse and keyboard in the menu bar.") + "\n\n",
        attributes: base)
    var link = base
    link[.link] = repositoryURL
    credits.append(NSAttributedString(string: "github.com/\(repositorySlug)", attributes: link))

    NSApp.activate(ignoringOtherApps: true)
    NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
}
