import AppKit
import PerchCore
import SwiftUI

// MARK: Dashboard

struct DashboardView: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                nowPlaying.card()
                nextEvent.card()
                weather.card()
            }
            HStack(spacing: 10) {
                launcher.card()
                toggles.card().frame(width: 216)
            }
            .frame(height: 58)
        }
        .refresh(every: 900, unless: model.isPreview) { await model.weather.refresh() }
    }

    private func title(_ text: LocalizedStringKey, _ symbol: String) -> some View {
        Label(text, systemImage: symbol).font(.caption).foregroundStyle(.secondary)
    }

    @ViewBuilder private var nowPlaying: some View {
        VStack(alignment: .leading, spacing: 8) {
            title("Now playing", "music.note")
            if let track = model.media.nowPlaying {
                HStack {
                    Artwork(url: track.artworkURL, cornerRadius: 6).frame(width: 40, height: 40)
                    VStack(alignment: .leading) {
                        Text(track.title).fontWeight(.semibold)
                        Text(track.artist).font(.caption).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    Button { model.media.send(.playPause) } label: {
                        Image(systemName: track.isPlaying ? "pause.fill" : "play.fill")
                            .frame(width: 24, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(track.isPlaying ? "Pause" : "Play")
                }
            } else {
                Text("Nothing playing").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var nextEvent: some View {
        VStack(alignment: .leading, spacing: 8) {
            title("Next up", "calendar")
            TimelineView(.periodic(from: .now, by: 30)) { context in
                if model.calendar.access != .granted {
                    Button("Connect Calendar") { model.modules.select(.calendar) }
                } else if let event = Agenda.upcoming(model.calendar.events, now: context.date, limit: 1).first {
                    VStack(alignment: .leading) {
                        Text(event.title).fontWeight(.semibold).lineLimit(1)
                        Text(Agenda.relativeLabel(for: event, now: context.date))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text("Nothing coming up").foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private var weather: some View {
        VStack(alignment: .leading, spacing: 8) {
            title(model.weather.place.map { "\($0.name)" } ?? "Weather", "location")
            if let report = model.weather.report {
                let condition = OpenMeteo.condition(for: report.code, isDay: report.isDay)
                HStack {
                    Image(systemName: condition.symbol).symbolRenderingMode(.multicolor).font(.title2)
                    VStack(alignment: .leading) {
                        Text(degrees(report.temperature)).fontWeight(.semibold)
                        Text(condition.text).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else {
                Button("Choose a city") { model.modules.select(.weather) }
            }
        }
    }

    private var launcher: some View {
        HStack(spacing: 8) {
            ForEach(model.launcher.apps, id: \.self) { app in
                Button { model.launcher.open(app) } label: {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .help(app.deletingPathExtension().lastPathComponent)
                .accessibilityLabel(app.deletingPathExtension().lastPathComponent)
                .contextMenu {
                    Button("Remove") { model.launcher.apps.removeAll { $0 == app } }
                }
            }
            if model.launcher.apps.count < LauncherStore.limit {
                Button { model.launcher.choose() } label: {
                    Label("Add apps", systemImage: "plus")
                        .labelStyle(.iconOnly)
                        .frame(width: 34, height: 34)
                        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .help("Add apps")
            }
            if model.launcher.apps.isEmpty { Text("Add your favorite apps").foregroundStyle(.secondary) }
        }
    }

    private var toggles: some View {
        HStack(spacing: 8) {
            toggle("cup.and.saucer.fill", "Keep Mac awake", isOn: model.toggles.keepsAwake) {
                model.toggles.toggleKeepAwake()
            }
            toggle("circle.lefthalf.filled", "Dark mode") { model.toggles.toggleDarkMode() }
            toggle("display", "Turn off display") { model.toggles.sleepDisplay() }
            toggle("eye", "Eye break") { EyeBreak.show() }
        }
    }

    private func toggle(
        _ symbol: String, _ label: LocalizedStringKey, isOn: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .foregroundStyle(isOn ? .black : .white)
                .background(.white.opacity(isOn ? 0.95 : 0.12), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: Day progress

struct DayView: View {
    let model: AppModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let start = Calendar.current.startOfDay(for: context.date)
            let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
            let events = model.calendar.events.filter { !$0.isAllDay && $0.end > start && $0.start < end }
            let fraction = context.date.timeIntervalSince(start) / end.timeIntervalSince(start)
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text(fraction, format: .percent.precision(.fractionLength(0)))
                        .font(.system(size: 34, weight: .semibold).monospacedDigit())
                    Text("of today is done").foregroundStyle(.secondary)
                    Spacer()
                    Text(summary(events.filter { $0.end > context.date }.count)).foregroundStyle(.secondary)
                }
                timeline(events, start: start, length: end.timeIntervalSince(start), now: fraction)
                HStack {
                    ForEach([0, 6, 12, 18, 24], id: \.self) { hour in
                        Text("\(hour)")
                        if hour < 24 { Spacer() }
                    }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func summary(_ left: Int) -> LocalizedStringKey {
        guard model.calendar.access == .granted else { return "Connect your calendar to see events here" }
        return left == 0 ? "No events left" : left == 1 ? "1 event left" : "\(left) events left"
    }

    private func timeline(_ events: [AgendaEvent], start: Date, length: TimeInterval, now: Double) -> some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.1))
            RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.14)).frame(width: width * now)
            ForEach(events) { event in
                let from = max(0, event.start.timeIntervalSince(start) / length)
                let to = min(1, event.end.timeIntervalSince(start) / length)
                RoundedRectangle(cornerRadius: 4)
                    .fill(.blue)
                    .frame(width: max(4, width * (to - from)), height: 26)
                    .offset(x: width * from, y: 9)
                    .help(event.title)
            }
            Rectangle().fill(.red).frame(width: 2).offset(x: width * now)
        }
        .frame(height: 44)
    }
}

// MARK: Tasks

struct TasksView: View {
    let tasks: TasksStore
    @State private var newTitle = ""

    var body: some View {
        switch tasks.access {
        case .notAsked:
            Placeholder(symbol: "checklist", text: "See and add your Reminders.", actionTitle: "Connect Reminders") {
                tasks.requestAccess()
            }
        case .denied:
            Placeholder(
                symbol: "lock", text: "\(AppInfo.name) needs access to Reminders.", actionTitle: "Open System Settings"
            ) { openPrivacySettings("Privacy_Reminders") }
        case .granted:
            VStack(spacing: 8) {
                TextField("Add a task", text: $newTitle)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        if tasks.add(newTitle) { newTitle = "" }
                    }
                if let message = tasks.message { Text(message).font(.caption).foregroundStyle(.red) }
                if tasks.items.isEmpty {
                    Placeholder(symbol: "checkmark.circle", text: "All done.")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 2) { ForEach(tasks.items) { row($0) } }
                    }
                }
            }
        }
    }

    private func row(_ item: TaskItem) -> some View {
        HStack {
            Button { tasks.complete(item) } label: {
                Image(systemName: "circle").frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Complete \(item.title)")
            Text(item.title).lineLimit(1)
            Spacer()
            if let due = item.due {
                Text(due, format: .dateTime.month().day())
                    .foregroundStyle(due < Calendar.current.startOfDay(for: Date()) ? Color.red : .secondary)
            }
        }
    }
}

// MARK: Notes

struct NotesView: View {
    @Bindable var notes: NotesStore

    var body: some View {
        if notes.notes.isEmpty {
            Placeholder(symbol: "note.text", text: "Jot something down.", actionTitle: "New Note") { notes.add() }
        } else {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) { ForEach(notes.notes) { row($0) } }
                    }
                    Button { notes.add() } label: { Label("New Note", systemImage: "plus") }.buttonStyle(.plain)
                }
                .frame(width: 170)
                TextEditor(text: $notes.selectedText)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    private func row(_ note: Note) -> some View {
        Button { notes.selectedID = note.id } label: {
            Text(note.title)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
                .background(
                    .white.opacity(note.id == notes.selectedID ? 0.18 : 0), in: RoundedRectangle(cornerRadius: 6)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { Button("Delete Note", role: .destructive) { notes.delete(note) } }
    }
}

// MARK: Focus timer

struct TimerView: View {
    @Bindable var store: TimerStore

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: 28) {
                ZStack {
                    Ring(value: store.timer.progress(at: context.date), color: store.timer.session == .work ? .orange : .green)
                    VStack(spacing: 2) {
                        Text(playbackTime(store.timer.remaining(at: context.date)))
                            .font(.system(size: 30, weight: .semibold).monospacedDigit())
                        Text(store.timer.session.title).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 148, height: 148)
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Button(store.timer.isRunning ? "Pause" : store.timer.hasStarted ? "Resume" : "Start") {
                            store.timer.toggle(at: Date())
                        }
                        Button("Skip") { store.timer.skip() }
                        Button("Reset") { store.timer.reset() }
                    }
                    .controlSize(.large)
                    Text("\(store.timer.completed) of \(FocusTimer.sessionsPerRound) focus sessions done")
                        .foregroundStyle(.secondary)
                    HStack(spacing: 18) {
                        Stepper("Focus \(store.timer.workMinutes) min", value: $store.timer.workMinutes, in: 5...90, step: 5)
                        Stepper(
                            "Break \(store.timer.shortBreakMinutes) min", value: $store.timer.shortBreakMinutes, in: 1...30
                        )
                    }
                    .disabled(store.timer.hasStarted)
                }
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
        }
    }
}

// MARK: Weather

func degrees(_ value: Double) -> String { "\(Int(value.rounded()))°" }

struct WeatherView: View {
    @Bindable var weather: WeatherStore
    let isPreview: Bool
    @State private var city = ""
    @State private var isChanging = false

    var body: some View {
        Group {
            if weather.place == nil || isChanging {
                chooser
            } else if let report = weather.report {
                forecast(report)
            } else {
                Placeholder(symbol: "cloud", text: weather.message.map { "\($0)" } ?? "Loading the forecast…")
            }
        }
        .refresh(every: 900, unless: isPreview) { await weather.refresh() }
    }

    private var chooser: some View {
        VStack(spacing: 10) {
            Image(systemName: "cloud.sun").font(.title2)
            HStack {
                TextField("City", text: $city).textFieldStyle(.roundedBorder).frame(width: 220).onSubmit(search)
                Button("Show Weather", action: search).disabled(city.isEmpty)
                if isChanging { Button("Cancel") { isChanging = false } }
            }
            Toggle("Use Fahrenheit", isOn: $weather.usesFahrenheit)
            Text(weather.message.map { "\($0)" } ?? "The forecast comes from open-meteo.com.").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func search() {
        Task {
            await weather.choose(city: city)
            if weather.message == nil {
                isChanging = false
                city = ""
            }
        }
    }

    private func forecast(_ report: WeatherReport) -> some View {
        let condition = OpenMeteo.condition(for: report.code, isDay: report.isDay)
        var hourFormat = Date.FormatStyle.dateTime.hour()
        hourFormat.timeZone = report.timeZone
        var dayFormat = Date.FormatStyle.dateTime.weekday(.abbreviated)
        dayFormat.timeZone = report.timeZone
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: condition.symbol).symbolRenderingMode(.multicolor).font(.system(size: 34))
                Text(degrees(report.temperature)).font(.system(size: 34, weight: .semibold))
                VStack(alignment: .leading) {
                    Text(condition.text).fontWeight(.semibold)
                    Text("Feels like \(degrees(report.feelsLike))").foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Button(weather.place?.name ?? "") { isChanging = true }.buttonStyle(.link)
                    Text("Humidity \(Int(report.humidity))%  Wind \(Int(report.wind)) \(weather.usesFahrenheit ? "mph" : "km/h")")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                ForEach(report.hours.prefix(9)) { hour in
                    column(hour.date.formatted(hourFormat), hour, degrees(hour.temperature))
                }
            }
            HStack {
                ForEach(report.days.prefix(6)) { day in
                    HStack(spacing: 4) {
                        Text(day.date.formatted(dayFormat)).foregroundStyle(.secondary)
                        Text("\(degrees(day.high)) / \(degrees(day.low))")
                    }
                    .font(.caption)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func column(_ title: String, _ hour: WeatherReport.Hour, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Image(systemName: OpenMeteo.condition(for: hour.code, isDay: hour.isDay).symbol)
                .symbolRenderingMode(.multicolor).frame(height: 18)
            Text(value).font(.callout)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: Health

struct HealthView: View {
    @Bindable var health: HealthStore
    let isPreview: Bool
    @State private var breathingSince: Date?

    var body: some View {
        if let breathingSince {
            BreathingView(start: breathingSince) { finished in
                if finished { health.log.addMindful(minutes: 1) }
                self.breathingSince = nil
            }
        } else {
            HStack(spacing: 14) {
                goal("Breaks", health.log.breaks, HealthLog.breakGoal, .orange) {
                    Button("Take a Break") { health.tookBreak() }
                }
                goal("Water", health.log.water, HealthLog.waterGoal, .cyan) {
                    HStack {
                        Button("−") { health.log.addWater(-1) }.accessibilityLabel("Remove a glass")
                        Button("+") { health.log.addWater(1) }.accessibilityLabel("Add a glass")
                    }
                }
                goal("Mindful minutes", health.log.mindfulMinutes, HealthLog.mindfulGoal, .mint) {
                    Button("Breathe") { breathingSince = Date() }
                }
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Remind me to move every hour", isOn: $health.remindsToMove)
                    Toggle("Rest my eyes every 20 minutes", isOn: $health.remindsToRestEyes)
                    Divider()
                    phone
                }
                .font(.callout)
                .frame(width: 180)
            }
            .frame(maxHeight: .infinity)
            .refresh(every: 60, unless: isPreview) { await health.refreshPhone() }
        }
    }

    @ViewBuilder private var phone: some View {
        if let entries = health.phone?.entries, !entries.isEmpty {
            ForEach(entries) { entry in
                HStack {
                    Text(entry.name).foregroundStyle(.secondary)
                    Spacer()
                    Text(entry.value).fontWeight(.semibold)
                }
                .font(.caption)
                .lineLimit(1)
            }
        } else {
            Button("Connect iPhone Health") { health.choosePhoneFile() }
        }
    }

    private func goal(
        _ title: LocalizedStringKey, _ value: Int, _ goal: Int, _ color: Color, @ViewBuilder action: () -> some View
    ) -> some View {
        VStack(spacing: 10) {
            ZStack {
                Ring(value: Double(value) / Double(goal), color: color)
                Text("\(value)/\(goal)").font(.headline.monospacedDigit())
            }
            .frame(width: 76, height: 76)
            Text(title).font(.callout)
            action()
        }
        .frame(maxWidth: .infinity)
    }
}

/// One minute of slow breathing: four seconds in, four out.
private struct BreathingView: View {
    let start: Date
    let onEnd: (_ finished: Bool) -> Void

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
            let elapsed = context.date.timeIntervalSince(start)
            let phase = (1 - cos(elapsed / 8 * 2 * .pi)) / 2
            HStack(spacing: 40) {
                Circle().fill(.mint.opacity(0.7)).frame(width: 60 + 80 * phase).frame(width: 150, height: 150)
                VStack(alignment: .leading, spacing: 10) {
                    Text(elapsed.truncatingRemainder(dividingBy: 8) < 4 ? "Breathe in" : "Breathe out").font(.title2)
                    Text("\(max(0, 60 - Int(elapsed))) seconds left").foregroundStyle(.secondary)
                    Button("Stop") { onEnd(false) }
                }
                .frame(width: 180, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task {
            try? await Task.sleep(for: .seconds(60))
            if !Task.isCancelled { onEnd(true) }
        }
    }
}

// MARK: Screen time

struct ScreenTimeView: View {
    let usage: UsageStore

    var body: some View {
        if !usage.isEnabled {
            Placeholder(
                symbol: "hourglass", text: "See how long you use each app. This stays on your Mac.",
                actionTitle: "Start Tracking"
            ) { usage.isEnabled = true }
        } else {
            let top = usage.log.top(5)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(durationText(usage.log.total)).font(.title2.weight(.semibold))
                    Text("today, \(usage.log.switches) app switches").foregroundStyle(.secondary)
                    Spacer()
                    Button("Stop Tracking") { usage.isEnabled = false }
                }
                ForEach(top, id: \.app) { entry in
                    HStack {
                        Text(entry.app).lineLimit(1).frame(width: 150, alignment: .leading)
                        ProgressBar(value: entry.seconds / max(1, top.first?.seconds ?? 1), color: .blue, label: "\(entry.app)")
                        Text(durationText(entry.seconds)).foregroundStyle(.secondary).frame(width: 110, alignment: .trailing)
                    }
                }
                Spacer(minLength: 0)
            }
            .onAppear { usage.flush() }
        }
    }
}
