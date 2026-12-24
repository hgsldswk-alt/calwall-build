import Charts
import SwiftUI
import UIKit
import UserNotifications

struct WallpaperPreset: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var config: WallConfig
}

struct WallpaperReminder: Codable, Equatable {
    var hour = 8
    var minute = 0
    var enabled = false
    var lead = 0

    var time: Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now
    }
}

@MainActor
enum WallpaperNotifications {
    private static let basicID = "calwall.reminder.daily"
    private static let earlyPrefix = "calwall.reminder.early."
    private static let sampleID = "calwall.reminder.early.sample"
    private static var latestSchedule: Task<Void, Error>?

    static func authorize() async throws -> Bool {
        try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    static func schedule(_ reminder: WallpaperReminder, entitlement: Entitlement) async throws {
        let previous = latestSchedule
        let task = Task {
            _ = await previous?.result
            try await replaceSchedule(reminder, entitlement: entitlement)
        }
        latestSchedule = task
        try await task.value
    }

    private static func replaceSchedule(_ reminder: WallpaperReminder, entitlement: Entitlement) async throws {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter {
            $0 == basicID || ($0.hasPrefix(earlyPrefix) && ($0 != sampleID || !reminder.enabled))
        })
        guard reminder.enabled else { return }
        try await center.add(request(id: basicID, hour: reminder.hour, minute: reminder.minute, early: false))
        guard reminder.lead > 0 else { return }
        let now = Date()
        let (hour, minute) = earlyTime(reminder, lead: reminder.lead)
        if entitlement.purchasedPro || Launch.freePeriod {
            try await center.add(request(id: earlyPrefix + "daily", hour: hour, minute: minute, early: true))
        } else if entitlement.hasPro(at: now) {
            var after = now
            for index in 0..<Entitlement.legacyTrialDays {
                guard let next = nextDate(hour: hour, minute: minute, after: after), next < entitlement.trialEnd else { break }
                try await center.add(oneShot(id: earlyPrefix + String(index), date: next))
                after = next
            }
        }
    }

    static func scheduleSample(_ reminder: WallpaperReminder, lead: Int) async throws -> Bool {
        let (hour, minute) = earlyTime(reminder, lead: lead)
        guard let date = nextDate(hour: hour, minute: minute, after: .now) else { return false }
        try await UNUserNotificationCenter.current().add(oneShot(id: sampleID, date: date))
        return true
    }

    private static func earlyTime(_ reminder: WallpaperReminder, lead: Int) -> (Int, Int) {
        let minutes = (reminder.hour * 60 + reminder.minute - lead + 1440) % 1440
        return (minutes / 60, minutes % 60)
    }

    private static func nextDate(hour: Int, minute: Int, after: Date) -> Date? {
        Calendar.current.nextDate(after: after, matching: DateComponents(hour: hour, minute: minute, second: 0),
                                  matchingPolicy: .nextTime)
    }

    private static func request(id: String, hour: Int, minute: Int, early: Bool) -> UNNotificationRequest {
        let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: hour, minute: minute), repeats: true)
        return UNNotificationRequest(identifier: id, content: content(early: early), trigger: trigger)
    }

    private static func oneShot(id: String, date: Date) -> UNNotificationRequest {
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return UNNotificationRequest(identifier: id, content: content(early: true),
                                     trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
    }

    private static func content(early: Bool) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = L.t("app.name")
        content.body = L.t(early ? "reminder.earlyBody" : "reminder.body")
        content.sound = .default
        return content
    }
}

@MainActor
struct ReminderSettings: View {
    @EnvironmentObject private var model: AppModel
    @State private var draft = WallpaperReminder()
    @State private var status: String?
    @State private var saving = false

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(L.t("reminder.daily"), isOn: $draft.enabled)
                DatePicker(L.t("reminder.time"), selection: $draft.timeBinding, displayedComponents: .hourAndMinute)
                    .disabled(!draft.enabled)
                Button(L.t("action.save")) { Task { await save() } }
                    .accessibilityIdentifier("reminder.save")
                Menu(L.t("reminder.advance")) {
                    ForEach([15, 30, 60], id: \.self) { minutes in
                        Button(L.f("reminder.minutes", minutes)) {
                            model.requestPremium(.advancedReminder) { Task { await saveAdvance(minutes) } }
                        }
                    }
                    if draft.lead > 0 {
                        Button(L.t("reminder.removeAdvance")) {
                            draft.lead = 0
                            Task { await save() }
                        }
                    }
                }
                .disabled(!draft.enabled || saving)
                if model.hasPro && draft.lead > 0 {
                    Text(L.f("reminder.minutes", draft.lead)).font(.footnote).foregroundStyle(Theme.muted)
                }
                if let status { Text(L.t(status)).font(.footnote).foregroundStyle(Theme.muted) }
            }
            .disabled(saving)
        }
        .onAppear { draft = model.state.reminder ?? WallpaperReminder() }
    }

    private func save(lead: Int? = nil) async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        do {
            if draft.enabled, try await WallpaperNotifications.authorize() == false {
                status = "reminder.denied"
                return
            }
            var reminder = draft
            if let lead { reminder.lead = lead }
            try await WallpaperNotifications.schedule(reminder, entitlement: model.entitlement)
            model.saveReminder(reminder)
            draft = reminder
            status = "reminder.saved"
        } catch { status = "reminder.failed" }
    }

    private func saveAdvance(_ minutes: Int) async {
        if model.hasPro {
            await save(lead: minutes)
            return
        }
        guard !saving else { return }
        saving = true
        defer { saving = false }
        do {
            guard try await WallpaperNotifications.authorize() else { status = "reminder.denied"; return }
            guard try await WallpaperNotifications.scheduleSample(draft, lead: minutes) else {
                status = "reminder.failed"
                return
            }
            model.consumeSample(.advancedReminder)
            status = "reminder.sampleSaved"
        } catch { status = "reminder.failed" }
    }
}

private extension WallpaperReminder {
    var timeBinding: Date {
        get { time }
        set {
            let values = Calendar.current.dateComponents([.hour, .minute], from: newValue)
            hour = values.hour ?? 8
            minute = values.minute ?? 0
        }
    }
}

@MainActor
struct PresetSettings: View {
    @EnvironmentObject private var model: AppModel
    @State private var name = ""
    @State private var editing: WallpaperPreset?

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                TextField(L.t("presets.name"), text: $name)
                    .textFieldStyle(.roundedBorder).accessibilityIdentifier("presets.name")
                Button(L.t(editing == nil ? "presets.add" : "action.save")) {
                    if let editing { model.renamePreset(editing, to: trimmed) }
                    else { model.addPreset(name: trimmed) }
                    name = ""
                    editing = nil
                }
                .disabled(trimmed.isEmpty)
                .accessibilityIdentifier("presets.add")
                ForEach(model.presets) { preset in
                    HStack {
                        Button(preset.name) { model.applyPreset(preset) }
                        Spacer()
                        Menu {
                            Button(L.t("presets.rename")) { editing = preset; name = preset.name }
                            Button(L.t("presets.update"), systemImage: "arrow.clockwise") {
                                model.updatePreset(preset)
                            }
                            Button(L.t("presets.delete"), role: .destructive) { model.deletePreset(preset) }
                        } label: {
                            Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityLabel(preset.name)
                    }
                }
            }
        }
    }

    private var trimmed: String { String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60)) }
}

@MainActor
struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showAll = false
    @State private var showStats = false
    @State private var share: ExportRequest?
    @State private var exportError = false

    var body: some View {
        SheetFrame(title: L.t("history.title"), closeID: "history.done") {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    if !model.hasPro {
                        Button(L.t("history.full")) {
                            model.requestPremium(.history) { model.consumeSample(.history); showAll = true }
                        }
                        .accessibilityIdentifier("history.full")
                    }
                    Button(L.t("history.stats")) {
                        model.requestPremium(.statistics) { model.consumeSample(.statistics); showStats = true }
                    }
                    .accessibilityIdentifier("history.stats")
                    Button(L.t("history.export")) {
                        model.requestPremium(.report) { prepareReport() }
                    }
                    .accessibilityIdentifier("history.export")
                    if exportError { Text(L.t("export.failed")).font(.footnote) }
                }
            }
            if showStats {
                Card {
                    Chart(weeklyRuns, id: \.date) { bucket in
                        BarMark(x: .value(L.t("history.week"), bucket.date, unit: .weekOfYear),
                                y: .value(L.t("history.days"), bucket.count))
                            .foregroundStyle(Theme.accent)
                    }
                    .frame(height: 150)
                    .accessibilityLabel(L.t("history.stats"))
                }
            }
            if visibleDays.isEmpty { Text(L.t("history.empty")).foregroundStyle(Theme.muted) }
            ForEach(visibleDays.reversed(), id: \.self) { day in
                Card { Label(day.formatted(date: .abbreviated, time: .omitted), systemImage: "checkmark.circle") }
            }
        }
        .exportSheet($share)
        .onChange(of: model.sampleGeneration) { _, _ in showAll = false; showStats = false }
    }

    private var visibleDays: [Date] {
        if model.hasPro || showAll { return model.state.runDays }
        return FreeTier.recentDates(model.state.runDays, now: model.now)
    }

    private struct Week {
        let date: Date
        let count: Int
    }

    private var weeklyRuns: [Week] {
        let calendar = Calendar.current
        let weeks = Dictionary(grouping: model.state.runDays) { day in
            calendar.dateInterval(of: .weekOfYear, for: day)?.start ?? day
        }
        return weeks.map { Week(date: $0.key, count: $0.value.count) }.sorted { $0.date < $1.date }
    }

    private func prepareReport() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = folder.appendingPathComponent("wallpaper-update-history.csv")
        let format = DateFormatter()
        format.calendar = Calendar(identifier: .gregorian)
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        let csv = (["date"] + model.state.runDays.map { format.string(from: $0) }).joined(separator: "\n") + "\n"
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try csv.write(to: url, atomically: true, encoding: .utf8)
            share = ExportRequest(items: [url], feature: .report, temporaryFolder: folder)
            exportError = false
        } catch {
            try? FileManager.default.removeItem(at: folder)
            exportError = true
        }
    }
}

struct ExportRequest: Identifiable {
    let id = UUID()
    let items: [Any]
    let feature: PremiumFeature
    var temporaryFolder: URL?
}

extension View {
    @MainActor
    func exportSheet(_ request: Binding<ExportRequest?>) -> some View {
        modifier(ExportSheet(request: request))
    }
}

@MainActor
private struct ExportSheet: ViewModifier {
    @EnvironmentObject private var model: AppModel
    @Binding var request: ExportRequest?

    func body(content: Content) -> some View {
        content.sheet(item: $request) { item in
            ActivityView(items: item.items) { completed in
                if completed { model.consumeSample(item.feature) }
                if let folder = item.temporaryFolder { try? FileManager.default.removeItem(at: folder) }
                request = nil
            }
            .interactiveDismissDisabled()
        }
    }
}

@MainActor
private struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]
    let completion: (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let view = UIActivityViewController(activityItems: items, applicationActivities: nil)
        view.completionWithItemsHandler = { _, completed, _, _ in
            Task { @MainActor in completion(completed) }
        }
        return view
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
