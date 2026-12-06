import StoreKit
import SwiftUI

extension View {
    @MainActor
    func premiumAccess(active: Bool = true) -> some View {
        modifier(PremiumAccess(active: active))
    }
}

@MainActor
private struct PremiumAccess: ViewModifier {
    @EnvironmentObject private var model: AppModel
    let active: Bool

    func body(content: Content) -> some View {
        content
            .alert(L.t("sample.title"), isPresented: binding(\.showSamplePrompt)) {
                Button(L.t("sample.continue")) { model.confirmSample() }
                Button(L.t("action.cancel"), role: .cancel) { model.cancelSample() }
            } message: {
                Text(L.t("sample.message"))
            }
            .sheet(isPresented: binding(\.showPremiumPaywall)) {
                PaywallView(purchases: model.purchases)
            }
    }

    private func binding(_ key: ReferenceWritableKeyPath<AppModel, Bool>) -> Binding<Bool> {
        Binding(get: { active && model[keyPath: key] }, set: { if active { model[keyPath: key] = $0 } })
    }
}

struct PremiumHero: View {
    let compact: Bool

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L.t("pro.title")).font(compact ? .headline : .title2.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(compact ? "settings.pro.title" : "paywall.title")
                Text(L.t(compact ? "pro.oneTime" : "pro.subtitle"))
                    .font(.subheadline).foregroundStyle(.white.opacity(0.84))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if compact {
                Image(systemName: "chevron.right").font(.footnote.bold()).accessibilityHidden(true)
            } else {
                lockScreen
            }
        }
        .padding(compact ? 15 : 20)
        .foregroundStyle(.white)
        .background(
            LinearGradient(colors: [Theme.accent, Color(red: 0.24, green: 0.35, blue: 0.31)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 20)
        )
    }

    private var lockScreen: some View {
        VStack(spacing: 7) {
            Capsule().fill(.white.opacity(0.32)).frame(width: 18, height: 3)
            Image(systemName: "lock.fill").font(.caption2)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(5), spacing: 4), count: 5), spacing: 4) {
                ForEach(0..<15) { index in
                    Circle().fill(index == 7 ? Theme.coral : .white.opacity(0.65)).frame(width: 5, height: 5)
                }
            }
        }
        .frame(width: 64, height: 87)
        .background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.white.opacity(0.35)))
        .rotationEffect(.degrees(9))
        .accessibilityHidden(true)
    }
}

@MainActor
struct PaywallView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var purchases: Purchases
    var close: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button(action: finish) {
                    Label(L.t("pro.continueFree"), systemImage: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("paywall.close")
            }
            .padding(.horizontal, 20)

            ScrollView {
                VStack(spacing: 16) {
                    PremiumHero(compact: false)
                    if model.legacyDaysLeft > 0 {
                        Text(L.f("legacy.remaining", model.legacyDaysLeft)).font(.footnote)
                    }
                    Card {
                        VStack(alignment: .leading, spacing: 13) {
                            benefit("pro.looks", icon: "calendar", color: Color(red: 0.65, green: 0.25, blue: 0.17))
                            benefit("pro.customize", icon: "photo", color: Color(red: 0.19, green: 0.42, blue: 0.32))
                            benefit("pro.archive", icon: "chart.bar.xaxis", color: Color(red: 0.25, green: 0.35, blue: 0.54))
                            benefit("pro.export", icon: "square.and.arrow.up", color: Color(red: 0.50, green: 0.36, blue: 0.15))
                            benefit("pro.organize", icon: "bell.badge", color: Color(red: 0.27, green: 0.40, blue: 0.36))
                        }
                    }
                    .shadow(color: .black.opacity(0.07), radius: 12, y: 4)
                    comparison
                }
                .padding(.horizontal, 18).padding(.bottom, 16)
            }
            purchaseControls
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.paper.ignoresSafeArea())
        .tint(Theme.accent)
        .task { await purchases.loadProducts() }
    }

    private var purchaseControls: some View {
        VStack(spacing: 5) {
            if let status = purchases.error {
                Text(L.t(status)).font(.footnote).foregroundStyle(Theme.muted)
            }
            Button {
                Task {
                    await purchases.purchasePremium(model: model)
                    if model.entitlement.purchasedPro { finish() }
                }
            } label: {
                VStack(spacing: 2) {
                    HStack(spacing: 7) {
                        Image(systemName: "lock.open.fill").accessibilityHidden(true)
                        Text(L.t("pro.buy")).font(.headline)
                        if let price = purchases.premiumProduct?.displayPrice ?? testPrice {
                            Text(price).font(.headline).accessibilityIdentifier("paywall.price")
                        }
                        if purchases.busy { ProgressView().tint(.white) }
                    }
                    Text(L.t("pro.oneTime")).font(.caption.weight(.medium))
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 52)
                .padding(.vertical, 3)
                .foregroundStyle(.white)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .disabled(purchases.busy || model.entitlement.purchasedPro)
            .accessibilityIdentifier("paywall.buy")

            Text(L.t("pro.noRecurring")).font(.caption).foregroundStyle(Theme.muted)
            Button(L.t("pro.restore")) {
                Task {
                    await purchases.restore(model: model)
                    if model.entitlement.purchasedPro { finish() }
                }
            }
            .disabled(purchases.busy)
            .frame(minHeight: 44)
            .accessibilityIdentifier("paywall.restore")
        }
        .padding(.horizontal, 18).padding(.top, 6)
        .background(Theme.paper)
    }

    private var testPrice: String? { Launch.testFlag("-sheet-paywall") ? "$2.99" : nil }

    private var comparison: some View {
        Card {
            Grid(alignment: .leading, horizontalSpacing: 9, verticalSpacing: 8) {
                GridRow {
                    Text(L.t("pro.compare")).fontWeight(.bold)
                    Text(L.t("pro.freeTier")).fontWeight(.semibold)
                    Text(L.t("pro.premiumTier")).fontWeight(.semibold)
                }
                Divider().gridCellUnsizedAxes(.horizontal)
                comparisonRow("pro.row.wall", free: "pro.cell.month", paid: "pro.cell.allStyles")
                comparisonRow("presets.title", free: "pro.cell.three", paid: "pro.cell.unlimited")
                comparisonRow("history.title", free: "pro.cell.recent", paid: "pro.cell.full")
                comparisonRow("reminder.title", free: "pro.cell.daily", paid: "pro.cell.early")
            }.font(.caption)
        }
    }

    private func comparisonRow(_ key: String, free: String, paid: String) -> some View {
        GridRow {
            Text(L.t(key)).foregroundStyle(Theme.muted)
            Text(L.t(free))
            Text(L.t(paid)).fontWeight(.semibold)
        }
    }

    private func benefit(_ key: String, icon: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                .frame(width: 38, height: 38)
                .foregroundStyle(color).background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 11))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(L.t(key)).font(.subheadline.bold())
                Text(L.t(key + ".detail")).font(.caption).foregroundStyle(Theme.muted)
            }.fixedSize(horizontal: false, vertical: true)
        }
    }

    private func finish() {
        if let close { close() }
        else { dismiss() }
    }
}
