import CoreGraphics
import Foundation

struct DisplayInfo: Equatable, Identifiable {
    let id: CGDirectDisplayID
    var name: String
    let builtIn: Bool
    let identity: DisplayRules.Identity
    var frame: CGRect
    var isMain: Bool
    /// The display it mirrors, or 0.
    var mirrors: CGDirectDisplayID
    var rotation: Int
    /// Physical pixels of the panel.
    var native: CGSize
    /// The size the screen says it is; often only roughly true.
    var millimeters = CGSize.zero
    /// The panel's pixels as the screen stands, so turned screens are the right way round.
    var upright: CGSize { rotation % 180 == 0 ? native : CGSize(width: native.height, height: native.width) }
}

enum DisplayChange: Equatable {
    case mode(CGDirectDisplayID, DisplayRules.Mode)
    case origin(CGDirectDisplayID, CGPoint)
    /// nil stops mirroring.
    case mirror(CGDirectDisplayID, of: CGDirectDisplayID?)
}

struct ColorProfile: Equatable, Hashable {
    let name: String
    let url: URL
}

/// What switching GPU dithering did, as read back from the graphics chip.
enum DitherResult: Equatable {
    case applied
    /// Written, but the chip does not say what it holds now.
    case unverified
    /// Written, and the chip still holds the old value: this Mac does not let apps change it.
    case ignored
    /// No monitor is connected to change it for.
    case noMonitor
}

/// Everything that touches a screen. Tests use a fake, so they can never change the real one.
protocol DisplayHardware: AnyObject {
    func displays() -> [DisplayInfo]
    func modes(of id: CGDirectDisplayID) -> [DisplayRules.Mode]
    func currentMode(of id: CGDirectDisplayID) -> DisplayRules.Mode?

    /// Apple displays only; nil for any other.
    func brightness(of id: CGDirectDisplayID) -> Double?
    func setBrightness(_ value: Double, of id: CGDirectDisplayID)
    /// DDC, for other monitors. Slow: keep it off the main thread.
    func control(_ code: DisplayRules.Code, of id: CGDirectDisplayID) -> (current: UInt16, max: UInt16)?
    @discardableResult
    func setControl(_ code: DisplayRules.Code, _ value: UInt16, of id: CGDirectDisplayID) -> Bool
    /// Darkens the picture and bends its midtones; 1 and 1 give it back.
    func tone(dim: Double, contrast: Double, of id: CGDirectDisplayID)
    /// Whether the graphics chip dithers on monitor connections; nil if it cannot be asked.
    func dithering() -> Bool?
    @discardableResult
    func setDithering(_ on: Bool) -> DitherResult

    /// `permanently` false lasts only as long as Expat runs.
    @discardableResult
    func apply(_ changes: [DisplayChange], permanently: Bool) -> Bool

    /// Takes back every change that was not made to last. A mode some other tool added can no longer be
    /// chosen once left, so this, not choosing it again, is how to go back.
    func restore()

    func profiles() -> [ColorProfile]
    func profile(of id: CGDirectDisplayID) -> URL?
    /// nil goes back to the display's own.
    func setProfile(_ url: URL?, of id: CGDirectDisplayID)
    /// After a profile was set: macOS has replaced the screen's color curve, so the one kept to reshape
    /// (the old profile's) is let go and the new one read when next needed.
    func profileApplied(of id: CGDirectDisplayID)

    func canRotate(_ id: CGDirectDisplayID) -> Bool
    func rotate(_ id: CGDirectDisplayID, to degrees: Int)
}
