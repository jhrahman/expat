import Foundation

enum Memory {
    /// The panel and the settings window leave many freed pages behind, which the allocator keeps for
    /// next time. Handing them back keeps Expat small while it sits in the background.
    static func trim() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { malloc_zone_pressure_relief(nil, 0) }
    }
}
