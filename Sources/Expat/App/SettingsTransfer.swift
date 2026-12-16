import SwiftUI
import UniformTypeIdentifiers

/// Saving the choices to a file and loading them again, for moving to a new Mac.
enum SettingsTransfer {
    private static var utilityIDs: [String] { Registry.utilities.map(\.id) }

    /// Asks where to save, then writes the file. Returns what to tell the user.
    static func export(done: @escaping (String) -> Void) {
        let panel = NSSavePanel()
        panel.title = "Export Expat settings"
        panel.nameFieldStringValue = "Expat Settings.plist"
        panel.allowedContentTypes = [.propertyList]
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let settings = SettingsTransferRules.exported(UserDefaults.standard.dictionaryRepresentation(), utilityIDs: utilityIDs)
                let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
                try SettingsTransferRules.document(settings: settings, app: version).write(to: url, options: .atomic)
                done("Settings exported")
            } catch {
                alert("The settings could not be saved", error.localizedDescription)
            }
        }
    }

    /// Asks for a file, shows what it holds, and on a yes applies it and restarts Expat.
    static func importFile() {
        let panel = NSOpenPanel()
        panel.title = "Import Expat settings"
        panel.allowedContentTypes = [.propertyList]
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let contents: SettingsTransferRules.Contents
            do {
                contents = try SettingsTransferRules.read(Data(contentsOf: url), utilityIDs: utilityIDs)
            } catch SettingsTransferRules.ReadError.newerFormat {
                return alert("This file is from a newer Expat", "Update Expat, then try again.")
            } catch {
                return alert("This is not an Expat settings file", "Choose a file made with Export settings.")
            }
            let when = contents.date.map { " on " + $0.formatted(date: .long, time: .omitted) } ?? ""
            let confirm = NSAlert()
            confirm.messageText = "Replace your settings with the ones in this file?"
            confirm.informativeText = "Exported\(when)\(contents.app.isEmpty ? "" : " from Expat \(contents.app)"), with \(contents.settings.count) settings. Expat restarts to use them. Accessibility access is not part of the file, so grant it again on a new Mac."
            confirm.addButton(withTitle: "Replace and Restart")
            confirm.addButton(withTitle: "Cancel")
            guard confirm.runModal() == .alertFirstButtonReturn else { return }
            apply(contents)
        }
    }

    private static func apply(_ contents: SettingsTransferRules.Contents) {
        let defaults = UserDefaults.standard
        let current = Bundle.main.bundleIdentifier.flatMap { defaults.persistentDomain(forName: $0) } ?? [:]
        for key in SettingsTransferRules.staleKeys(current: current, incoming: contents.settings, utilityIDs: utilityIDs) {
            defaults.removeObject(forKey: key)
        }
        for (key, value) in contents.settings { defaults.set(value, forKey: key) }
        defaults.synchronize()
        // Opens Expat again once this copy has gone, as an update does.
        let relaunch = Process()
        relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
        relaunch.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$2\"",
                              "sh", String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundleURL.path]
        try? relaunch.run()
        NSApp.terminate(nil)
    }

    private static func alert(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.runModal()
    }
}
