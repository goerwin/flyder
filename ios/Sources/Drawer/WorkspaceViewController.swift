import SwiftUI
import UIKit

/// The editor first, with the drawer on its left. Dragging right pulls the drawer out
/// under the finger (`DrawerSwipe`); dragging it back or tapping the dimmed editor closes it. The bottom
/// buttons (drawer, voice note, file actions) sit in thumb reach and hide while typing or with the drawer out.
final class WorkspaceViewController: UIViewController, UIGestureRecognizerDelegate {
    private let model: FolderModel
    private let voice: VoiceNotesModel
    private let navigation = UINavigationController()
    private let dim = UIView()
    private var drawer: UIHostingController<DrawerView>!
    private let filesButton = UIButton(configuration: .glass())
    private let micButton = UIButton(configuration: .glass())
    private let moreButton = UIButton(configuration: .glass())
    private var recordingSheet: UIViewController?
    private var noticeBar: UIHostingController<NoticeBar>?
    private var noticeTimeout: Task<Void, Never>?
    private var hasAppeared = false
    private let openPan = UIPanGestureRecognizer()
    private let closePan = UIPanGestureRecognizer()

    /// How much of the drawer shows, 0...drawerWidth.
    private var drawerPosition = 0.0 {
        didSet { layoutDrawer() }
    }
    private var isDrawerOpen: Bool { drawerPosition > 0 }
    private var drag: (base: Double, lastMove: Date)?
    private var isTyping = false
    private var shownFile: FolderModel.OpenFile?

    init(model: FolderModel, voice: VoiceNotesModel) {
        self.model = model
        self.voice = voice
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private var drawerWidth: Double { view.bounds.width * 0.84 }

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(navigation)
        view.addSubview(navigation.view)
        navigation.view.frame = view.bounds
        navigation.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        navigation.didMove(toParent: self)

        setUpButtons()

        dim.backgroundColor = .black
        dim.alpha = 0
        dim.isUserInteractionEnabled = false
        dim.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(closeDrawer)))
        view.addSubview(dim)

        drawer = UIHostingController(rootView: DrawerView(model: model, voice: voice, close: { [weak self] in self?.closeDrawer() }, showDeleted: { [weak self] in
            self?.closeDrawer()
            self?.presentSheet(RecentlyDeletedView(model: self!.model) { [weak self] in self?.dismiss(animated: true) })
        }, showRecordings: { [weak self] in
            self?.closeDrawer()
            self?.showRecordings()
        }, showSettings: { [weak self] in
            self?.closeDrawer()
            self?.showSettings()
        }))
        drawer.view.accessibilityIdentifier = "Drawer"
        drawer.view.accessibilityElementsHidden = true
        addChild(drawer)
        view.addSubview(drawer.view)
        drawer.didMove(toParent: self)

        openPan.addTarget(self, action: #selector(dragged))
        openPan.delegate = self
        // Three fingers undo and redo.
        openPan.maximumNumberOfTouches = 1
        view.addGestureRecognizer(openPan)
        closePan.addTarget(self, action: #selector(dragged))
        closePan.delegate = self
        view.addGestureRecognizer(closePan)

        NotificationCenter.default.addObserver(self, selector: #selector(typingChanged), name: UITextView.textDidBeginEditingNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(typingChanged), name: UITextView.textDidEndEditingNotification, object: nil)

        trackChanges { [weak self] in self?.showFile() }
        trackChanges { [weak self] in self?.askAboutConflict() }
    }

    /// The app may open while a recording started from Control Center goes on, or just after.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasAppeared else { return }
        hasAppeared = true
        trackChanges { [weak self] in self?.showRecording() }
        trackChanges { [weak self] in self?.showNotice() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        dim.frame = view.bounds
        layoutDrawer()
    }

    // MARK: File

    private func showFile() {
        let file = model.file
        guard file != shownFile || navigation.viewControllers.isEmpty else { return }
        shownFile = file
        navigation.setViewControllers([FileScreen(file: file) { [weak self] in self?.model.editorMoved(caret: $0, scroll: $1) }], animated: false)
        moreButton.isEnabled = file != nil
    }

    /// The open file changed elsewhere while it had unsaved edits here.
    private func askAboutConflict() {
        guard model.conflict != nil, let path = model.file?.path, presentedViewController == nil || !(presentedViewController is UIAlertController) else { return }
        let alert = UIAlertController(
            title: "“\((path as NSString).lastPathComponent)” Changed Elsewhere",
            message: "It was changed on another device or app while you were editing it here. The text you don't keep stays in History.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Keep Mine", style: .default) { [weak self] _ in Task { await self?.model.keepMine() } })
        alert.addAction(UIAlertAction(title: "Use Theirs", style: .default) { [weak self] _ in self?.model.useTheirs() })
        present(alert, animated: true)
    }

    // MARK: Buttons

    private func setUpButtons() {
        for (button, symbol, label) in [(filesButton, "sidebar.leading", "Files"), (micButton, "mic", "Voice Note"), (moreButton, "ellipsis", "More")] {
            button.configuration?.image = UIImage(systemName: symbol)
            button.accessibilityLabel = label
            button.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(button)
            NSLayoutConstraint.activate([
                button.widthAnchor.constraint(equalToConstant: 50),
                button.heightAnchor.constraint(equalToConstant: 50),
                button.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -6),
            ])
        }
        filesButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16).isActive = true
        micButton.centerXAnchor.constraint(equalTo: view.centerXAnchor).isActive = true
        moreButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16).isActive = true
        filesButton.addAction(UIAction { [weak self] _ in self?.openDrawer() }, for: .primaryActionTriggered)
        micButton.addAction(UIAction { [weak self] _ in Task { await self?.voice.start() } }, for: .primaryActionTriggered)
        moreButton.addAction(UIAction { [weak self] _ in self?.showFileActions() }, for: .primaryActionTriggered)
    }

    @objc private func typingChanged() {
        isTyping = view.window.map { _ in navigation.view.containsFirstResponder } ?? false
        updateButtons()
    }

    /// The buttons step aside while typing (the keyboard bar has the tools) or with the drawer out.
    private func updateButtons() {
        let hidden = isTyping || isDrawerOpen
        UIView.animate(withDuration: 0.2) {
            for button in [self.filesButton, self.micButton, self.moreButton] {
                button.alpha = hidden ? 0 : 1
                button.transform = hidden ? CGAffineTransform(translationX: 0, y: 20) : .identity
            }
        }
        filesButton.isUserInteractionEnabled = !hidden
        micButton.isUserInteractionEnabled = !hidden
        moreButton.isUserInteractionEnabled = !hidden
    }

    // MARK: Voice notes

    private func showRecording() {
        if voice.live != nil, recordingSheet == nil {
            view.endEditing(true)
            let sheet = UIHostingController(rootView: RecordingSheet(voice: voice))
            sheet.isModalInPresentation = true
            sheet.overrideUserInterfaceStyle = .dark
            sheet.sheetPresentationController?.detents = [.custom { _ in RecordingSheet.height }]
            recordingSheet = sheet
            presentOnTop(sheet)
        } else if voice.live == nil, let sheet = recordingSheet {
            recordingSheet = nil
            sheet.presentingViewController?.dismiss(animated: true)
        }
    }

    private func showNotice() {
        let notice = voice.notice
        noticeTimeout?.cancel()
        noticeBar?.willMove(toParent: nil)
        noticeBar?.view.removeFromSuperview()
        noticeBar?.removeFromParent()
        noticeBar = nil
        guard let notice else { return }
        if notice == .needsNote {
            voice.dismissNotice()
            let prompt = UIHostingController(rootView: NotePrompt(voice: voice) { [weak self] in self?.dismiss(animated: true) })
            // UIKit doesn't read the detents SwiftUI sheets set. A detent leaves out the bottom safe area.
            let (width, bottom) = (view.bounds.width, view.safeAreaInsets.bottom)
            prompt.sheetPresentationController?.detents = [.custom { [weak prompt] _ in
                prompt.map { $0.sizeThatFits(in: CGSize(width: width, height: .infinity)).height - bottom }
            }]
            prompt.sheetPresentationController?.prefersGrabberVisible = true
            return presentOnTop(prompt)
        }
        let bar = UIHostingController(rootView: NoticeBar(result: notice.result, actions: actions(for: notice)) { [weak self] in self?.perform($0) })
        bar.view.backgroundColor = .clear
        bar.sizingOptions = .intrinsicContentSize
        bar.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(bar)
        view.insertSubview(bar.view, belowSubview: dim)
        NSLayoutConstraint.activate([
            bar.view.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            bar.view.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -32),
            bar.view.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -68),
        ])
        bar.didMove(toParent: self)
        noticeBar = bar
        UIAccessibility.post(notification: .announcement, argument: notice.summary)
        if notice == .transcribing { return }
        noticeTimeout = Task { [weak self] in
            // Longer for VoiceOver, which needs time to get to the buttons.
            try? await Task.sleep(for: .seconds(UIAccessibility.isVoiceOverRunning ? 20 : 6))
            if !Task.isCancelled { self?.voice.dismissNotice() }
        }
    }

    private func actions(for notice: VoiceNotesModel.Notice) -> [NoticeBar.Action] {
        switch notice {
        // Flyder only opens files of its folder.
        case .saved(let id, let note): [.undo(id)] + (model.path(of: note).map { [.open($0)] } ?? [])
        case .nothingHeard, .notTranscribed, .notSaved: [.recordings]
        case .waitingForSpeech, .microphoneOff: [.settings]
        case .transcribing, .needsNote, .couldNotRecord: []
        }
    }

    private func perform(_ action: NoticeBar.Action) {
        voice.dismissNotice()
        switch action {
        case .undo(let id): Task { await voice.undo(id) }
        case .open(let note): Task { await model.openFile(note) }
        case .recordings: showRecordings()
        case .settings: showSettings()
        }
    }

    private func showRecordings() {
        presentOnTop(sheet(RecordingsView(voice: voice) { [weak self] in self?.dismiss(animated: true) }))
    }

    private func showSettings() {
        presentOnTop(sheet(SettingsView(voice: voice) { [weak self] in self?.dismiss(animated: true) }))
    }

    /// Over whatever is on screen: a recording can start and end at any moment.
    private func presentOnTop(_ controller: UIViewController) {
        var top: UIViewController = self
        while let next = top.presentedViewController {
            if next.isBeingDismissed, let transition = next.transitionCoordinator {
                transition.animate(alongsideTransition: nil) { [weak self] _ in
                    DispatchQueue.main.async { self?.presentOnTop(controller) }
                }
                return
            }
            top = next
        }
        top.present(controller, animated: true)
    }

    // MARK: Drawer

    private func layoutDrawer() {
        guard let drawer else { return }
        let width = drawerWidth
        drawer.view.frame = CGRect(x: drawerPosition - width, y: 0, width: width, height: view.bounds.height)
        dim.alpha = width > 0 ? 0.3 * drawerPosition / width : 0
        dim.isUserInteractionEnabled = drawerPosition > 0
    }

    private func openDrawer() {
        view.endEditing(true)
        settle(open: true)
    }

    @objc private func closeDrawer() {
        drawer.view.endEditing(true)
        settle(open: false)
    }

    private func settle(open: Bool) {
        UIView.animate(withDuration: 0.32, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0) {
            self.drawerPosition = open ? self.drawerWidth : 0
        }
        drawer.view.accessibilityElementsHidden = !open
        updateButtons()
    }

    @objc private func dragged(_ pan: UIPanGestureRecognizer) {
        let width = drawerWidth
        switch pan.state {
        case .began:
            view.endEditing(true)
            drag = (isDrawerOpen ? width : 0, Date())
            drawer.view.accessibilityElementsHidden = false
            updateButtons()
        case .changed:
            guard let drag else { return }
            drawerPosition = min(max(drag.base + pan.translation(in: view).x, 0), width)
            if pan.velocity(in: view).x != 0 { self.drag?.lastMove = Date() }
        case .ended, .cancelled:
            guard let drag else { return }
            self.drag = nil
            let opens = pan.state == .ended && DrawerSettle.opens(
                position: drawerPosition, width: width, velocity: pan.velocity(in: view).x, stillFor: Date().timeIntervalSince(drag.lastMove)
            )
            settle(open: pan.state == .cancelled ? drag.base > 0 : opens)
        default: break
        }
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        gesture !== openPan || (!isDrawerOpen && DrawerSwipe.canStart(at: touch.location(in: view), on: touch.view, in: view))
    }

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        if gesture === openPan { return !isDrawerOpen && DrawerSwipe.isOpening(openPan.velocity(in: view)) }
        guard gesture === closePan, isDrawerOpen else { return false }
        // Only a sideways drag towards closing; a vertical one scrolls the drawer's list.
        let velocity = closePan.velocity(in: view)
        return velocity.x < 0 && abs(velocity.x) > abs(velocity.y)
    }

    /// Wins over scrolling, which starts at the same moment.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        gesture === openPan && other is UIPanGestureRecognizer && other.view is UIScrollView
    }

    // MARK: File actions

    private func showFileActions() {
        guard let path = model.file?.path else { return }
        let name = (path as NSString).lastPathComponent
        let sheet = UIAlertController(title: name, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "History", style: .default) { [weak self] _ in
            guard let self else { return }
            presentSheet(HistoryView(model: model) { [weak self] in self?.dismiss(animated: true) })
        })
        let revert = UIAlertAction(title: "Revert to Opened Version", style: .default) { [weak self] _ in
            Task { await self?.model.revert() }
        }
        revert.isEnabled = model.canRevert
        sheet.addAction(revert)
        sheet.addAction(UIAlertAction(title: "Rename", style: .default) { [weak self] _ in self?.askNewName(for: path) })
        sheet.addAction(UIAlertAction(title: "Share", style: .default) { [weak self] _ in self?.share(path) })
        sheet.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in self?.confirmDelete(name) })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.sourceView = moreButton
        present(sheet, animated: true)
    }

    private func confirmDelete(_ name: String) {
        let sheet = UIAlertController(title: "Delete “\(name)”?", message: "You can restore it from Recently Deleted for 7 days.", preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            guard let self else { return }
            Task {
                do {
                    try await self.model.delete()
                } catch {
                    self.showError("Can't Delete", error)
                }
            }
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.sourceView = moreButton
        present(sheet, animated: true)
    }

    /// A SwiftUI sheet that opens halfway and pulls up to full height.
    private func presentSheet(_ content: some View) {
        present(sheet(content), animated: true)
    }

    private func sheet(_ content: some View) -> UIViewController {
        let sheet = UIHostingController(rootView: content)
        sheet.sheetPresentationController?.detents = [.medium(), .large()]
        sheet.sheetPresentationController?.prefersGrabberVisible = true
        return sheet
    }

    private func askNewName(for path: String) {
        let name = (path as NSString).lastPathComponent
        let alert = UIAlertController(title: "Rename", message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.text = name
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.clearButtonMode = .whileEditing
            field.accessibilityLabel = "Name"
            field.delegate = self.selectsStem
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Rename", style: .default) { [weak self, weak alert] _ in
            guard let self, let newName = alert?.textFields?.first?.text else { return }
            Task {
                do {
                    try await self.model.rename(to: newName)
                } catch {
                    self.showError("Can't Rename", error)
                }
            }
        })
        present(alert, animated: true)
    }

    private let selectsStem = SelectsStem()

    private func share(_ path: String) {
        guard let url = model.url(of: path) else { return }
        Task {
            await model.flush()
            let share = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            share.popoverPresentationController?.sourceView = moreButton
            present(share, animated: true)
        }
    }

    private func showError(_ title: String, _ error: Error) {
        let message = (error as? CocoaError)?.code == .fileWriteFileExists ? "A file with that name already exists." : error.localizedDescription
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}

/// Selects a file name without its extension when its field starts editing, ready to type over.
private final class SelectsStem: NSObject, UITextFieldDelegate {
    func textFieldDidBeginEditing(_ field: UITextField) {
        let stem = ((field.text ?? "") as NSString).deletingPathExtension
        // After the field's own caret placement.
        DispatchQueue.main.async {
            guard let end = field.position(from: field.beginningOfDocument, offset: (stem as NSString).length) else { return }
            field.selectedTextRange = field.textRange(from: field.beginningOfDocument, to: end)
        }
    }
}

private extension UIView {
    var containsFirstResponder: Bool {
        isFirstResponder || subviews.contains { $0.containsFirstResponder }
    }
}

/// The workspace in SwiftUI's root view.
struct WorkspaceView: UIViewControllerRepresentable {
    let model: FolderModel
    let voice: VoiceNotesModel

    func makeUIViewController(context: Context) -> WorkspaceViewController { WorkspaceViewController(model: model, voice: voice) }
    func updateUIViewController(_ controller: WorkspaceViewController, context: Context) {}
}
