// A background app for headless tests. Its windows sit far outside every display and it is never
// activated, so nothing shows and focus stays where it was.
// Usage: probe <log file> [two] [dialog] [hide-on-close] [keep] [tone]
import AVFoundation
import Cocoa

let args = Array(CommandLine.arguments.dropFirst())
let logURL = URL(fileURLWithPath: args[0])
FileManager.default.createFile(atPath: logURL.path, contents: nil)
let logHandle = try! FileHandle(forWritingTo: logURL)
func log(_ line: String) { logHandle.write(Data((line + "\n").utf8)) }
let options = Set(args.dropFirst())

final class Offscreen: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var windows: [NSWindow] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        make("Main")
        if options.contains("two") { make("Second") }
        if options.contains("dialog") { make("Dialog").setAccessibilitySubrole(.dialog) }
        if options.contains("tone") { play() }
        log("ready")
    }

    private let engine = AVAudioEngine()

    /// A very quiet tone, far below what can be heard at any ordinary volume, so there is sound to find.
    func play() {
        var phase: Float = 0
        let format = engine.outputNode.inputFormat(forBus: 0)
        let step = Float(440 * 2 * Double.pi / format.sampleRate)
        let source = AVAudioSourceNode { _, _, frames, list in
            let buffers = UnsafeMutableAudioBufferListPointer(list)
            for frame in 0..<Int(frames) {
                phase += step
                for buffer in buffers { buffer.mData?.assumingMemoryBound(to: Float.self)[frame] = sinf(phase) * 0.0005 }
            }
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: nil)
        do { try engine.start() } catch { log("no sound: \(error)") }
    }

    @discardableResult
    func make(_ title: String) -> NSWindow {
        let w = Offscreen(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        w.title = title
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.setFrame(NSRect(x: -20000 - 40 * windows.count, y: -20000, width: 500, height: 320), display: true)
        w.orderBack(nil)
        windows.append(w)
        return w
    }

    /// As many apps do: the close button only puts the window away.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard options.contains("hide-on-close") else { return true }
        sender.orderOut(nil)
        return false
    }

    /// As with unsaved work: asked to quit, the app stays.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        log("asked to quit")
        return options.contains("keep") ? .terminateCancel : .terminateNow
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
NSWindow.allowsAutomaticWindowTabbing = false
let delegate = Delegate()
app.delegate = delegate
signal(SIGUSR1, SIG_IGN)
let hide = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
hide.setEventHandler { app.hide(nil) }
hide.resume()
app.run()
