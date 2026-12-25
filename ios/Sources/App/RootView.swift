import SwiftUI

struct RootView: View {
    let model: FolderModel
    let voice: VoiceNotesModel

    var body: some View {
        switch model.screen {
        case .launching: Color(.systemBackground)
        case .onboarding(let message): OnboardingView(message: message) { await model.choose($0) }
        case .folder: WorkspaceView(model: model, voice: voice).ignoresSafeArea()
        }
    }
}
