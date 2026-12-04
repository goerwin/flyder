import Foundation

/// Where the drawer goes when the finger lets go: a flick decides, otherwise whether it was
/// past halfway. A pause before letting go counts as no flick, whatever the speed was before.
enum DrawerSettle {
    /// Points per second.
    static let flickSpeed = 300.0
    /// Seconds without moving that cancel a flick.
    static let pause = 0.12

    /// - Parameters:
    ///   - position: how much of the drawer shows, 0...width.
    ///   - velocity: the last horizontal speed, positive towards opening.
    ///   - stillFor: seconds since the finger last moved.
    static func opens(position: Double, width: Double, velocity: Double, stillFor: Double) -> Bool {
        let velocity = stillFor > pause ? 0 : velocity
        if velocity > flickSpeed { return true }
        if velocity < -flickSpeed { return false }
        return position > width / 2
    }
}
