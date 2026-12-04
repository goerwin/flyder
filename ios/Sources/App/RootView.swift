import SwiftUI

struct RootView: View {
    let model: FolderModel

    var body: some View {
        switch model.screen {
        case .launching: Color(.systemBackground)
        case .onboarding(let message): OnboardingView(message: message) { await model.choose($0) }
        case .folder(let name): FolderView(model: model, name: name)
        }
    }
}
