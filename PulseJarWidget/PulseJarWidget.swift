import AppIntents
import SwiftUI
import WidgetKit

@main
struct PulseJarWidgets: WidgetBundle {
    var body: some Widget {
        AccountWidget()
    }
}

struct AccountWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "AccountWidget", intent: ChooseAccountIntent.self, provider: AccountProvider()) { entry in
            AccountWidgetView(entry: entry)
                .containerBackground(Palette.night, for: .widget)
        }
        .configurationDisplayName("Account")
        .description("An account's balance, and what came in and went out this month.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Choosing the account

struct AccountEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Account"
    static var defaultQuery = AccountQuery()

    let id: UUID
    let name: String
    let currency: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(currency)")
    }

    init(_ summary: WidgetSnapshot.AccountSummary) {
        id = summary.id
        name = summary.name
        currency = summary.currency
    }
}

struct AccountQuery: EntityQuery {
    private var all: [AccountEntity] {
        (WidgetStore.load()?.accounts ?? []).map(AccountEntity.init)
    }

    func entities(for identifiers: [UUID]) async throws -> [AccountEntity] {
        all.filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [AccountEntity] {
        all
    }
}

struct ChooseAccountIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Choose Account"
    static var description = IntentDescription("Choose which account the widget shows.")

    /// Empty shows the first account.
    @Parameter(title: "Account")
    var account: AccountEntity?

    @Parameter(title: "Hide amounts", default: false)
    var hidesAmounts: Bool
}

// MARK: - Timeline

struct AccountTimelineEntry: TimelineEntry {
    var date: Date
    var account: WidgetSnapshot.AccountSummary?
    var hidesAmounts = false
}

struct AccountProvider: AppIntentTimelineProvider {
    private static let sample = WidgetSnapshot.AccountSummary(
        id: UUID(), name: "Bank", icon: "building.columns", currency: "JOD",
        balanceMinor: 564_350, monthInMinor: 500_000, monthOutMinor: 82_750
    )

    func placeholder(in context: Context) -> AccountTimelineEntry {
        AccountTimelineEntry(date: .now, account: Self.sample)
    }

    func snapshot(for configuration: ChooseAccountIntent, in context: Context) async -> AccountTimelineEntry {
        var entry = entry(for: configuration, at: .now)
        if context.isPreview, entry.account == nil {
            entry.account = Self.sample
        }
        return entry
    }

    func timeline(for configuration: ChooseAccountIntent, in context: Context) async -> Timeline<AccountTimelineEntry> {
        // The app reloads the widget when something changes. On its own it only has to start a new month.
        let nextMonth = Calendar.current.dateInterval(of: .month, for: .now)?.end ?? .now.addingTimeInterval(86_400)
        return Timeline(
            entries: [entry(for: configuration, at: .now), entry(for: configuration, at: nextMonth)],
            policy: .after(nextMonth)
        )
    }

    private func entry(for configuration: ChooseAccountIntent, at date: Date) -> AccountTimelineEntry {
        guard let snapshot = WidgetStore.load() else {
            return AccountTimelineEntry(date: date)
        }
        // A chosen account that was deleted or hidden shows nothing, rather than another account's money.
        var account = configuration.account.map { chosen in snapshot.accounts.first { $0.id == chosen.id } } ?? snapshot.accounts.first
        if !Calendar.current.isDate(snapshot.monthStart, equalTo: date, toGranularity: .month) {
            account?.monthInMinor = 0
            account?.monthOutMinor = 0
        }
        return AccountTimelineEntry(date: date, account: account, hidesAmounts: configuration.hidesAmounts)
    }
}

// MARK: - View

private enum Palette {
    static let night = Color(red: 0x13 / 255, green: 0x20 / 255, blue: 0x2E / 255)
    static let cream = Color(red: 0xF3 / 255, green: 0xE9 / 255, blue: 0xDC / 255)
    static let clay = Color(red: 0xE2 / 255, green: 0x7B / 255, blue: 0x50 / 255)
    static let green = Color(red: 0x9B / 255, green: 0xD8 / 255, blue: 0xA9 / 255)
}

struct AccountWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: AccountTimelineEntry

    var body: some View {
        if let account = entry.account {
            VStack(alignment: .leading, spacing: 4) {
                Label(account.name, systemImage: account.icon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.cream.opacity(0.75))
                    .lineLimit(1)

                Spacer(minLength: 0)

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(amount(account.balanceMinor))
                        .font(.system(size: family == .systemSmall ? 24 : 32, weight: .bold, design: .rounded))
                    Text(account.currency)
                        .font(.caption2.weight(.semibold))
                        .opacity(0.7)
                }
                .foregroundStyle(Palette.cream)
                .lineLimit(1)
                .minimumScaleFactor(0.5)

                Spacer(minLength: 0)

                let layout = family == .systemSmall ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 20))
                layout {
                    flow("arrow.down.left", label: "In", account.monthInMinor, color: Palette.green)
                    flow("arrow.up.right", label: "Out", account.monthOutMinor, color: Palette.clay)
                }
                if family != .systemSmall {
                    Text(entry.date.formatted(.dateTime.month(.wide)))
                        .font(.caption2)
                        .foregroundStyle(Palette.cream.opacity(0.6))
                }
            }
            .monospacedDigit()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "building.columns")
                    .foregroundStyle(Palette.clay)
                Text("Open PulseJar, then choose an account by holding this widget.")
                    .font(.caption)
                    .foregroundStyle(Palette.cream)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func flow(_ icon: String, label: String, _ minor: Int64, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .bold))
            Text(amount(minor))
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .foregroundStyle(color)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) this month \(amount(minor))")
    }

    private func amount(_ minor: Int64) -> String {
        entry.hidesAmounts ? "•••" : (Decimal(minor) / 1000).formatted(.number.precision(.fractionLength(3)))
    }
}
