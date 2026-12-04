import Observation

/// Runs `update` now and again whenever an observable value it read changes, for UIKit views.
@MainActor
func trackChanges(_ update: @escaping @MainActor () -> Void) {
    withObservationTracking(update) {
        Task { @MainActor in trackChanges(update) }
    }
}
