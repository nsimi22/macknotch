import AppKit
import PerchCore
import SwiftUI

func openPrivacySettings(_ pane: String) {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
        NSWorkspace.shared.open(url)
    }
}

// MARK: Media

struct Artwork: View {
    let url: URL?
    let cornerRadius: CGFloat

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            ZStack {
                Color.white.opacity(0.12)
                Image(systemName: "music.note").foregroundStyle(.white.opacity(0.6))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .accessibilityHidden(true)
    }
}

/// The system progress bar turns grey in windows that are not active, and the notch never is.
private struct ProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(.white.opacity(0.2))
            Capsule().fill(.white).frame(width: proxy.size.width * value)
        }
        .frame(height: 5)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue(value.formatted(.percent.precision(.fractionLength(0))))
    }
}

struct MediaView: View {
    let media: MediaController

    var body: some View {
        if let track = media.nowPlaying {
            HStack(spacing: 18) {
                Artwork(url: track.artworkURL, cornerRadius: 12)
                    .frame(width: 146, height: 146)
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.title).font(.title2.weight(.semibold)).foregroundStyle(.white)
                        Text(track.subtitle).foregroundStyle(.white.opacity(0.7))
                    }
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        progress(of: track, at: context.date)
                    }
                    controls(isPlaying: track.isPlaying)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if media.isPermissionDenied {
            Placeholder(
                symbol: "lock", text: "\(AppInfo.name) needs permission to control your music app.",
                actionTitle: "Open System Settings"
            ) { openPrivacySettings("Privacy_Automation") }
        } else {
            Placeholder(symbol: "music.note", text: "Play something in Spotify or Music.")
        }
    }

    private func progress(of track: NowPlaying, at date: Date) -> some View {
        VStack(spacing: 5) {
            ProgressBar(value: track.progress(at: date))
            HStack {
                Text(playbackTime(track.position(at: date)))
                Spacer()
                Text(playbackTime(track.duration))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white.opacity(0.6))
        }
    }

    private func controls(isPlaying: Bool) -> some View {
        HStack(spacing: 28) {
            button("backward.fill", "Previous", .previous)
            button(isPlaying ? "pause.fill" : "play.fill", isPlaying ? "Pause" : "Play", .playPause)
                .font(.title2)
            button("forward.fill", "Next", .next)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
    }

    private func button(_ symbol: String, _ label: String, _ command: MediaPlayer.Command) -> some View {
        Button { media.send(command) } label: {
            Image(systemName: symbol)
                .frame(width: 32, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// MARK: Calendar

struct CalendarView: View {
    let calendar: CalendarStore

    var body: some View {
        switch calendar.access {
        case .notAsked:
            Placeholder(
                symbol: "calendar", text: "See what is next on your calendar.", actionTitle: "Connect Calendar"
            ) { calendar.requestAccess() }
        case .denied:
            Placeholder(
                symbol: "lock", text: "\(AppInfo.name) needs full access to your calendar.",
                actionTitle: "Open System Settings"
            ) { openPrivacySettings("Privacy_Calendars") }
        case .granted:
            TimelineView(.periodic(from: .now, by: 20)) { context in
                agenda(at: context.date)
            }
        }
    }

    @ViewBuilder
    private func agenda(at now: Date) -> some View {
        let upcoming = Agenda.upcoming(calendar.events, now: now, limit: 4)
        if upcoming.isEmpty {
            Placeholder(symbol: "checkmark.circle", text: "Nothing else today or tomorrow.")
        } else {
            VStack(spacing: 8) {
                ForEach(upcoming) { event in row(event, now: now) }
                Spacer(minLength: 0)
            }
        }
    }

    private func row(_ event: AgendaEvent, now: Date) -> some View {
        HStack {
            Text(event.isAllDay ? "All day" : event.start.formatted(date: .omitted, time: .shortened))
                .foregroundStyle(.white.opacity(0.6))
                .frame(width: 76, alignment: .leading)
            Text(event.title).foregroundStyle(.white).lineLimit(1)
            Spacer()
            Text(Agenda.relativeLabel(for: event, now: now)).foregroundStyle(.white.opacity(0.7))
        }
        .frame(height: 28)
    }
}

// MARK: Shelf

struct ShelfView: View {
    let shelf: ShelfStore

    var body: some View {
        if shelf.list.files.isEmpty {
            Placeholder(symbol: "tray.and.arrow.down", text: "Drag files here to keep them handy.")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(shelf.list.files, id: \.self) { file in item(file) }
                    }
                }
                HStack {
                    Button("AirDrop") { shelf.airDrop() }
                    Button("Clear") { shelf.removeAll() }
                        .help("Empties the shelf. Your files stay where they are.")
                }
            }
        }
    }

    private func item(_ file: URL) -> some View {
        VStack(spacing: 4) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: file.path))
                .resizable()
                .frame(width: 56, height: 56)
            Text(file.lastPathComponent)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
        }
        .frame(width: 92, height: 104, alignment: .top)
        .contentShape(Rectangle())
        .help(file.path)
        .onDrag { NSItemProvider(object: file as NSURL) }
        .contextMenu {
            Button("Show in Finder") { shelf.revealInFinder(file) }
            Button("Remove from Shelf") { shelf.remove(file) }
        }
    }
}
