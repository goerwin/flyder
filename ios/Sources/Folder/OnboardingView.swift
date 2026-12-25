import SwiftUI

/// First launch, or the saved folder is gone.
struct OnboardingView: View {
    let message: String?
    let choose: (URL) async -> Void
    @State private var isPicking = false

    var body: some View {
        VStack(spacing: 10) {
            Image("Logo")
                .resizable()
                .frame(width: 84, height: 84)
                .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                .padding(.bottom, 8)
                .accessibilityHidden(true)
            Text("Flyder").font(.largeTitle.bold())
            Text("Open a folder from Files or iCloud Drive.\nFlyder remembers it, and the last file you had open.")
                .foregroundStyle(Color.quiet)
                .padding(.bottom, 18)
            if let message {
                Text(message).foregroundStyle(Color.negative).padding(.bottom, 8)
            }
            Button("Open Folder") { isPicking = true }
                .buttonStyle(.borderedProminent)
                .tint(.violet)
                .controlSize(.large)
        }
        .multilineTextAlignment(.center)
        .padding(30)
        .folderPicker(isPresented: $isPicking, choose: choose)
    }
}

extension View {
    /// The system folder picker (Files, iCloud Drive, other providers).
    func folderPicker(isPresented: Binding<Bool>, choose: @escaping (URL) async -> Void) -> some View {
        fileImporter(isPresented: isPresented, allowedContentTypes: [.folder]) { result in
            guard case .success(let folder) = result else { return }
            Task { await choose(folder) }
        }
    }
}
