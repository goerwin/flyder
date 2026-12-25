import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// The recording outside the app: Flyder's icon, the time, bars that move with the voice, and
/// the buttons to discard or save it, which turn into what came of it.
struct VoiceNoteLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: VoiceNoteActivity.self) { context in
            HStack(spacing: 12) {
                FlyderIcon(size: 52)
                Status(phase: context.state.phase, startedAt: context.attributes.startedAt)
                Spacer(minLength: 0)
                // Narrow iPhones have no room for the bars.
                ViewThatFits(in: .horizontal) {
                    Bars(phase: context.state.phase, height: 30)
                    Color.clear.frame(width: 0, height: 0)
                }
                Buttons(phase: context.state.phase, size: 52)
            }
            .padding(16)
            .foregroundStyle(.white)
            .background(.voiceNoteCard)
            .activityBackgroundTint(.night)
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let phase = context.state.phase
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading, priority: 1) {
                    HStack(spacing: 10) {
                        FlyderIcon(size: 46)
                        Status(phase: phase, startedAt: context.attributes.startedAt, isInIsland: true)
                        if phase.isDone {
                            Spacer(minLength: 0)
                            Badge(phase: phase, size: 46)
                        }
                    }
                    .frame(maxHeight: .infinity)
                    // What came of it needs more room than there is beside the camera.
                    .dynamicIsland(verticalPlacement: phase.isDone ? .belowIfTooWide : .default)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if !phase.isDone {
                        Buttons(phase: phase, size: 46).frame(maxHeight: .infinity)
                    }
                }
            } compactLeading: {
                FlyderIcon(size: 24)
            } compactTrailing: {
                switch phase {
                case .recording: Elapsed(since: context.attributes.startedAt).minimumScaleFactor(0.7).frame(width: 42).foregroundStyle(Color.lavender)
                case .saving: Image(systemName: "ellipsis").foregroundStyle(Color.lavender)
                case .done(let result): Image(systemName: result.symbol).foregroundStyle(result.color)
                }
            } minimal: {
                FlyderIcon(size: 24)
            }
            .keylineTint(.lavender)
        }
    }
}

private struct Status: View {
    let phase: VoiceNoteActivity.ContentState.Phase
    let startedAt: Date
    var isInIsland = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Voice Note").font(isInIsland ? .subheadline.weight(.semibold) : .headline).fixedSize()
                // The Dynamic Island has no other room for the bars.
                .opacity(isInIsland && phase.isRecording ? 0 : 1)
                .overlay(alignment: .leading) { if isInIsland { Bars(phase: phase, height: 18) } }
            Group {
                switch phase {
                case .recording: Elapsed(since: startedAt).frame(width: 64, alignment: .leading)
                case .saving: Text("Saving...")
                case .done(let result):
                    // The Dynamic Island would rather cut it than give it the free space.
                    if isInIsland { ResultText(result: result).frame(maxWidth: 210, alignment: .leading).fixedSize() } else { ResultText(result: result) }
                }
            }
            .font(.subheadline)
            .foregroundStyle(Color.whisper)
        }
    }
}

private struct Elapsed: View {
    let since: Date

    var body: some View {
        // Recordings stop by themselves after an hour.
        Text(timerInterval: since...since.addingTimeInterval(3660), countsDown: false).monospacedDigit().lineLimit(1)
    }
}

private struct Bars: View {
    let phase: VoiceNoteActivity.ContentState.Phase
    let height: Double

    var body: some View {
        if case .recording(let levels) = phase { Waveform(levels: levels, height: height).foregroundStyle(Color.lavender) }
    }
}

private struct Buttons: View {
    let phase: VoiceNoteActivity.ContentState.Phase
    let size: Double

    var body: some View {
        HStack(spacing: 12) {
            if phase.isRecording {
                Button(intent: DiscardVoiceNoteIntent()) { BadgeSymbol(name: "trash", color: .white, size: size) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Discard")
            }
            Badge(phase: phase, size: size)
        }
    }
}

/// The save button, then what came of the recording. One size, so nothing moves.
private struct Badge: View {
    let phase: VoiceNoteActivity.ContentState.Phase
    let size: Double

    var body: some View {
        switch phase {
        case .recording:
            Button(intent: SaveVoiceNoteIntent()) {
                SaveMark(size: size)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Save")
        case .saving: BadgeSymbol(name: "ellipsis", color: .white, size: size).accessibilityHidden(true)
        case .done(let result): BadgeSymbol(name: result.symbol, color: result.color, size: size).accessibilityHidden(true)
        }
    }
}

private struct BadgeSymbol: View {
    let name: String
    let color: Color
    let size: Double

    var body: some View {
        Image(systemName: name).font(.title3.weight(.semibold)).foregroundStyle(color)
            .frame(width: size, height: size).background(.white.opacity(0.14), in: Circle())
    }
}

private extension VoiceNoteActivity.ContentState.Phase {
    var isRecording: Bool { if case .recording = self { true } else { false } }
    var isDone: Bool { if case .done = self { true } else { false } }
}
