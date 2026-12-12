// Headless tests of the real services. Nothing moves the pointer, types or takes focus.
// Run with ./headless.sh, optionally followed by a suite name.
import Cocoa

_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)

let suites: [(String, () -> Void)] = [("visible", visibleSuite), ("quit", quitSuite), ("update", updateSuite), ("network", networkSuite), ("system", systemSuite), ("uninstall", uninstallSuite), ("color", colorSuite), ("awake", awakeSuite), ("cleaner", cleanerSuite), ("mixer", mixerSuite), ("displays", displaySuite)]
let only = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : ""
for (name, suite) in suites where only.isEmpty || name == only { suite() }

print(failures == 0 ? "All headless checks passed (\(skipped) skipped)." : "\(failures) FAILED (\(skipped) skipped).")
exit(failures == 0 ? 0 : 1)
