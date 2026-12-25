import SwiftUI

/// Half-height sheets are glass, which turns a gray that text gets lost in. These keep them
/// solid, and looking the same at full height.
extension View {
    /// For each page of a sheet's `NavigationStack`.
    func solidSheet() -> some View {
        scrollContentBackground(.hidden).containerBackground(Color(.systemGroupedBackground), for: .navigation)
    }

    /// For the rows of its lists.
    func solidRows() -> some View { listRowBackground(Color(.secondarySystemGroupedBackground)) }
}
