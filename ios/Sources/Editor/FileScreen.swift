import UIKit

/// The open file under the title bar: the editor, or why there's nothing to edit. The title
/// shows the file's name, and below it its folder and "Editing" / "Saved".
final class FileScreen: UIViewController {
    private let file: FolderModel.OpenFile?
    private let onMove: (Int, Double) -> Void

    init(file: FolderModel.OpenFile?, onMove: @escaping (Int, Double) -> Void) {
        self.file = file
        self.onMove = onMove
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.title = file.map { ($0.path as NSString).lastPathComponent }
        guard let file else { return show(message: "No File Open", detail: "Open a file from the drawer.", symbol: "doc.text") }
        switch file.content {
        case .loading: break
        case .downloading: show(loading: "Loading...")
        case .unsupported: show(message: "Not a Text File", detail: "Flyder opens UTF-8 text files.", symbol: "doc")
        case .failed(let message): show(message: "Can't Open This File", detail: message, symbol: "exclamationmark.triangle")
        case .document(let document):
            let editor = EditorViewController(document: document, caret: file.caret, scroll: file.scroll, startsTyping: file.startsTyping)
            editor.onMove = onMove
            addChild(editor)
            view.addSubview(editor.view)
            editor.view.frame = view.bounds
            editor.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            editor.didMove(toParent: self)
            trackChanges { [weak self] in self?.showStatus(of: document) }
        }
    }

    private func showStatus(of document: DocumentSession) {
        let folder = (document.path as NSString).deletingLastPathComponent
        let status = switch document.status {
        case .saved: "Saved"
        case .editing: "Editing"
        case .failed: "Not saved"
        }
        var subtitle = AttributedString(folder.isEmpty ? status : "\(folder) · \(status)")
        subtitle.uiKit.foregroundColor = .quiet
        navigationItem.attributedSubtitle = subtitle
    }

    private func show(message: String, detail: String, symbol: String) {
        var configuration = UIContentUnavailableConfiguration.empty()
        configuration.text = message
        configuration.secondaryText = detail
        configuration.secondaryTextProperties.color = .quiet
        configuration.image = UIImage(systemName: symbol)
        contentUnavailableConfiguration = configuration
    }

    private func show(loading: String) {
        var configuration = UIContentUnavailableConfiguration.loading()
        configuration.text = loading
        configuration.textProperties.color = .quiet
        contentUnavailableConfiguration = configuration
    }
}
