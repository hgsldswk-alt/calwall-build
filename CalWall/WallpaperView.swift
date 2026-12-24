import SwiftUI
import UIKit

struct WallInput {
    var config: WallConfig
    var today: Date
    var events: [WallEvent]
    var eventDays: Set<Date>
    var photo: UIImage?
}

struct WallPalette {
    var background: Color
    var ink: Color
    var muted: Color
    var past: Color
    static let today = Color(red: 0.878, green: 0.478, blue: 0.373)

    static func of(_ tint: WallTint) -> WallPalette {
        switch tint {
        case .ink: return .init(background: Color(red: 0.078, green: 0.094, blue: 0.086), ink: Color(red: 0.953, green: 0.937, blue: 0.902),
                                muted: Color(red: 0.49, green: 0.525, blue: 0.51), past: Color(red: 0.333, green: 0.376, blue: 0.357))
        case .forest: return .init(background: Color(red: 0.122, green: 0.373, blue: 0.357), ink: Color(red: 0.965, green: 0.957, blue: 0.937),
                                   muted: Color(red: 0.70, green: 0.79, blue: 0.77), past: Color(red: 0.42, green: 0.56, blue: 0.54))
        case .sand: return .init(background: Color(red: 0.925, green: 0.894, blue: 0.835), ink: Color(red: 0.118, green: 0.141, blue: 0.133),
                                 muted: Color(red: 0.42, green: 0.44, blue: 0.42), past: Color(red: 0.66, green: 0.64, blue: 0.60))
        case .slate: return .init(background: Color(red: 0.204, green: 0.243, blue: 0.290), ink: Color(red: 0.945, green: 0.949, blue: 0.957),
                                  muted: Color(red: 0.62, green: 0.67, blue: 0.72), past: Color(red: 0.42, green: 0.47, blue: 0.53))
        default: return fromHex(tint.hex ?? "#14181A")
        }
    }

    static func fromHex(_ hex: String) -> WallPalette {
        let (r, g, b) = HexColor.rgb(hex) ?? (0.08, 0.09, 0.09)
        let light = 0.299 * r + 0.587 * g + 0.114 * b > 0.6
        let ink = light ? Color(red: 0.118, green: 0.141, blue: 0.133) : Color(red: 0.965, green: 0.957, blue: 0.937)
        return .init(background: Color(red: r, green: g, blue: b), ink: ink, muted: ink.opacity(0.62), past: ink.opacity(0.35))
    }
}

struct WallpaperView: View {
    let input: WallInput
    let size: CGSize
    var calendar: Calendar = .current

    private var palette: WallPalette {
        var p = WallPalette.of(input.config.tint)
        if let hex = input.config.customHex, HexColor.valid(hex) {
            p = WallPalette.fromHex(hex)
        }
        if input.config.usePhoto && input.photo != nil {
            p.ink = .white; p.muted = Color.white.opacity(0.78); p.past = Color.white.opacity(0.45)
        }
        return p
    }
    private var unit: CGFloat { size.width / 393 * input.config.textScale }

    private func wf(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        switch input.config.font ?? .standard {
        case .standard: return .system(size: size, weight: weight)
        case .rounded: return .system(size: size, weight: weight, design: .rounded)
        case .serif: return .system(size: size, weight: weight, design: .serif)
        case .mono: return .system(size: size, weight: weight, design: .monospaced)
        case .hand: return .custom(weight == .regular ? "Noteworthy-Light" : "Noteworthy-Bold", size: size * 1.05)
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            background
            content
                .frame(width: size.width * 0.82, alignment: .leading)
                .padding(.leading, size.width * 0.09)
                .padding(.top, WallLayout.contentTop(size, input.config.position))
                .frame(maxHeight: WallLayout.contentBottom(size), alignment: .top)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    @ViewBuilder private var background: some View {
        if input.config.usePhoto, let photo = input.photo {
            Image(uiImage: photo).resizable().scaledToFill()
                .frame(width: size.width, height: size.height).clipped()
                .overlay(LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .center, endPoint: .bottom))
        } else {
            palette.background
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 18 * unit) {
            styleBlock
            if let memo = input.config.memo, !memo.isEmpty { memoBlock(memo) }
        }
    }

    private func memoBlock(_ memo: String) -> some View {
        HStack(alignment: .top, spacing: 10 * unit) {
            Capsule().fill(WallPalette.today).frame(width: 3 * unit)
            Text(memo).font(wf(21 * unit, .semibold)).foregroundStyle(palette.ink)
                .lineLimit(WallConfig.memoMaxLines).minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: true)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("wall.memo")
    }

    @ViewBuilder private var styleBlock: some View {
        switch input.config.style {
        case .month: monthBlock
        case .year: yearBlock
        case .today: todayBlock
        case .week: weekBlock
        case .progress: progressBlock
        case .free: freeBlock
        case .bigDate: bigDateBlock
        }
    }

    private func title(_ text: String) -> some View {
        Text(text.uppercased()).font(wf(12 * unit, .bold)).tracking(1.2 * unit)
            .foregroundStyle(palette.muted)
    }

    private var monthBlock: some View {
        let cells = input.config.range == .month
            ? CalendarMath.monthGrid(for: input.today, calendar: calendar, eventDays: input.eventDays)
            : CalendarMath.twoWeeks(for: input.today, calendar: calendar, eventDays: input.eventDays)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4 * unit), count: 7)
        return VStack(alignment: .leading, spacing: 8 * unit) {
            title(input.today.formatted(.dateTime.month(.wide).year()))
            LazyVGrid(columns: columns, spacing: 5 * unit) {
                ForEach(Array(CalendarMath.weekdaySymbols(calendar: calendar).enumerated()), id: \.offset) { _, s in
                    Text(s).font(wf(10 * unit, .semibold)).foregroundStyle(palette.muted)
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in dayCell(cell) }
            }
            if input.config.showEvents { eventLines(limit: 3) }
        }
    }

    private func dayCell(_ cell: DayCell) -> some View {
        ZStack {
            if cell.isToday { Circle().fill(WallPalette.today) }
            if let d = cell.day {
                Text("\(d)").font(wf(13 * unit, cell.isToday ? .bold : .regular))
                    .foregroundStyle(cell.isToday ? .white : (cell.isPast && input.config.grayPast ? palette.past : palette.ink))
            }
            if cell.hasEvent && input.config.showEvents && !cell.isToday {
                Circle().fill(cell.isPast && input.config.grayPast ? palette.past : palette.ink)
                    .frame(width: 3.5 * unit, height: 3.5 * unit).offset(y: 10 * unit)
            }
        }
        .frame(height: 26 * unit)
    }

    private var yearBlock: some View {
        let progress = CalendarMath.yearProgress(for: input.today, calendar: calendar)
        let perRow = 19
        let rows = Int(ceil(Double(progress.daysInYear) / Double(perRow)))
        let dot = 7 * unit, gap = 3.4 * unit
        return VStack(alignment: .leading, spacing: 9 * unit) {
            title("\(calendar.component(.year, from: input.today)) · " + L.f("wall.day", progress.dayOfYear))
            VStack(alignment: .leading, spacing: gap) {
                ForEach(0..<rows, id: \.self) { r in
                    HStack(spacing: gap) {
                        ForEach(0..<perRow, id: \.self) { c in
                            let day = r * perRow + c + 1
                            if day <= progress.daysInYear {
                                Circle().fill(day == progress.dayOfYear ? WallPalette.today
                                              : day < progress.dayOfYear ? palette.ink : palette.past)
                                    .frame(width: dot, height: dot)
                            }
                        }
                    }
                }
            }
            Text(L.f("wall.yearLeft", progress.percent, progress.daysLeft))
                .font(wf(12 * unit)).foregroundStyle(palette.muted)
            if input.config.showEvents { eventLines(limit: 2) }
        }
    }

    private var todayBlock: some View {
        VStack(alignment: .leading, spacing: 10 * unit) {
            title(input.config.showEvents ? L.f("wall.todayCount", input.events.count) : L.t("wall.today"))
            if input.config.showEvents {
                eventLines(limit: 6, big: true)
            } else {
                Text(input.today.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .font(wf(22 * unit, .semibold)).foregroundStyle(palette.ink)
            }
        }
    }

    private var weekBlock: some View {
        let start = calendar.dateInterval(of: .weekOfYear, for: input.today)?.start ?? input.today
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        let symbols = CalendarMath.weekdaySymbols(calendar: calendar)
        return VStack(alignment: .leading, spacing: 10 * unit) {
            title(input.today.formatted(.dateTime.month(.wide).year()))
            HStack(spacing: 4 * unit) {
                ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                    let isToday = calendar.isDate(day, inSameDayAs: input.today)
                    let past = day < calendar.startOfDay(for: input.today)
                    VStack(spacing: 5 * unit) {
                        Text(symbols[index % symbols.count]).font(wf(10 * unit, .semibold)).foregroundStyle(palette.muted)
                        Text("\(calendar.component(.day, from: day))")
                            .font(wf(17 * unit, isToday ? .bold : .regular))
                            .foregroundStyle(isToday ? .white : (past && input.config.grayPast ? palette.past : palette.ink))
                            .frame(width: 34 * unit, height: 34 * unit)
                            .background { if isToday { Circle().fill(WallPalette.today) } }
                        Circle().fill(input.eventDays.contains(calendar.startOfDay(for: day)) && input.config.showEvents ? palette.ink : .clear)
                            .frame(width: 4 * unit, height: 4 * unit)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            if input.config.showEvents { eventLines(limit: 3) }
        }
    }

    private var progressBlock: some View {
        let year = CalendarMath.yearProgress(for: input.today, calendar: calendar)
        func fraction(_ unit: Calendar.Component) -> Double {
            guard let interval = calendar.dateInterval(of: unit, for: input.today) else { return 0 }
            return min(1, max(0, input.today.timeIntervalSince(interval.start) / interval.duration))
        }
        let rows: [(String, Double)] = [(L.t("progress.year"), Double(year.percent) / 100),
                                         (L.t("progress.month"), fraction(.month)),
                                         (L.t("progress.week"), fraction(.weekOfYear)),
                                         (L.t("progress.day"), fraction(.day))]
        return VStack(alignment: .leading, spacing: 12 * unit) {
            title(input.today.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                VStack(alignment: .leading, spacing: 4 * unit) {
                    HStack {
                        Text(row.0).font(wf(12 * unit, .semibold)).foregroundStyle(palette.ink)
                        Spacer()
                        Text("\(Int((row.1 * 100).rounded()))%").font(wf(12 * unit).monospacedDigit()).foregroundStyle(palette.muted)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(palette.past.opacity(0.6))
                            Capsule().fill(WallPalette.today).frame(width: geo.size.width * row.1)
                        }
                    }
                    .frame(height: 7 * unit)
                }
            }
        }
    }

    private var freeBlock: some View {
        let slots = FreeTime.slots(input.events, on: input.today, calendar: calendar)
        return VStack(alignment: .leading, spacing: 9 * unit) {
            title(L.t("free.title"))
            if !input.config.showEvents {
                Text(L.t("free.needEvents")).font(wf(13 * unit)).foregroundStyle(palette.muted)
            } else if slots.isEmpty {
                Text(L.t("free.none")).font(wf(15 * unit)).foregroundStyle(palette.muted)
            } else {
                ForEach(Array(slots.prefix(5).enumerated()), id: \.offset) { _, slot in
                    HStack(spacing: 10 * unit) {
                        Capsule().fill(WallPalette.today).frame(width: 4 * unit, height: 18 * unit)
                        Text(slot.start.formatted(date: .omitted, time: .shortened) + " – " + slot.end.formatted(date: .omitted, time: .shortened))
                            .font(wf(16 * unit, .semibold).monospacedDigit()).foregroundStyle(palette.ink)
                        Text(L.f("free.minutes", Int(slot.duration / 60))).font(wf(12 * unit)).foregroundStyle(palette.muted)
                    }
                }
            }
        }
    }

    private var bigDateBlock: some View {
        VStack(alignment: .leading, spacing: 2 * unit) {
            Text(input.today.formatted(.dateTime.weekday(.wide))).font(wf(16 * unit, .semibold)).foregroundStyle(WallPalette.today)
            Text("\(calendar.component(.day, from: input.today))").font(wf(110 * unit, .bold)).foregroundStyle(palette.ink)
                .minimumScaleFactor(0.5).lineLimit(1)
            Text(input.today.formatted(.dateTime.month(.wide).year())).font(wf(18 * unit)).foregroundStyle(palette.muted)
            if input.config.showEvents { eventLines(limit: 2).padding(.top, 10 * unit) }
        }
    }

    @ViewBuilder private func eventLines(limit: Int, big: Bool = false) -> some View {
        let (shown, more) = CalendarMath.todayList(input.events, limit: limit)
        VStack(alignment: .leading, spacing: (big ? 9 : 6) * unit) {
            if shown.isEmpty {
                Text(L.t("wall.noEvents")).font(wf((big ? 15 : 12) * unit)).foregroundStyle(palette.muted)
            } else {
                Grid(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline),
                     horizontalSpacing: 10 * unit, verticalSpacing: (big ? 9 : 6) * unit) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, e in
                        GridRow {
                            Text(e.allDay ? L.t("wall.allDay") : e.start.formatted(date: .omitted, time: .shortened))
                                .font(wf((big ? 14 : 11.5) * unit, .semibold).monospacedDigit())
                                .foregroundStyle(WallPalette.today)
                                .lineLimit(1).fixedSize()
                                .frame(minWidth: 58 * unit, alignment: .leading)
                            Text(e.title).font(wf((big ? 16 : 12.5) * unit)).foregroundStyle(palette.ink).lineLimit(1)
                        }
                    }
                }
            }
            if more > 0 {
                Text(L.f("wall.more", more)).font(wf(11 * unit)).foregroundStyle(palette.muted)
            }
        }
    }
}

enum WallRenderer {
    @MainActor
    static func render(_ input: WallInput, points: CGSize, scale: CGFloat) -> UIImage? {
        let renderer = ImageRenderer(content: WallpaperView(input: input, size: points))
        renderer.scale = scale
        renderer.isOpaque = true
        return renderer.uiImage
    }
}
