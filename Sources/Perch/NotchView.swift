import PerchCore
import SwiftUI

struct NotchView: View {
    let model: AppModel

    var body: some View {
        let geometry = model.geometry
        let size = model.isOpen ? geometry.openSize : geometry.closedSize(showsStrip: model.showsStrip)
        let radius: CGFloat = model.isOpen ? 24 : 9
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius)

        ZStack(alignment: .top) {
            shape.fill(.black)
            if model.isOpen {
                OpenNotch(model: model)
                    .transition(.opacity)
            } else if model.showsStrip, let track = model.media.nowPlaying {
                LiveStrip(track: track, wingWidth: geometry.stripWingWidth)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .animation(.spring(duration: 0.3), value: model.showsStrip)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }
}

/// What is playing, shown on both sides of the closed notch.
private struct LiveStrip: View {
    let track: NowPlaying
    let wingWidth: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            Artwork(url: track.artworkURL, cornerRadius: 4)
                .frame(width: 20, height: 20)
                .frame(width: wingWidth)
            Spacer(minLength: 0)
            // The animation dims parts of the icon, so a still copy behind it keeps it readable.
            ZStack {
                Image(systemName: "waveform").foregroundStyle(.white.opacity(0.6))
                Image(systemName: "waveform")
                    .symbolEffect(.variableColor.iterative)
                    .foregroundStyle(.white)
            }
            .frame(width: wingWidth)
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playing \(track.title) by \(track.artist)")
    }
}

private struct OpenNotch: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: model.geometry.notchSize.height)
            Group {
                switch model.modules.current {
                case .media: MediaView(media: model.media)
                case .calendar: CalendarView(calendar: model.calendar)
                case .shelf: ShelfView(shelf: model.shelf)
                case nil: Placeholder(symbol: "square.dashed", text: "All modules are off. Turn some on in Settings.")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(16)
        }
    }

    /// The buttons keep clear of the middle, where a physical notch would hide them.
    private var header: some View {
        HStack(spacing: 4) {
            ForEach(model.modules.visible) { module in
                let isCurrent = module == model.modules.current
                Button { model.modules.select(module) } label: {
                    Image(systemName: module.symbolName)
                        .frame(width: 32, height: 22)
                        .background(.white.opacity(isCurrent ? 0.18 : 0), in: Capsule())
                        .contentShape(Capsule())
                }
                .foregroundStyle(.white.opacity(isCurrent ? 1 : 0.6))
                .help(module.title)
                .accessibilityLabel(module.title)
                .accessibilityAddTraits(isCurrent ? .isSelected : [])
            }
            Spacer(minLength: model.geometry.notchSize.width)
            Button { model.openSettings() } label: {
                Image(systemName: "gearshape")
                    .frame(width: 32, height: 22)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(.white.opacity(0.6))
            .help("Settings")
            .accessibilityLabel("Settings")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
    }
}

/// Centered message for a module with nothing to show, with an optional button.
struct Placeholder: View {
    let symbol: String
    let text: String
    var actionTitle: String?
    var action: () -> Void = {}

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.title2)
            Text(text).multilineTextAlignment(.center)
            if let actionTitle {
                Button(actionTitle, action: action)
            }
        }
        .foregroundStyle(.white.opacity(0.7))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
