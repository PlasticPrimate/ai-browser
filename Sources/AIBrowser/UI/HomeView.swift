import SwiftUI

// MARK: - Home page: what each AI costs and how much it's used this month

struct HomeView: View {
    @EnvironmentObject private var model: BrowserModel

    var body: some View {
        // Usage isn't @Published (it ticks constantly), so Home re-reads it every 30 s.
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            ScrollView(.vertical, showsIndicators: false) {
                HomeContent(now: ctx.date)
            }
        }
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
    }
}

/// The page itself, separate from the scroll view so it can be rendered offscreen for checks.
struct HomeContent: View {
    @EnvironmentObject private var model: BrowserModel
    let now: Date

    var body: some View {
        content
            .frame(maxWidth: 920)
            .padding(.horizontal, 32)
            .padding(.top, 56)
            .padding(.bottom, 48)
            .frame(maxWidth: .infinity)
    }

    private var content: some View {
        let rows = model.sites.map { HomeRow(site: $0, model: model, now: now) }
        let maxSeconds = max(rows.map(\.seconds).max() ?? 0, 1)
        let totalPrice = rows.compactMap(\.payingPrice).reduce(0, +)
        let totalSeconds = rows.map(\.seconds).reduce(0, +)

        return VStack(alignment: .leading, spacing: 36) {
            HStack(alignment: .firstTextBaseline) {
                Text("Home")
                    .font(.system(size: 24, weight: .semibold))
                    .tracking(-0.3)
                    .foregroundStyle(Color.white.opacity(0.95))
                Spacer()
                Text(now.formatted(.dateTime.month(.wide)))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.54))
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Subscriptions")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.72))
                    Spacer()
                    Text("Used this month")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.white.opacity(0.54))
                }

                grouped {
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.site.id) { i, row in
                            if i > 0 { divider.padding(.leading, 66) }
                            HomeRowView(row: row, fraction: row.seconds / maxSeconds) {
                                model.sheet = .plan(row.site)
                            }
                        }
                        divider.padding(.horizontal, 20)
                        totalRow(price: totalPrice, seconds: totalSeconds)
                    }
                }

                Text("Hours are counted inside AI Browser. Exact usage from each company is coming later.")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.white.opacity(0.54))
                    .padding(.leading, 2)
            }
        }
    }

    // MARK: Pieces

    private func totalRow(price: Double, seconds: Double) -> some View {
        HStack(spacing: 14) {
            Text("Total")
                .font(.system(size: 17, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(HomeFormat.duration(seconds))
                .font(.system(size: 14))
                .monospacedDigit()
                .foregroundStyle(Color.white.opacity(0.86))
                .frame(width: HomeRowView.usageWidth, alignment: .leading)
            VStack(alignment: .trailing, spacing: 3) {
                Text(HomeFormat.money(price))
                    .font(.system(size: 17, weight: .semibold))
                Text("\(HomeFormat.money(price * 12)) a year")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.white.opacity(0.54))
            }
            .monospacedDigit()
            .frame(width: HomeRowView.priceWidth, alignment: .trailing)
            Color.clear.frame(width: HomeRowView.editWidth, height: 1)
        }
        .foregroundStyle(Color.white.opacity(0.93))
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
    }

    private var divider: some View {
        Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
    }

    private func grouped<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return content()
            .background(shape.fill(Color.white.opacity(0.025)))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
    }
}

// MARK: - One AI's numbers

@MainActor
struct HomeRow {
    let site: AISite
    let plan: AIPlan?
    let seconds: Double
    /// Price counted in the total; nil when cancelled, covered by another plan, or no plan.
    let payingPrice: Double?
    let costPerHour: Double?
    let detail: String
    let priceLabel: String
    let priceIsMuted: Bool
    let rateLabel: String

    init(site: AISite, model: BrowserModel, now: Date) {
        self.site = site
        let plan = model.plan(for: site)
        self.plan = plan
        seconds = model.usage.seconds(for: site.id, in: now)

        let payer = plan?.includedIn.flatMap { id in model.sites.first { $0.id == id } }
        if let plan, !plan.cancelled, plan.includedIn == nil, plan.monthlyPrice > 0 {
            payingPrice = plan.monthlyPrice
            // A shared plan's price is spread over every AI it covers.
            let covered = model.sites.filter { model.plan(for: $0)?.includedIn == site.id }
            let hours = (seconds + covered.reduce(0) { $0 + model.usage.seconds(for: $1.id, in: now) }) / 3600
            costPerHour = hours >= 0.25 ? plan.monthlyPrice / hours : nil
        } else {
            payingPrice = nil
            costPerHour = nil
        }

        if let plan, let payer, plan.includedIn != nil {
            let payerPlan = model.plan(for: payer)?.name ?? ""
            detail = "Part of \(payerPlan.isEmpty ? payer.name + "'s plan" : payerPlan)"
            priceLabel = "Included"
            priceIsMuted = true
            rateLabel = "shared"
        } else if let plan, plan.cancelled {
            detail = plan.name.isEmpty ? "Cancelled" : "\(plan.name) · cancelled"
            priceLabel = "Free"
            priceIsMuted = true
            rateLabel = "no plan"
        } else if let plan, plan.monthlyPrice > 0 {
            var d = plan.name.isEmpty ? "Monthly" : plan.name
            if let next = plan.nextRenewal(after: now) {
                d += " · renews \(next.formatted(.dateTime.day().month(.abbreviated)))"
            }
            detail = d
            priceLabel = HomeFormat.money(plan.monthlyPrice)
            priceIsMuted = false
            rateLabel = costPerHour.map { "\(HomeFormat.money($0)) / h" } ?? "—"
        } else {
            detail = "No plan added"
            priceLabel = "—"
            priceIsMuted = true
            rateLabel = ""
        }
    }
}

struct HomeRowView: View {
    static let usageWidth: CGFloat = 260
    static let priceWidth: CGFloat = 130
    static let editWidth: CGFloat = 56

    let row: HomeRow
    let fraction: Double
    let onEdit: () -> Void
    @ViewState private var hovered = false

    var body: some View {
        HStack(spacing: 14) {
            FaviconView(site: row.site, size: 32)
                .transaction { $0.animation = nil }

            VStack(alignment: .leading, spacing: 3) {
                Text(row.site.name)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.93))
                    .lineLimit(1)
                Text(row.detail)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.white.opacity(0.54))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 8) {
                Text(row.seconds > 0 ? HomeFormat.duration(row.seconds) : "Not used yet")
                    .font(.system(size: 14))
                    .monospacedDigit()
                    .foregroundStyle(Color.white.opacity(row.seconds > 0 ? 0.86 : 0.54))
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.05))
                        Capsule()
                            .fill(row.site.accent.primary)
                            .opacity(0.8)
                            .frame(width: row.seconds > 0 ? max(3, geo.size.width * fraction) : 0)
                    }
                }
                .frame(height: 6)
            }
            .frame(width: Self.usageWidth)

            VStack(alignment: .trailing, spacing: 3) {
                Text(row.priceLabel)
                    .font(.system(size: 17))
                    .foregroundStyle(Color.white.opacity(row.priceIsMuted ? 0.54 : 0.86))
                Text(row.rateLabel)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.white.opacity(0.54))
            }
            .monospacedDigit()
            .frame(width: Self.priceWidth, alignment: .trailing)

            HomeTextButton(title: "Edit", accessibilityLabel: "Edit \(row.site.name) plan", action: onEdit)
                .frame(width: Self.editWidth, alignment: .trailing)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(hovered ? Color.white.opacity(0.045) : .clear)
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovered = h } }
    }
}

private struct HomeTextButton: View {
    let title: String
    let accessibilityLabel: String
    let action: () -> Void
    @ViewState private var hovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.white.opacity(hovered ? 0.95 : 0.62))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(hovered ? Color.white.opacity(0.09) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .onHover { hovered = $0 }
    }
}

enum HomeFormat {
    static var currencyCode: String { Locale.current.currency?.identifier ?? "USD" }

    static func money(_ value: Double) -> String {
        value.formatted(.currency(code: currencyCode))
    }

    /// "20 h 15 m", "40 m", "< 1 m"
    static func duration(_ seconds: Double) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 1 { return seconds > 0 ? "< 1 m" : "0 m" }
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) m" }
        return String(format: "%d h %02d m", h, m)
    }
}

// MARK: - Rail tile

struct HomeRailButton: View {
    @EnvironmentObject private var model: BrowserModel
    @ViewState private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous)
        let active = model.showingHome
        Button { model.showHome() } label: {
            Image(systemName: active ? "house.fill" : "house")
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(Color.white.opacity(active ? 0.92 : (hovering ? 0.88 : 0.44)))
                .frame(width: Theme.tileWidth, height: Theme.tileHeight)
                .background(
                    shape.fill(active ? Theme.card.opacity(0.92) : (hovering ? Theme.hover : .clear))
                        .overlay(shape.fill(LinearGradient(colors: [.white.opacity(active ? 0.09 : 0), .clear],
                                                           startPoint: .top, endPoint: .bottom)))
                        .overlay(shape.strokeBorder(active ? Color.white.opacity(0.16) : (hovering ? Theme.hairline : .clear),
                                                    lineWidth: 1))
                )
                .frame(width: Theme.railWidth, height: Theme.tileHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .onHover { h in withAnimation(Theme.snappy) { hovering = h } }
        .animation(.easeOut(duration: 0.14), value: active)
        .help("Home   ⇧⌘0")
    }
}

// MARK: - Plan editor sheet

struct PlanEditor: View {
    @EnvironmentObject private var model: BrowserModel
    @Environment(\.dismiss) private var dismiss
    let site: AISite

    @ViewState private var paidBy: UUID?          // nil = its own plan
    @ViewState private var name = ""
    @ViewState private var price: Double = 0
    @ViewState private var renewalDay = 0         // 0 = not set
    @ViewState private var cancelled = false

    /// AIs this one could be covered by: any other AI that isn't itself covered by someone else.
    private var payers: [AISite] {
        model.sites.filter { $0.id != site.id && model.plan(for: $0)?.includedIn == nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                FaviconView(site: site, size: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(site.name) plan")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Only you see this. It stays on this Mac.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textDim)
                }
            }

            field("Paid through") {
                Picker("Paid through", selection: $paidBy) {
                    Text("Its own plan").tag(UUID?.none)
                    ForEach(payers) { p in
                        Text("\(p.name)'s plan").tag(UUID?.some(p.id))
                    }
                }
                .labelsHidden()
            }

            if paidBy == nil {
                field("Plan name") {
                    TextField("Pro", text: $name)
                }
                HStack(spacing: 12) {
                    field("Monthly price") {
                        TextField("20", value: $price, format: .number.precision(.fractionLength(0...2)))
                    }
                    field("Renews on day") {
                        Picker("Renews on day", selection: $renewalDay) {
                            Text("Not set").tag(0)
                            ForEach(1...31, id: \.self) { Text("\($0)").tag($0) }
                        }
                        .labelsHidden()
                    }
                }
                Toggle("Cancelled", isOn: $cancelled)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
            }

            HStack {
                if model.plan(for: site) != nil {
                    Button("Remove Plan", role: .destructive) {
                        model.plans.removeValue(forKey: site.id)
                        dismiss()
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(22)
        .frame(width: 400)
        .background(Theme.frame)
        .preferredColorScheme(.dark)
        .onAppear {
            guard let p = model.plan(for: site) else { return }
            paidBy = p.includedIn
            name = p.name
            price = p.monthlyPrice
            renewalDay = p.renewalDay ?? 0
            cancelled = p.cancelled
        }
    }

    private func field<C: View>(_ label: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.textDim)
            content()
        }
    }

    private func save() {
        var plan = AIPlan()
        if let paidBy {
            plan.includedIn = paidBy
        } else {
            plan.name = name.trimmingCharacters(in: .whitespaces)
            plan.monthlyPrice = max(0, price)
            plan.renewalDay = renewalDay == 0 ? nil : renewalDay
            plan.cancelled = cancelled
        }
        model.plans[site.id] = plan
        // Nothing else may point at this AI once it's covered by another plan.
        if paidBy != nil {
            for (id, p) in model.plans where p.includedIn == site.id { model.plans[id]?.includedIn = paidBy }
        }
        dismiss()
    }
}
