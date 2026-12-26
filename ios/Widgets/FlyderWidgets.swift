import AppIntents
import SwiftUI
import WidgetKit

@main
struct FlyderWidgets: WidgetBundle {
    var body: some Widget {
        VoiceNoteControl()
        VoiceNoteLiveActivity()
    }
}

struct VoiceNoteControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.goerwin.flyder.voice-note") {
            ControlWidgetButton(action: ToggleVoiceNoteIntent()) {
                Label("Voice Note", image: "VoiceNote")
            }
        }
        .displayName("Voice Note")
        .description("Starts or stops a voice note in Flyder.")
    }
}
