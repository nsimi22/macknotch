import PerchCore
import SwiftUI

struct NotchView: View {
    let model: AppModel
    let state: NotchState

    var body: some View {
        let geometry = state.geometry
        let activity = model.activity
        let size = state.isOpen ? geometry.openSize : geometry.closedSize(showsStrip: activity != nil)
        let radius: CGFloat = state.isOpen ? 24 : 9
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius)

        ZStack(alignment: .top) {
            shape.fill(.black)
            if state.isOpen {
                OpenNotch(model: model, state: state)
                    .transition(.opacity)
            } else if let activity {
                LiveStrip(activity: activity, now: model.now, wingWidth: geometry.stripWingWidth)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .animation(.spring(duration: 0.3), value: activity == nil)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }
}

/// The current live activity, shown on both sides of the closed notch.
private struct LiveStrip: View {
    let activity: LiveActivity
    let now: Date
    let wingWidth: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            leading.frame(width: wingWidth)
            Spacer(minLength: 0)
            trailing.frame(width: wingWidth)
        }
        .font(.system(size: 12, weight: .medium).monospacedDigit())
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    @ViewBuilder private var leading: some View {
        switch activity {
        case .approval: Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
        case .notice(let symbol, _): Image(systemName: symbol)
        case .timer(let timer): Image(systemName: timer.session == .work ? "timer" : "cup.and.saucer.fill")
        case .event: Image(systemName: "calendar")
        case .media(let track): Artwork(url: track.artworkURL, cornerRadius: 4).frame(width: 20, height: 20)
        }
    }

    @ViewBuilder private var trailing: some View {
        switch activity {
        case .approval: Text("Allow?")
        case .notice(_, let text): Text(text)
        case .timer(let timer): Text(playbackTime(timer.remaining(at: now)))
        case .event(let event): Text("\(max(1, Int((event.start.timeIntervalSince(now) / 60).rounded(.up)))) min")
        case .media:
            // The animation dims parts of the icon, so a still copy behind it keeps it readable.
            ZStack {
                Image(systemName: "waveform").foregroundStyle(.white.opacity(0.6))
                Image(systemName: "waveform").symbolEffect(.variableColor.iterative)
            }
        }
    }

    private var label: LocalizedStringKey {
        switch activity {
        case .approval(let project): "Claude Code waits for your answer in \(project)"
        case .notice(_, let text): "\(text)"
        case .timer(let timer): "\(timer.session.title), \(durationText(timer.remaining(at: now))) left"
        case .event(let event): "\(event.title), \(Agenda.relativeLabel(for: event, now: now))"
        case .media(let track): "Playing \(track.title) by \(track.artist)"
        }
    }
}

private struct OpenNotch: View {
    let model: AppModel
    let state: NotchState

    var body: some View {
        VStack(spacing: 0) {
            if let overlay = state.overlay {
                Color.clear.frame(height: state.geometry.notchSize.height)
                TileOverlay(overlay: overlay)
            } else {
                header.frame(height: state.geometry.notchSize.height)
                dock.padding(.top, 4)
                Group {
                    if let module = model.modules.current {
                        ModuleContent(module: module, model: model)
                    } else {
                        Placeholder(symbol: "square.dashed", text: "All modules are off. Turn some on in Settings.")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 14)
            }
        }
    }

    /// Keeps clear of the middle, where a physical notch would hide it.
    private var header: some View {
        HStack(spacing: 2) {
            Text(model.modules.current?.title ?? AppInfo.name)
                .font(.headline)
                .foregroundStyle(.white)
            Spacer(minLength: state.geometry.notchSize.width)
            if let module = model.modules.current {
                button("macwindow", "Open in a window") {
                    model.openWindow(module)
                }
            }
            button(state.isPinned ? "pin.fill" : "pin", state.isPinned ? "Unpin" : "Keep open") {
                state.isPinned.toggle()
            }
            button("gearshape", "Settings") { model.openSettings() }
        }
        .padding(.leading, 18)
        .padding(.trailing, 12)
    }

    private func button(_ symbol: String, _ label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 28, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(0.7))
        .help(label)
        .accessibilityLabel(label)
    }

    private var dock: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(model.modules.visible) { module in
                    let isCurrent = module == model.modules.current
                    Button { model.modules.select(module) } label: {
                        Image(systemName: module.symbolName)
                            .frame(width: 32, height: 26)
                            .background(.white.opacity(isCurrent ? 0.2 : 0), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(isCurrent ? 1 : 0.6))
                    .help(module.title)
                    .accessibilityLabel(module.title)
                    .accessibilityAddTraits(isCurrent ? .isSelected : [])
                }
            }
            .padding(.horizontal, 14)
        }
        .frame(height: 26)
    }
}

/// Targets for a dragged file or window. `NotchState.tiles` uses the same padding and spacing.
private struct TileOverlay: View {
    let overlay: NotchState.Overlay

    var body: some View {
        HStack(spacing: 10) {
            switch overlay {
            case .drop(let hovered):
                ForEach(DropAction.allCases) { action in
                    tile(action.title, isHovered: action == hovered) {
                        Image(systemName: action.symbolName)
                            .symbolRenderingMode(.monochrome)
                            .font(.title)
                            .foregroundStyle(action == hovered ? Color.black : .white)
                    }
                }
            case .snap(let hovered):
                ForEach(SnapLayout.allCases) { layout in
                    tile(layout.title, isHovered: layout == hovered) { LayoutIcon(layout: layout) }
                }
            }
        }
        .padding(NotchState.tilePadding)
    }

    private func tile(_ title: String, isHovered: Bool, @ViewBuilder icon: () -> some View) -> some View {
        VStack(spacing: 10) {
            icon()
            Text(title).font(.caption).multilineTextAlignment(.center).lineLimit(2)
        }
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(isHovered ? .black : .white)
        .background(.white.opacity(isHovered ? 0.95 : 0.1), in: RoundedRectangle(cornerRadius: 14))
        .animation(.easeOut(duration: 0.12), value: isHovered)
    }
}

/// A small screen with the part that would be filled.
private struct LayoutIcon: View {
    let layout: SnapLayout

    var body: some View {
        GeometryReader { proxy in
            let unit = layout.unitRect
            RoundedRectangle(cornerRadius: 4).strokeBorder(lineWidth: 1.5).opacity(0.6)
            RoundedRectangle(cornerRadius: 2)
                .frame(width: proxy.size.width * unit.width - 4, height: proxy.size.height * unit.height - 4)
                .offset(x: proxy.size.width * unit.minX + 2, y: proxy.size.height * unit.minY + 2)
        }
        .frame(width: 42, height: 28)
        .accessibilityHidden(true)
    }
}
