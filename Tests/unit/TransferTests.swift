import Foundation

func transferTests() {
    let ids = SearchIndex.pageNames.keys.filter { $0 != "general" }.sorted()
    func exportable(_ key: String) -> Bool { SettingsTransferRules.isExportable(key, utilityIDs: ids) }

    check(exportable("snap.edges") && exportable("keys.quitHold") && exportable("switcher.trigger"), "a utility's own keys are exported")
    check(exportable("enabled") && exportable("delayMs") && exportable("startHidden") && exportable("appearance"), "the app's and Hover Focus's old keys are exported")
    check(!exportable("updates.lastCheck") && !exportable("network.usage") && !exportable("keepAwake.until") && !exportable("displays.seen"), "memory of what happened is not")
    check(!exportable("debug") && !exportable("promptedAccessibility") && !exportable("NSWindow Frame Expat") && !exportable("snapshot.edges"), "other keys are not")

    // Every preference key the code reads or writes is either exported or knowingly left out.
    let notPreferences: Set<String> = ["a", "b", "canChangeOrientation", "displayID", "displays", "fill", "orientation"]
    let leftOut: Set<String> = ["debug", "promptedAccessibility"]
    var unclassified: [String] = []
    if let files = FileManager.default.enumerator(atPath: "Sources/Expat") {
        let pattern = try! NSRegularExpression(pattern: #"(?:forKey|key): "([^"\\]+)""#)
        for case let path as String in files where path.hasSuffix(".swift") {
            guard let text = try? String(contentsOfFile: "Sources/Expat/" + path, encoding: .utf8) else { continue }
            for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                let key = String(text[Range(match.range(at: 1), in: text)!])
                if !exportable(key) && !SettingsTransferRules.state.contains(key) && !notPreferences.contains(key) && !leftOut.contains(key) {
                    unclassified.append(key)
                }
            }
        }
    }
    check(unclassified.isEmpty, "every preference key is classified" + (unclassified.isEmpty ? "" : ": \(Set(unclassified).sorted())"))

    // A round trip through a file.
    let all: [String: Any] = ["snap.edges": false, "snap.modifiers": "optionCommand", "scroll.excluded": ["com.a.b"], "appearance": "dark",
                              "updates.lastCheck": 5.0, "debug": true, "taskbar.position": "left", "mixer.volumes": ["x": 0.5]]
    let chosen = SettingsTransferRules.exported(all, utilityIDs: ids)
    check(Set(chosen.keys) == ["snap.edges", "snap.modifiers", "scroll.excluded", "appearance", "taskbar.position", "mixer.volumes"], "only choices are written")
    let when = Date(timeIntervalSince1970: 1_700_000_000)
    if let data = try? SettingsTransferRules.document(settings: chosen, app: "0.4.3", date: when),
       let read = try? SettingsTransferRules.read(data, utilityIDs: ids) {
        check((read.settings["snap.edges"] as? Bool) == false && (read.settings["scroll.excluded"] as? [String]) == ["com.a.b"]
              && (read.settings["mixer.volumes"] as? [String: Double])?["x"] == 0.5, "values come back as they were")
        check(read.app == "0.4.3" && read.date == when, "the version and date come back")
    } else {
        check(false, "a settings file can be written and read")
    }

    // A file cannot set anything but choices.
    let hostile: [String: Any] = ["debug": true, "updates.lastCheck": 1.0, "snap.edges": true, "NSNavLastRootDirectory": "/"]
    if let data = try? SettingsTransferRules.document(settings: hostile, app: "x"),
       let read = try? SettingsTransferRules.read(data, utilityIDs: ids) {
        check(Set(read.settings.keys) == ["snap.edges"], "reading drops keys a settings file may not hold")
    }
    check((try? SettingsTransferRules.read(Data("hello".utf8), utilityIDs: ids)) == nil, "a file that is not settings is refused")
    let other = try? PropertyListSerialization.data(fromPropertyList: ["name": "x"], format: .xml, options: 0)
    var refused: SettingsTransferRules.ReadError?
    do { _ = try SettingsTransferRules.read(other ?? Data(), utilityIDs: ids) } catch { refused = error as? SettingsTransferRules.ReadError }
    check(refused == .notASettingsFile, "another property list is refused too")
    let future = try? PropertyListSerialization.data(fromPropertyList: ["format": 99, "settings": [String: Any]()], format: .xml, options: 0)
    refused = nil
    do { _ = try SettingsTransferRules.read(future ?? Data(), utilityIDs: ids) } catch { refused = error as? SettingsTransferRules.ReadError }
    check(refused == .newerFormat, "a file from a newer Expat is refused")

    check(SettingsTransferRules.staleKeys(current: ["snap.edges": 1, "scroll.step": 2, "debug": 1, "updates.lastCheck": 3],
                                          incoming: ["snap.edges": true], utilityIDs: ids) == ["scroll.step"],
          "choices missing from the file go back to their defaults, memory is left alone")
}
