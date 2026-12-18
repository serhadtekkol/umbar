//
//  CalendarPage.swift
//  boringNotch
//
//  Takvim: the month (Monday first, always 6 weeks) and the selected day's
//  list side by side (AC-6.1a, design-language §5.4). The permission asks
//  (Calendar first, Reminders after) live here, never on Şimdi, so the
//  first-use prompt has the page's full room.
//
//  The month and arrows sit beside the grid. Six 22 pt weeks and the
//  weekday letters fit the 148 pt available below the tallest camera.
//

import Defaults
import SwiftUI

struct CalendarPage: View {
    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject private var calendarManager = CalendarManager.shared
    @Default(.showReminders) private var showReminders
    @Default(.remindersPromptDismissed) private var remindersPromptDismissed
    @State private var grid = MonthGrid(containing: .now)
    @State private var selected = Calendar.current.startOfDay(for: .now)

    var body: some View {
        CalendarPageContent(
            access: CalendarAccess(
                calendar: calendarManager.calendarPermission,
                reminders: calendarManager.reminderPermission,
                showReminders: showReminders,
                remindersPromptDismissed: remindersPromptDismissed),
            items: calendarManager.monthEvents,
            now: .now,
            grid: $grid,
            selected: $selected,
            onAllowCalendar: { Task { await calendarManager.requestCalendarAccess() } },
            onAllowReminders: { Task { await calendarManager.requestReminderAccess() } },
            onDismissReminders: { remindersPromptDismissed = true })
        .onHover { vm.isHoveringCalendar = $0 }
        .onAppear {
            calendarManager.refreshAuthorizationStatus()
            showToday()
            reload()
        }
        // Every opening starts on today, as Şimdi does.
        .onChange(of: vm.notchState) { _, _ in
            calendarManager.refreshAuthorizationStatus()
            showToday()
        }
        .onChange(of: grid) { _, _ in reload() }
        .onChange(of: calendarManager.calendarAuthorizationStatus) { _, _ in reload() }
        .onChange(of: calendarManager.reminderAuthorizationStatus) { _, _ in reload() }
    }

    private func showToday() {
        let today = Calendar.current.startOfDay(for: .now)
        selected = today
        if !grid.isInMonth(today) { grid = MonthGrid(containing: today) }
    }

    private func reload() {
        let interval = grid.interval
        Task { await calendarManager.updateMonth(interval) }
    }
}

struct CalendarAccess: Equatable {
    var calendar: PermissionState
    var reminders: PermissionState
    var showReminders: Bool
    var remindersPromptDismissed: Bool

    /// Something to list: events, or reminders alone when Calendar was
    /// declined but Reminders was not (AC-6R.8).
    var canList: Bool { calendar == .granted || (showReminders && reminders == .granted) }

    /// Calendar answered "no", Reminders never asked: Reminders still gets
    /// its one ask, after Calendar's and never beside it (AC-6R.8).
    var asksForRemindersAlone: Bool {
        calendar.isBlocked && showReminders && reminders == .notDetermined && !remindersPromptDismissed
    }
}

/// Values in, view out, so the offscreen render can feed it fixtures.
struct CalendarPageContent: View {
    let access: CalendarAccess
    /// Everything in the grid's 6 weeks, unfiltered.
    let items: [EventModel]
    let now: Date
    @Binding var grid: MonthGrid
    @Binding var selected: Date
    let onAllowCalendar: () -> Void
    let onAllowReminders: () -> Void
    let onDismissReminders: () -> Void

    static let headerWidth: CGFloat = 92
    static let gridGap: CGFloat = 12

    private var visible: [EventModel] { access.canList ? CalendarFilter.visible(items) : [] }

    /// The day list sits where Şimdi's today column does, at its width, so
    /// the divider stays put between the two pages.
    var body: some View {
        PageColumns(sideWidth: TodayColumnContent.width) {
            HStack(alignment: .top, spacing: Self.gridGap) {
                MonthHeader(grid: $grid, selected: $selected, today: now)
                    .frame(width: Self.headerWidth, alignment: .topLeading)
                MonthGridView(grid: $grid, selected: $selected, today: now, busyDays: busyDays)
            }
        } side: {
            dayColumn
        }
    }

    /// Start-of-day dates with at least one visible item, mapped to the
    /// calendars on that day (first seen first), for the marks under a date.
    private var busyDays: [Date: [CalendarModel]] {
        let calendar = grid.calendar
        let shown = grid.interval
        var days: [Date: [CalendarModel]] = [:]
        func mark(_ day: Date, _ source: CalendarModel) {
            if !(days[day]?.contains { $0.id == source.id } ?? false) { days[day, default: []].append(source) }
        }
        for item in visible.sorted(by: { $0.start < $1.start }) {
            if item.type.isReminder {
                mark(calendar.startOfDay(for: item.start), item.calendar)
                continue
            }
            var day = max(calendar.startOfDay(for: item.start), shown.start)
            // All-day events end at the next midnight; that day is not busy.
            while day < min(item.end, shown.end) {
                mark(day, item.calendar)
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        return days
    }

    @ViewBuilder private var dayColumn: some View {
        VStack(alignment: .leading, spacing: 6) {
            DayTitle(day: selected, isToday: grid.calendar.isDate(selected, inSameDayAs: now))
            if access.canList {
                DayList(agenda: DayAgenda(day: selected, items: visible, now: now, calendar: grid.calendar),
                        isToday: grid.calendar.isDate(selected, inSameDayAs: now), now: now)
                secondaryAccess
            } else if access.asksForRemindersAlone {
                NotchPermissionPrompt(
                    state: access.reminders,
                    systemImage: "checklist",
                    title: "Reminders access",
                    reason: "Allow Reminders access to list your reminders here.",
                    deniedMessage: "Reminders access is off.",
                    pane: .reminders,
                    onAllow: onAllowReminders)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                // First use of the calendar is where Calendar access is asked
                // for, never at launch (AC-1.12, #59); AC-6.5 when declined.
                NotchPermissionPrompt(
                    state: access.calendar,
                    systemImage: "calendar",
                    title: "Calendar access",
                    reason: "umbar needs access to your calendar to list today's events here.",
                    deniedMessage: "Calendar access is off. Turn it on for umbar in System Settings.",
                    pane: .calendars,
                    onAllow: onAllowCalendar)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// The permission the list works without, as one row under it: Reminders
    /// while Calendar works (AC-6R.8), or Calendar while only Reminders does.
    @ViewBuilder private var secondaryAccess: some View {
        if access.calendar != .granted {
            AccessRow(state: access.calendar, glyph: "calendar",
                      ask: String(localized: "calendar.access.calendar.ask", defaultValue: "Show your events here too?"),
                      denied: String(localized: "calendar.access.calendar.denied", defaultValue: "Calendar access needed for events"),
                      pane: .calendars, onAllow: onAllowCalendar, onDismiss: nil)
        } else if access.showReminders, access.reminders != .granted,
                  !(access.reminders == .notDetermined && access.remindersPromptDismissed) {
            AccessRow(state: access.reminders, glyph: "checklist",
                      ask: String(localized: "calendar.access.reminders.ask", defaultValue: "Show your reminders here too?"),
                      denied: String(localized: "calendar.access.reminders.denied", defaultValue: "Reminders access needed"),
                      pane: .reminders, onAllow: onAllowReminders, onDismiss: onDismissReminders)
        }
    }
}

// MARK: - Month

private struct MonthHeader: View {
    @Binding var grid: MonthGrid
    @Binding var selected: Date
    let today: Date

    private var showsToday: Bool {
        !grid.calendar.isDate(selected, inSameDayAs: today) || !grid.isInMonth(today)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The page's one large line.
            Text(grid.month.formatted(.dateTime.month(.wide)))
                .font(PageTokens.hero)
                .foregroundStyle(PageTokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(height: 28, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            Text(grid.month.formatted(.dateTime.year()))
                .font(PageTokens.caption.monospacedDigit())
                .foregroundStyle(PageTokens.textSecondary)
                .frame(height: 18, alignment: .leading)
            HStack(spacing: 0) {
                arrow("chevron.left", label: String(localized: "calendar.month.previous", defaultValue: "Previous month"), by: -1)
                arrow("chevron.right", label: String(localized: "calendar.month.next", defaultValue: "Next month"), by: 1)
            }
            .padding(.top, 6)
            .padding(.leading, -8)
            Spacer(minLength: 0)
            if showsToday {
                Button(String(localized: "calendar.today", defaultValue: "Today")) {
                    let day = grid.calendar.startOfDay(for: today)
                    selected = day
                    if !grid.isInMonth(day) { grid = MonthGrid(containing: day, calendar: grid.calendar) }
                }
                .buttonStyle(PageButtonStyle())
                .transition(.opacity)
            }
        }
        .frame(height: MonthGridView.height, alignment: .topLeading)
    }

    private func arrow(_ glyph: String, label: String, by months: Int) -> some View {
        Button {
            grid = grid.shifted(by: months)
            // Keep the list in step with the month on screen.
            if !grid.isInMonth(selected) {
                selected = grid.calendar.isDate(today, equalTo: grid.month, toGranularity: .month)
                    ? grid.calendar.startOfDay(for: today) : grid.month
            }
        } label: {
            Image(systemName: glyph)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(PageTokens.textPrimary)
                .frame(width: 28, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

private struct MonthGridView: View {
    @Binding var grid: MonthGrid
    @Binding var selected: Date
    let today: Date
    let busyDays: [Date: [CalendarModel]]

    static let cell = CGSize(width: 32, height: 22)
    static let lettersHeight: CGFloat = 16
    static let width = cell.width * CGFloat(MonthGrid.weekdays)
    static let height = lettersHeight + cell.height * CGFloat(MonthGrid.weeks)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Array(grid.weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(PageTokens.caption.weight(.semibold))
                        .foregroundStyle(PageTokens.textSecondary)
                        .frame(width: Self.cell.width, height: Self.lettersHeight)
                }
            }
            .accessibilityHidden(true)
            ForEach(0..<MonthGrid.weeks, id: \.self) { week in
                HStack(spacing: 0) {
                    ForEach(0..<MonthGrid.weekdays, id: \.self) { weekday in
                        cell(grid.days[week * MonthGrid.weekdays + weekday])
                    }
                }
            }
        }
        .frame(width: Self.width, height: Self.height)
        .contentShape(Rectangle())
        // One tab stop for the whole grid, arrows inside it (§6.2): 42 cells
        // as separate stops would bury the day list behind them.
        .focusable()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
            if press.modifiers.contains(.command) {
                switch press.key {
                case .leftArrow: move(months: -1)
                case .rightArrow: move(months: 1)
                default: return .ignored
                }
                return .handled
            }
            switch press.key {
            case .leftArrow: select(grid.day(selected, movedBy: -1))
            case .rightArrow: select(grid.day(selected, movedBy: 1))
            case .upArrow: select(grid.day(selected, movedBy: -7))
            default: select(grid.day(selected, movedBy: 7))
            }
            return .handled
        }
        .accessibilityElement(children: .contain)
    }

    private func cell(_ day: Date) -> some View {
        DayCell(day: day,
                inMonth: grid.isInMonth(day),
                isToday: grid.calendar.isDate(day, inSameDayAs: today),
                isPast: day < grid.calendar.startOfDay(for: today),
                isSelected: grid.calendar.isDate(day, inSameDayAs: selected),
                sources: busyDays[day] ?? [],
                calendar: grid.calendar) {
            select(day)
        }
    }

    /// A neighbouring month's day opens that month (§5.4).
    private func select(_ day: Date) {
        selected = day
        if !grid.isInMonth(day) { grid = MonthGrid(containing: day, calendar: grid.calendar) }
    }

    private func move(months: Int) {
        let day = grid.calendar.date(byAdding: .month, value: months, to: selected) ?? selected
        select(grid.calendar.startOfDay(for: day))
    }
}

private struct DayCell: View {
    let day: Date
    let inMonth: Bool
    let isToday: Bool
    let isPast: Bool
    let isSelected: Bool
    /// The day's calendars, first seen first; empty when the day is free.
    let sources: [CalendarModel]
    let calendar: Calendar
    let action: () -> Void
    @State private var hovering = false

    /// Shapes sit on whole points: the user's screens are 1x, where a
    /// half-point edge, a 1.5 pt stroke or a blurred shadow smears.
    static let disc: CGFloat = 22
    static let markSize = CGSize(width: 4, height: 2)
    static let markTop: CGFloat = 16

    private var isBusy: Bool { !sources.isEmpty }

    /// Today = the month's one solid white disc with a dark number: the
    /// brightest thing on the glass, and no hue, so the colour on the grid
    /// stays the events'. Selected = a soft disc. Busy = up to three marks
    /// in the day's calendar colours under the number.
    var body: some View {
        Button(action: action) {
            ZStack(alignment: .top) {
                Circle()
                    .fill(discFill)
                    .frame(width: Self.disc, height: Self.disc)
                Text(day.formatted(.dateTime.day()))
                    .font(.system(size: 12, weight: isToday ? .bold : .semibold).monospacedDigit())
                    .foregroundStyle(isToday ? Color.black : PageTokens.textPrimary.opacity(dayOpacity))
                    // Up 2 pt so the number and its marks centre as one.
                    .frame(height: Self.disc - 4)
                if isBusy {
                    HStack(spacing: 2) {
                        ForEach(Array(sources.prefix(3).enumerated()), id: \.offset) { _, source in
                            RoundedRectangle(cornerRadius: 1)
                                .fill(Color(source.color))
                                .frame(width: Self.markSize.width, height: Self.markSize.height)
                        }
                    }
                    .opacity(inMonth && !isPast ? 1 : 0.5)
                    .padding(.top, Self.markTop)
                }
            }
            .frame(width: MonthGridView.cell.width, height: MonthGridView.cell.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { hovering = $0 }
        .accessibilityLabel(day.formatted(.dateTime.day().month(.wide).weekday(.wide)))
        .accessibilityValue(value)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var discFill: Color {
        if isToday { return PageTokens.textPrimary }
        if isSelected { return Color.white.opacity(0.18) }
        return Color.white.opacity(hovering ? 0.10 : 0)
    }

    /// Coming days read clearly, passed ones fade, other months fade most.
    private var dayOpacity: Double {
        if isSelected || hovering { return 1 }
        if !inMonth { return 0.3 }
        return isPast ? 0.5 : 0.88
    }

    private var value: String {
        var parts: [String] = []
        if isToday { parts.append(String(localized: "calendar.cell.today", defaultValue: "today")) }
        if isSelected { parts.append(String(localized: "calendar.cell.selected", defaultValue: "selected")) }
        if isBusy { parts.append(String(localized: "calendar.cell.busy", defaultValue: "has events")) }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Day

private struct DayTitle: View {
    let day: Date
    let isToday: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                .font(PageTokens.sectionTitle)
                .foregroundStyle(PageTokens.textPrimary)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            if isToday {
                Text(String(localized: "calendar.today", defaultValue: "Today"))
                    .font(PageTokens.caption)
                    .foregroundStyle(PageTokens.textSecondary)
            }
        }
        .frame(height: 16)
    }
}

private struct DayList: View {
    let agenda: DayAgenda<EventModel>
    let isToday: Bool
    let now: Date

    /// Today's event under way or next: the list's one large row.
    private var hero: EventModel? { isToday ? agenda.next(now: now) : nil }

    var body: some View {
        if agenda.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "calendar.badge.checkmark")
                    .font(.system(size: 13))
                    .accessibilityHidden(true)
                Text(isToday
                     ? String(localized: "calendar.day.emptyToday", defaultValue: "Nothing today")
                     : String(localized: "calendar.day.empty", defaultValue: "Nothing on this day"))
                    .font(PageTokens.body)
            }
            .foregroundStyle(PageTokens.textSecondary)
            .frame(maxHeight: .infinity, alignment: .top)
            .padding(.top, 4)
        } else {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(agenda.overdue) { DayRow(event: $0, now: now, overdue: true) }
                    if let hero {
                        DayHero(event: hero, now: now)
                            .padding(.vertical, 4)
                    }
                    if !agenda.allDay.isEmpty {
                        Text(String(localized: "now.today.allDay", defaultValue: "All day"))
                            .font(PageTokens.caption.weight(.semibold))
                            .foregroundStyle(PageTokens.textSecondary)
                            .frame(height: 18, alignment: .bottom)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(agenda.allDay) { DayRow(event: $0, now: now) }
                    }
                    if !agenda.timed.isEmpty, !agenda.allDay.isEmpty {
                        Spacer().frame(height: 4)
                    }
                    ForEach(agenda.timed.filter { $0.id != hero?.id }) { DayRow(event: $0, now: now) }
                }
            }
            .scrollIndicators(.automatic)
            // Scrolls inside whatever height is left; its ideal height is 0
            // so the render's overflow probe measures the page, not the list.
            .frame(minHeight: 0, idealHeight: 0, maxHeight: .infinity, alignment: .top)
            // A row cut by the bottom edge fades out: it reads as "scrolls",
            // not as clipped.
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 10)
                }
            }
        }
    }
}

private struct DayRow: View {
    @Environment(\.openURL) private var openURL
    let event: EventModel
    let now: Date
    var overdue = false
    @State private var pending: Bool?
    @State private var saveFailed = false

    private var completed: Bool { pending ?? (event.reminderCompleted ?? false) }
    /// Events against the clock: "Now", "in 12 min", or dimmed once over.
    private var timing: AgendaTiming? {
        guard !event.isAllDay, !event.type.isReminder else { return nil }
        return AgendaTiming(start: event.start, end: event.end, now: now)
    }
    private var dimmed: Bool { completed || timing == .past }

    var body: some View {
        HStack(spacing: 6) {
            marker
            Button {
                if let url = event.calendarAppURL() { openURL(url) }
            } label: {
                HStack(spacing: 6) {
                    // All-day rows have no time, so the source fits beside
                    // the title and the row takes one line.
                    if event.isAllDay {
                        title
                        Text(meta)
                            .font(PageTokens.caption)
                            .foregroundStyle(PageTokens.textSecondary)
                            .lineLimit(1)
                            .layoutPriority(-1)
                    } else {
                        VStack(alignment: .leading, spacing: 1) {
                            title
                            Text(meta)
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(PageTokens.textSecondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    badge
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .lineLimit(1)
                        .fixedSize()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(event.title)
        }
        .frame(height: event.isAllDay ? 24 : 36)
        .accessibilityElement(children: .contain)
    }

    private var title: some View {
        Text(event.title)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(dimmed ? PageTokens.textSecondary : PageTokens.textPrimary)
            .strikethrough(completed)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    /// Event = calendar-coloured bar; reminder = completion circle (AC-6R.2):
    /// told apart by shape, not by colour.
    @ViewBuilder private var marker: some View {
        if event.type.isReminder {
            ReminderToggle(
                isOn: Binding(get: { completed }, set: { setCompleted($0) }),
                color: Color(event.calendar.color))
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
        } else {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(Color(event.calendar.color))
                .frame(width: 3, height: event.isAllDay ? 16 : 24)
                .frame(width: 24)
                .accessibilityHidden(true)
        }
    }

    /// Time first, then the calendar or list name (AC-6R.2: the list name is
    /// visible), so the colour bar never carries the only clue.
    private var meta: String {
        let source = event.calendar.title
        if event.isAllDay { return source }
        // An overdue reminder from an earlier day says which day.
        let time = overdue && !Calendar.current.isDate(event.start, inSameDayAs: now)
            ? event.start.formatted(.dateTime.day().month(.abbreviated).hour().minute())
            : event.type.isReminder || event.end <= event.start
            ? event.start.formatted(date: .omitted, time: .shortened)
            : "\(event.start.formatted(date: .omitted, time: .shortened))–\(event.end.formatted(date: .omitted, time: .shortened))"
        return source.isEmpty ? time : "\(time) · \(source)"
    }

    @ViewBuilder private var badge: some View {
        if saveFailed {
            Label(String(localized: "calendar.reminder.saveFailed", defaultValue: "Couldn't save"), systemImage: "exclamationmark.circle")
                .foregroundStyle(PageTokens.danger)
        } else if overdue {
            Label(String(localized: "now.today.overdue", defaultValue: "Overdue"), systemImage: "exclamationmark.circle")
                .foregroundStyle(PageTokens.danger)
        } else if let timing {
            switch timing {
            case .now:
                Label(String(localized: "calendar.event.now", defaultValue: "Now"), systemImage: "circle.fill")
                    .labelStyle(NowBadgeStyle())
                    .foregroundStyle(PageTokens.live)
            case .soon(let minutes):
                Text(String(format: String(localized: "calendar.event.inMinutes", defaultValue: "in %lld min"), minutes))
                    .foregroundStyle(PageTokens.live)
            case .past, .later:
                EmptyView()
            }
        }
    }

    private func setCompleted(_ done: Bool) {
        pending = done
        saveFailed = false
        Task {
            let saved = await CalendarManager.shared.setReminderCompleted(reminderID: event.id, completed: done)
            pending = nil
            if !saved {
                // The circle goes back (the list was re-read) and the row
                // says why, never silently (AC-6R.6).
                saveFailed = true
                AccessibilityNotification.Announcement(
                    String(localized: "calendar.reminder.saveFailed", defaultValue: "Couldn't save")).post()
            }
        }
    }
}

/// Today's event under way, or the next one: the day list's hero. It takes
/// its colour from its calendar, as a glow from the leading edge
/// (`pageTile(tint:)`), and the one under way shows how far along it is.
private struct DayHero: View {
    @Environment(\.openURL) private var openURL
    let event: EventModel
    let now: Date

    private var timing: AgendaTiming { AgendaTiming(start: event.start, end: event.end, now: now) }
    private var tint: Color { Color(event.calendar.color) }

    var body: some View {
        Button {
            if let url = event.calendarAppURL() { openURL(url) }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    status
                    Text(time)
                        .foregroundStyle(PageTokens.textSecondary)
                    if !event.calendar.title.isEmpty {
                        Text(event.calendar.title)
                            .foregroundStyle(PageTokens.contentText(event.calendar.color))
                            .layoutPriority(-1)
                    }
                }
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .lineLimit(1)
                Text(event.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(PageTokens.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if timing == .now { progress }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .pageTile(tint: tint)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(event.title)
    }

    @ViewBuilder private var status: some View {
        switch timing {
        case .now:
            Label(String(localized: "calendar.event.now", defaultValue: "Now"), systemImage: "circle.fill")
                .labelStyle(NowBadgeStyle())
                .foregroundStyle(PageTokens.live)
        case .soon(let minutes):
            Text(String(format: String(localized: "calendar.event.inMinutes", defaultValue: "in %lld min"), minutes))
                .foregroundStyle(PageTokens.live)
        case .past, .later:
            Text(String(localized: "calendar.event.next", defaultValue: "Next"))
                .foregroundStyle(PageTokens.textPrimary)
        }
    }

    private var time: String {
        "\(event.start.formatted(date: .omitted, time: .shortened))–\(event.end.formatted(date: .omitted, time: .shortened))"
    }

    /// How much of the event has passed: whole points, 2 pt tall, so it
    /// stays crisp at 1x.
    private var progress: some View {
        let length = event.end.timeIntervalSince(event.start)
        let done = length > 0 ? min(max(now.timeIntervalSince(event.start) / length, 0), 1) : 0
        return GeometryReader { proxy in
            Capsule().fill(Color.white.opacity(0.12))
                .overlay(alignment: .leading) {
                    Capsule().fill(tint).frame(width: (proxy.size.width * done).rounded())
                }
        }
        .frame(height: 2)
        .padding(.top, 3)
        .accessibilityHidden(true)
    }
}

/// "● Now": a small filled dot before the word, so the state has a shape and
/// not only the amber colour.
private struct NowBadgeStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.font(.system(size: 6))
            configuration.title
        }
    }
}

/// One row for the permission the page works without (AC-6R.8): ask, open
/// System Settings, or (restricted) only say why.
private struct AccessRow: View {
    let state: PermissionState
    let glyph: String
    let ask: String
    let denied: String
    let pane: PrivacyPane
    let onAllow: () -> Void
    let onDismiss: (() -> Void)?

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: state.glyph(glyph))
                .font(PageTokens.caption.weight(.semibold))
                .accessibilityHidden(true)
            Text(text)
                .font(PageTokens.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.9)
            Spacer(minLength: 4)
            switch state {
            case .notDetermined:
                Button(String(localized: "calendar.access.allow", defaultValue: "Allow"), action: onAllow)
                    .buttonStyle(PageButtonStyle(primary: true))
                if let onDismiss {
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(PageTokens.button)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "calendar.access.dismiss", defaultValue: "Not now"))
                    .accessibilityLabel(String(localized: "calendar.access.dismiss", defaultValue: "Not now"))
                }
            case .denied:
                Button(String(localized: "calendar.access.openSettings", defaultValue: "Open Settings")) { pane.open() }
                    .buttonStyle(PageButtonStyle())
            case .restricted, .granted:
                EmptyView()
            }
        }
        .foregroundStyle(PageTokens.textSecondary)
        .frame(height: 24)
        .accessibilityElement(children: .contain)
    }

    private var text: String {
        switch state {
        case .notDetermined, .granted: ask
        case .denied: denied
        case .restricted: String(localized: "calendar.access.restricted", defaultValue: "Turned off by an administrator")
        }
    }
}

extension EventModel: DayAgendaItem {
    var reminderCompleted: Bool? {
        if case .reminder(let completed) = type { return completed }
        return nil
    }
}
