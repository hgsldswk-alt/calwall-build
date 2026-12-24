import PhotosUI
import SwiftUI

@MainActor
struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var photoItem: PhotosPickerItem?
    @State private var showTune = false
    @State private var showPhotoPicker = false
    @State private var showMemo = false

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(L.t("app.name")).font(.headline)
                Spacer()
                Button(L.t("share.open")) { model.sheet = .share }.accessibilityIdentifier("home.share")
                    .frame(minWidth: 44, minHeight: 44)
                Button { model.sheet = .settings } label: { Image(systemName: "gearshape") }
                    .frame(minWidth: 44, minHeight: 44).accessibilityLabel(L.t("settings.title")).accessibilityIdentifier("home.settings")
            }
            .foregroundStyle(Theme.accent).font(.subheadline.weight(.semibold))

            Button {
                if showTune { showTune = false }
                else { model.openLayout { showTune = true } }
            } label: {
                WallPreview(input: model.input, points: model.screenPoints)
                    .frame(maxHeight: .infinity)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home.preview")
            .accessibilityHint(L.t("a11y.tune"))

            Text(L.t("home.zoneHint")).font(.caption).foregroundStyle(Theme.muted)

            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(WallStyle.allCases) { s in
                        ChipButton(title: L.t("style." + s.rawValue), on: model.effectiveConfig.style == s,
                                   id: "style." + s.rawValue, locked: s.isPro && !model.hasPro) { model.choose(s) }
                            .fixedSize()
                    }
                    ChipButton(title: model.effectiveConfig.memo == nil ? L.t("memo.add") : L.t("memo.on"),
                               on: model.effectiveConfig.memo != nil, id: "home.memo") { showMemo = true }
                        .fixedSize()
                }
            }
            .scrollIndicators(.hidden)

            if showTune { TunePanel().transition(.move(edge: .bottom).combined(with: .opacity)) }

            HStack(spacing: 8) {
                Menu {
                    ForEach(WallTint.allCases) { t in
                        Button(L.t("tint." + t.rawValue)) { model.useSolid(t) }
                    }
                } label: {
                    label(model.effectiveConfig.usePhoto ? L.t("bg.photoOn") : L.t("bg.title"), on: model.effectiveConfig.usePhoto)
                }
                .accessibilityIdentifier("home.background")
                Button {
                    model.requestPremium(.photo) { showPhotoPicker = true }
                } label: {
                    Image(systemName: "photo").font(.body.weight(.semibold)).frame(width: 50, height: 46)
                        .foregroundStyle(Theme.accent).background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L.t("bg.pick")).accessibilityIdentifier("home.photo")
                .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
                Button { Task { await model.toggleEvents() } } label: {
                    label(model.effectiveConfig.showEvents ? L.t("events.on") : L.t("events.show"), on: model.effectiveConfig.showEvents)
                }
                .buttonStyle(.plain).accessibilityIdentifier("home.events")
            }

            PrimaryButton(title: L.t("auto.open"), id: "home.auto") { model.sheet = .guide }
            if let last = model.state.lastRun {
                Button { model.sheet = .history } label: {
                    Label(L.f("auto.last", last.formatted(date: .abbreviated, time: .shortened), model.streak),
                          systemImage: "clock.arrow.circlepath")
                }
                .font(.caption).foregroundStyle(Theme.accent).accessibilityIdentifier("home.lastRun")
            }
            if model.legacyDaysLeft > 0 {
                Text(L.f("legacy.remaining", model.legacyDaysLeft))
                    .font(.caption).foregroundStyle(Theme.muted).accessibilityIdentifier("home.trial")
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 8)
        .background(Theme.paper.ignoresSafeArea())
        .animation(.snappy, value: showTune)
        .premiumAccess(active: model.sheet == nil && model.milestone == nil)
        .onChange(of: model.sampleGeneration) { _, _ in showTune = false }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    model.setPhoto(image)
                } else { model.notice = L.t("photo.failed") }
                photoItem = nil
            }
        }
        .sheet(item: $model.sheet) { sheet in
            Group {
                switch sheet {
                case .guide: GuideView()
                case .share: ShareSheetView()
                case .paywall: PaywallView(purchases: model.purchases)
                case .settings: SettingsView()
                case .history: HistoryView()
                }
            }
            .premiumAccess(active: sheet != .paywall)
        }
        .sheet(isPresented: $showMemo) { MemoEditor(initial: model.effectiveConfig.memo ?? "") }
        .sheet(item: Binding(get: { model.milestone.map(MilestoneBox.init) }, set: { _ in model.milestone = nil })) { box in
            MilestoneView(days: box.days)
        }
        .overlay(alignment: .top) {
            if model.sheet == nil { NoticeBanner() }
        }
        .tint(Theme.accent)
    }

    private func label(_ text: String, on: Bool) -> some View {
        Text(text).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, minHeight: 46)
            .foregroundStyle(on ? Theme.accent : Theme.ink)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(on ? Theme.accent : Theme.line, lineWidth: on ? 2 : 1))
    }
}

@MainActor
struct MemoEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @FocusState private var focused: Bool
    init(initial: String) { _text = State(initialValue: initial) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                TextField(L.t("memo.placeholder"), text: $text, axis: .vertical)
                    .lineLimit(WallConfig.memoMaxLines, reservesSpace: true)
                    .font(.title3.weight(.semibold)).focused($focused)
                    .padding(12).background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
                    .accessibilityIdentifier("memo.field")
                Text(L.t("memo.hint")).font(.caption).foregroundStyle(Theme.muted)
                if model.effectiveConfig.memo != nil {
                    Button(L.t("memo.clear"), role: .destructive) { model.setMemo(""); dismiss() }
                        .frame(minHeight: 44).accessibilityIdentifier("memo.clear")
                }
                Spacer()
            }
            .padding(18)
            .background(Theme.paper.ignoresSafeArea())
            .navigationTitle(L.t("memo.title")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L.t("action.cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("action.save")) { model.setMemo(text); dismiss() }.accessibilityIdentifier("memo.save")
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium])
        .tint(Theme.accent)
    }
}

struct MilestoneBox: Identifiable { let days: Int; var id: Int { days } }

@MainActor
struct TunePanel: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        VStack(spacing: 6) {
            if model.effectiveConfig.style == .month {
                Picker(L.t("tune.range"), selection: Binding(get: { model.effectiveConfig.range }, set: { v in model.editLayout { $0.range = v } })) {
                    ForEach(WallRange.allCases) { Text(L.t("range." + $0.rawValue)).tag($0) }
                }.pickerStyle(.segmented).accessibilityIdentifier("tune.range")
            }
            Toggle(L.t("tune.gray"), isOn: Binding(get: { model.effectiveConfig.grayPast }, set: { v in model.editLayout { $0.grayPast = v } }))
                .accessibilityIdentifier("tune.gray")
            Picker(L.t("tune.position"), selection: Binding(get: { model.effectiveConfig.position }, set: { v in model.editLayout { $0.position = v } })) {
                ForEach(WallPosition.allCases) { Text(L.t("position." + $0.rawValue)).tag($0) }
            }.pickerStyle(.segmented).accessibilityIdentifier("tune.position")
            Picker(L.t("tune.font"), selection: Binding(get: { model.effectiveConfig.font ?? .standard },
                                                       set: { v in model.editLayout { $0.font = v == .standard ? nil : v } })) {
                ForEach(WallFont.allCases) { Text(L.t("font." + $0.rawValue)).tag($0) }
            }
            .accessibilityIdentifier("tune.font")
            ColorPicker(L.t("tune.color"), selection: Binding(get: {
                if let hex = model.effectiveConfig.customHex, let (r, g, b) = HexColor.rgb(hex) { return Color(red: r, green: g, blue: b) }
                return WallPalette.of(model.effectiveConfig.tint).background
            }, set: { color in
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
                model.setCustomColor(HexColor.hex(r: Double(r), g: Double(g), b: Double(b)))
            }), supportsOpacity: false)
            .accessibilityIdentifier("tune.color")
            if model.effectiveConfig.usePhoto {
                Toggle(L.t("tune.avoid"), isOn: Binding(get: { model.effectiveConfig.avoidSubject != false }, set: { v in
                    model.editLayout { $0.avoidSubject = v ? nil : false }
                    if v { model.placeAwayFromSubject() }
                }))
                .accessibilityIdentifier("tune.avoid")
            }
            HStack {
                Image(systemName: "textformat.size.smaller")
                Slider(value: Binding(get: { model.effectiveConfig.textScale }, set: { v in model.editLayout { $0.textScale = v } }), in: 0.8...1.4, step: 0.1)
                    .accessibilityLabel(L.t("tune.size")).accessibilityIdentifier("tune.size")
                Image(systemName: "textformat.size.larger")
            }.foregroundStyle(Theme.muted)
        }
        .font(.subheadline)
        .padding(12).background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.line))
    }
}
