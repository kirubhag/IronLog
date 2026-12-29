import Charts
import SwiftData
import SwiftUI

/// Named `ProgressScreen` so it doesn't shadow SwiftUI's own `ProgressView`.
struct ProgressScreen: View {
    private enum Section: String { case calendar, charts }

    @EnvironmentObject private var theme: ThemeManager
    @AppStorage("progressSection") private var section: Section = .calendar

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "Progress", subtitle: "Attendance calendar, 1RM & history") { EmptyView() }
            Picker("Section", selection: $section) {
                Text("Calendar").tag(Section.calendar)
                Text("Charts").tag(Section.charts)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            ScrollView {
                Group {
                    switch section {
                    case .calendar: AttendanceCalendar()
                    case .charts: ProgressCharts()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .background(theme.bg.ignoresSafeArea())
    }
}

// MARK: - Calendar

private struct SelectedDay: Identifiable {
    let id: String
}

private struct AttendanceCalendar: View {
    @EnvironmentObject private var theme: ThemeManager
    @Query(sort: \AttendanceEntry.dateKey, order: .reverse) private var entries: [AttendanceEntry]
    @State private var month = Date.now
    @State private var selected: SelectedDay?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
    private var calendar: Calendar { DateKey.calendar }

    private var monthStart: Date { calendar.dateInterval(of: .month, for: month)?.start ?? month }
    private var monthEntries: [AttendanceEntry] {
        let prefix = String(DateKey.string(from: monthStart).prefix(8))
        return entries.filter { $0.dateKey.hasPrefix(prefix) }
    }

    /// `nil` pads the first row so the grid starts on Monday.
    private var cells: [Date?] {
        let offset = (calendar.component(.weekday, from: monthStart) + 5) % 7
        let count = calendar.range(of: .day, in: .month, for: monthStart)?.count ?? 0
        return Array(repeating: nil, count: offset)
            + (0..<count).map { calendar.date(byAdding: .day, value: $0, to: monthStart) }
    }

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 12) {
                monthHeader
                grid
                Divider().overlay(theme.border)
                legend
            }
            .card()
            summary
            recentDays
        }
        .sheet(item: $selected) { AttendanceSheet(dateKey: $0.id) }
    }

    private var monthHeader: some View {
        HStack {
            navButton("chevron.left", label: "Previous month", delta: -1)
            Spacer()
            VStack(spacing: 2) {
                Text(monthStart, format: .dateTime.month(.wide).year())
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(theme.text)
                Text("Tap any day to mark attendance")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondary)
            }
            Spacer()
            navButton("chevron.right", label: "Next month", delta: 1)
        }
    }

    private func navButton(_ symbol: String, label: String, delta: Int) -> some View {
        Button { month = calendar.date(byAdding: .month, value: delta, to: monthStart) ?? month } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(theme.text)
                .frame(width: 36, height: 36)
                .background(theme.elevated, in: RoundedRectangle(cornerRadius: 11))
        }
        .accessibilityLabel(label)
    }

    private var grid: some View {
        let byKey = Dictionary(monthEntries.map { ($0.dateKey, $0) }, uniquingKeysWith: { first, _ in first })
        let todayKey = DateKey.string(from: .now)
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, day in
                Text(day)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.secondary)
            }
            ForEach(Array(cells.enumerated()), id: \.offset) { _, date in
                if let date {
                    let key = DateKey.string(from: date)
                    dayCell(date, key: key, status: byKey[key]?.status, isToday: key == todayKey)
                } else {
                    Color.clear.frame(height: 42)
                }
            }
        }
    }

    private func dayCell(_ date: Date, key: String, status: AttendanceStatus?, isToday: Bool) -> some View {
        let color = status.map { Color(hex: $0.colorHex) }
        return Button { selected = SelectedDay(id: key) } label: {
            VStack(spacing: 4) {
                Text("\(calendar.component(.day, from: date))")
                    .font(.system(size: 13, weight: isToday ? .heavy : .semibold))
                    .foregroundStyle(theme.text)
                Circle().fill(color ?? .clear).frame(width: 6, height: 6)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background(color?.opacity(0.16) ?? theme.elevated.opacity(0.7), in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(isToday ? theme.accent2 : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(date.formatted(date: .long, time: .omitted)), \(status?.label ?? "not marked")")
    }

    private var legend: some View {
        HStack(spacing: 10) {
            ForEach(AttendanceStatus.allCases) { status in
                HStack(spacing: 4) {
                    Circle().fill(Color(hex: status.colorHex)).frame(width: 6, height: 6)
                    Text(status.shortLabel).font(.system(size: 11)).foregroundStyle(theme.secondary)
                }
            }
        }
    }

    private var summary: some View {
        HStack(spacing: 6) {
            pill("Workouts", count(.workout), AttendanceStatus.workout.colorHex)
            pill("Leave", count(.rest), AttendanceStatus.rest.colorHex)
            pill("Skipped", count(.skipped), AttendanceStatus.skipped.colorHex)
            pill("Slept", count(.slept), AttendanceStatus.slept.colorHex)
            pill("Streak", "\(Streak.weeks(in: entries))w", "#FF9F0A")
        }
    }

    private func count(_ status: AttendanceStatus) -> String {
        "\(monthEntries.filter { $0.status == status }.count)"
    }

    private func pill(_ label: String, _ value: String, _ hex: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(size: 17, weight: .heavy)).foregroundStyle(Color(hex: hex))
            Text(label).font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.secondary)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .card(padding: 8)
    }

    @ViewBuilder private var recentDays: some View {
        if !monthEntries.isEmpty {
            VStack(spacing: 8) {
                SectionLabel("Recent Days")
                ForEach(monthEntries.prefix(4)) { entry in
                    Button { selected = SelectedDay(id: entry.dateKey) } label: {
                        HStack(spacing: 12) {
                            StatusIcon(status: entry.status)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.status.label)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(theme.text)
                                Text(entry.note.isEmpty ? "No note added" : entry.note)
                                    .font(.system(size: 12))
                                    .foregroundStyle(theme.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if let date = DateKey.date(from: entry.dateKey) {
                                Text(date, format: .dateTime.month(.abbreviated).day())
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(theme.secondary)
                            }
                        }
                        .card(padding: 11)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct StatusIcon: View {
    let status: AttendanceStatus

    var body: some View {
        let color = Color(hex: status.colorHex)
        Image(systemName: status.symbol)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 34, height: 34)
            .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct AttendanceSheet: View {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var toast: ToastCenter
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var matches: [AttendanceEntry]
    @Query private var sessions: [WorkoutSession]
    @State private var editing: WorkoutSession?
    @State private var viewing: WorkoutSession?

    let dateKey: String
    @State private var status: AttendanceStatus = .workout
    @State private var note = ""

    init(dateKey: String) {
        self.dateKey = dateKey
        _matches = Query(filter: #Predicate<AttendanceEntry> { $0.dateKey == dateKey })
        let start = DateKey.date(from: dateKey) ?? .distantPast
        let end = DateKey.calendar.date(byAdding: .day, value: 1, to: start) ?? start
        _sessions = Query(filter: #Predicate<WorkoutSession> { $0.date >= start && $0.date < end },
                          sort: \.date)
    }

    private var entry: AttendanceEntry? { matches.first }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Mark Attendance")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(theme.text)
                    if let date = DateKey.date(from: dateKey) {
                        Text(date, format: .dateTime.weekday(.wide).month(.abbreviated).day().year())
                            .font(.system(size: 13))
                            .foregroundStyle(theme.secondary)
                    }
                }
                ForEach(sessions) { sessionCard($0) }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(AttendanceStatus.allCases) { option in statusButton(option) }
                }
                SectionLabel("Quick Note (Optional)")
                TextField("e.g., Overslept after late shift", text: $note).fieldStyle()

                HStack(spacing: 10) {
                    if entry != nil {
                        Button("Clear", action: clear)
                            .buttonStyle(PillButtonStyle(foreground: .danger, background: .danger.opacity(0.14)))
                    }
                    Button("Save Attendance", action: save).buttonStyle(PrimaryButtonStyle())
                }
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(theme.card.ignoresSafeArea())
        .presentationDetents([.height(480), .large])
        .presentationDragIndicator(.visible)
        .sheet(item: $editing) { LogSetsSheet(session: $0) }
        .sheet(item: $viewing) { WorkoutSummarySheet(session: $0) }
        .onAppear {
            guard let entry else { return }
            status = entry.status
            note = entry.note
        }
    }

    private func sessionCard(_ session: WorkoutSession) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(session.title).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.accent)
                Spacer()
                Text(session.durationText)
            }
            if session.healthKitID != nil || !session.kind.isStrength {
                let source = session.dataSource?.label ?? (session.healthKitID != nil ? "From Apple Health" : nil)
                Text([source, session.distanceText(theme.unit), session.paceText(theme.unit), session.caloriesText]
                    .compactMap { $0 }.joined(separator: " · "))
            }
            if session.totalSets > 0 {
                Text("\(session.totalSets) sets · \(theme.unit.volumeLabel(session.totalVolume)) volume logged")
            }
            if !session.kind.isStrength {
                Button("View Details") { viewing = session }
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(theme.accent)
                    .padding(.top, 4)
            } else if session.healthKitID != nil {
                Button(session.totalSets == 0 ? "Add Sets" : "Edit Sets") { editing = session }
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(theme.accent)
                    .padding(.top, 4)
            }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(theme.secondary)
        .padding(12)
        .background(theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }

    private func statusButton(_ option: AttendanceStatus) -> some View {
        let active = option == status
        let color = Color(hex: option.colorHex)
        return Button { status = option } label: {
            HStack(spacing: 8) {
                Image(systemName: option.symbol).foregroundStyle(color).frame(width: 22)
                Text(option.label).foregroundStyle(theme.text)
                Spacer(minLength: 0)
            }
            .font(.system(size: 14, weight: .semibold))
            .padding(12)
            .background(active ? color.opacity(0.16) : theme.elevated, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(active ? color : theme.border))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func save() {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if let entry {
            entry.status = status
            entry.note = trimmed
        } else {
            context.insert(AttendanceEntry(dateKey: dateKey, status: status, note: trimmed))
        }
        commit("Marked as \(status.label)")
    }

    private func clear() {
        if let entry { context.delete(entry) }
        commit("Attendance cleared")
    }

    private func commit(_ message: String) {
        do {
            try context.save()
            toast.show(message)
        } catch {
            context.rollback()
            toast.show("Couldn't save attendance. Try again.")
        }
        dismiss()
    }
}

// MARK: - Charts

private struct ProgressCharts: View {
    private enum Metric: String { case oneRepMax, volume }

    private struct Point: Identifiable {
        let id: UUID
        let date: Date
        let value: Double
    }

    @EnvironmentObject private var theme: ThemeManager
    @Query(sort: \WorkoutSession.date, order: .reverse) private var sessions: [WorkoutSession]
    @State private var exercise = "Barbell Bench Press"
    @State private var metric: Metric = .oneRepMax
    @State private var editing: WorkoutSession?
    @State private var viewing: WorkoutSession?
    @State private var categoryFilter = "All"

    private var filtered: [WorkoutSession] {
        categoryFilter == "All" ? sessions : sessions.filter { $0.kind.category.name == categoryFilter }
    }

    private var exerciseNames: [String] {
        Set(sessions.flatMap { $0.exercises.map(\.name) }).sorted()
    }

    private func points(for name: String) -> [Point] {
        sessions.reversed().compactMap { session in
            let logs = session.exercises.filter { $0.name == name }
            guard !logs.isEmpty else { return nil }
            let value = metric == .oneRepMax
                ? logs.flatMap(\.sets).map(\.estimatedOneRepMax).max() ?? 0
                : logs.reduce(0) { $0 + $1.volume }
            return Point(id: session.id, date: session.date, value: theme.unit.fromKg(value))
        }
    }

    var body: some View {
        let names = exerciseNames
        VStack(spacing: 16) {
            if names.isEmpty {
                Text("Finish a workout with sets to see your charts here.")
                    .font(.system(size: 14))
                    .foregroundStyle(theme.secondary)
                    .frame(maxWidth: .infinity)
                    .card(padding: 28)
            } else {
                let name = names.contains(exercise) ? exercise : names[0]
                chartCard(name: name, names: names, points: points(for: name))
            }
            if !sessions.isEmpty {
                FilterChips(options: ["All"] + WorkoutCategory.allCases.map(\.name), selection: $categoryFilter)
                weeklyTime
                history
            }
        }
        .sheet(item: $editing) { LogSetsSheet(session: $0) }
        .sheet(item: $viewing) { WorkoutSummarySheet(session: $0) }
    }

    /// Covers every workout, including imported ones without sets.
    private var weeklyTime: some View {
        let calendar = DateKey.calendar
        let week = calendar.dateInterval(of: .weekOfYear, for: .now) ?? DateInterval(start: .now, duration: 0)
        let start = calendar.date(byAdding: .weekOfYear, value: -11, to: week.start) ?? week.start
        return VStack(alignment: .leading, spacing: 10) {
            Text("Workout Minutes per Week")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(theme.secondary)
            Chart(filtered.filter { $0.date >= start && $0.date < week.end }) { session in
                BarMark(x: .value("Week", session.date, unit: .weekOfYear),
                        y: .value("Minutes", Double(session.durationSeconds) / 60))
                    .foregroundStyle(by: .value("Category", session.kind.category.name))
            }
            .chartForegroundStyleScale(
                domain: WorkoutCategory.allCases.map(\.name),
                range: WorkoutCategory.allCases.map(\.color)
            )
            .chartLegend(.hidden)
            .chartXScale(domain: start...week.end)
            .frame(height: 140)
            .environment(\.calendar, calendar)
        }
        .card()
    }

    private func chartCard(name: String, names: [String], points: [Point]) -> some View {
        let color = metric == .oneRepMax ? theme.accent : theme.accent2
        let values = points.map(\.value)
        let low = values.min() ?? 0, high = values.max() ?? 1
        let pad = max((high - low) * 0.2, high * 0.02, 1)
        let floor = max(0, low - pad)

        return VStack(spacing: 12) {
            HStack {
                Menu {
                    Picker("Exercise", selection: $exercise) {
                        ForEach(names, id: \.self) { Text($0).tag($0) }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(name).lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 10))
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.text)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(theme.elevated, in: RoundedRectangle(cornerRadius: 10))
                }
                Spacer()
                Picker("Metric", selection: $metric) {
                    Text("1RM").tag(Metric.oneRepMax)
                    Text("Vol").tag(Metric.volume)
                }
                .pickerStyle(.segmented)
                .frame(width: 110)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(metric == .oneRepMax ? "Current Est. 1RM" : "Session Volume")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.secondary)
                Spacer()
                Text("\((values.last ?? 0).formatted(.number.precision(.fractionLength(0...1)))) \(theme.unit.rawValue)")
                    .font(.system(size: 20, weight: .heavy))
                    .foregroundStyle(theme.text)
            }
            Chart(points) { point in
                AreaMark(x: .value("Date", point.date), yStart: .value("Floor", floor), yEnd: .value("Value", point.value))
                    .foregroundStyle(LinearGradient(colors: [color.opacity(0.32), color.opacity(0)],
                                                    startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Date", point.date), y: .value("Value", point.value))
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                PointMark(x: .value("Date", point.date), y: .value("Value", point.value))
                    .foregroundStyle(color)
                    .symbolSize(36)
            }
            .chartYScale(domain: floor...(high + pad))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day()).foregroundStyle(theme.secondary)
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(theme.border)
                    AxisValueLabel().foregroundStyle(theme.secondary)
                }
            }
            .frame(height: 190)
        }
        .card()
    }

    private var history: some View {
        VStack(spacing: 8) {
            SectionLabel("Recent Workouts")
            ForEach(filtered.prefix(10)) { session in
                HStack(spacing: 10) {
                    KindIcon(kind: session.kind)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(session.title)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(theme.text)
                            if session.hasPR {
                                Text("PR")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(Color.warning)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.warning.opacity(0.2), in: RoundedRectangle(cornerRadius: 5))
                            }
                        }
                        Text(([session.date.formatted(date: .abbreviated, time: .omitted), session.durationText,
                               session.distanceText(theme.unit)]).compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 12))
                            .foregroundStyle(theme.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        let cardio = !session.kind.isStrength
                        let withoutSets = session.healthKitID != nil && session.totalSets == 0
                        Text(cardio || withoutSets ? session.caloriesText ?? "—" : theme.unit.volumeLabel(session.totalVolume))
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(theme.text)
                        Text(cardio ? (session.paceText(theme.unit) ?? "Tap for details")
                             : withoutSets ? "Tap to add sets" : "\(session.totalSets) sets")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.secondary)
                    }
                }
                .card()
                .contentShape(Rectangle())
                .onTapGesture {
                    if !session.kind.isStrength { viewing = session } else if session.healthKitID != nil { editing = session }
                }
                .accessibilityAddTraits(session.healthKitID != nil || !session.kind.isStrength ? .isButton : [])
            }
        }
    }
}
