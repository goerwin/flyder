import AppKit

@main
@MainActor
enum FlyderApp {
    static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        // `make docs`: prints docs/COMMANDS.md and exits, without opening anything.
        if CommandLine.arguments.contains("--print-commands") {
            let menu = MainMenu.make(delegate: delegate)
            print(CommandsDoc.markdown(MenuCommands.all(in: menu)), terminator: "")
            return
        }
        app.delegate = delegate
        app.run()
    }
}
