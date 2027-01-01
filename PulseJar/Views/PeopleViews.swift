import SwiftData
import SwiftUI

struct PeopleView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Person.name) private var people: [Person]
    @Query private var entries: [LedgerEntry]
    @Query(sort: [SortDescriptor(\Account.sortOrder), SortDescriptor(\Account.createdAt)]) private var accounts: [Account]
    @State private var adding = false
    @State private var newName = ""
    @State private var settling: SettleRequest?

    private var balances: [PersistentIdentifier: [CurrencyAmount]] {
        Dictionary(uniqueKeysWithValues: people.map { ($0.persistentModelID, Ledger.debtBalances(of: $0, in: entries)) })
    }

    var body: some View {
        let balances = balances
        let all = balances.values.flatMap { $0 }
        let owedToYou = Money.totals(all.filter { $0.amount > 0 })
        let youOwe = Money.totals(all.filter { $0.amount < 0 }.map { CurrencyAmount(currency: $0.currency, amount: -$0.amount) })
        let largest = balances.mapValues { $0.map { abs($0.amount) }.max() ?? 0 }
        let open = people
            .filter { (largest[$0.persistentModelID] ?? 0) != 0 }
            .sorted { (largest[$0.persistentModelID] ?? 0) > (largest[$1.persistentModelID] ?? 0) }
        let settled = people.filter { (largest[$0.persistentModelID] ?? 0) == 0 }

        List {
            if !people.isEmpty {
                Section {
                    HStack(spacing: 10) {
                        totalTile("They owe you", amounts: owedToYou, color: Theme.positive)
                        totalTile("You owe", amounts: youOwe, color: Theme.accent)
                    }
                    .listRowInsets(EdgeInsets())
                }
                .listRowBackground(Color.clear)
            }

            if !open.isEmpty {
                Section("Open") {
                    ForEach(open) { person in
                        let open = balances[person.persistentModelID] ?? []
                        NavigationLink {
                            PersonDetailView(person: person)
                        } label: {
                            PersonRow(person: person, balances: open, openedAt: Ledger.debtOpenedAt(for: person, in: entries))
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            ForEach(open) { balance in
                                Button {
                                    settling = SettleRequest(person: person, balance: balance)
                                } label: {
                                    Label(open.count > 1 ? "Settle \(balance.currency)" : "Settle up", systemImage: "checkmark.circle")
                                }
                                .tint(Theme.positive)
                            }
                        }
                    }
                }
                .cardRows()
            }

            if !settled.isEmpty {
                Section("Settled") {
                    ForEach(settled) { person in
                        NavigationLink {
                            PersonDetailView(person: person)
                        } label: {
                            PersonRow(person: person, balances: [], openedAt: nil)
                        }
                    }
                }
                .cardRows()
            }
        }
        .themedBackground()
        .overlay {
            if people.isEmpty {
                BrandEmptyState(
                    title: "No people yet",
                    message: "People are added when you review a CliQ transfer as money lent or borrowed, or with +."
                )
            }
        }
        .navigationTitle("People")
        .toolbar {
            Button {
                newName = ""
                adding = true
            } label: {
                Image(systemName: "plus")
            }
            .accessibilityLabel("Add person")
        }
        .settleUpDialog($settling, accounts: accounts, context: context)
        .alert("New person", isPresented: $adding) {
            TextField("Name", text: $newName)
            Button("Add") {
                guard !newName.trimmed.isEmpty else {
                    return
                }
                context.insert(Person(name: newName.trimmed))
                try? context.save()
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func totalTile(_ title: String, amounts: [CurrencyAmount], color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            if amounts.isEmpty {
                MoneyText(amount: 0, size: 20, weight: .bold)
                    .foregroundStyle(.secondary)
            }
            ForEach(amounts) { item in
                MoneyText(
                    amount: item.amount,
                    showsCurrency: item.currency != Money.defaultCurrency,
                    currency: item.currency,
                    size: 20,
                    weight: .bold
                )
                .foregroundStyle(color)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct PersonRow: View {
    let person: Person
    /// Open amounts, one per currency. Empty when settled.
    let balances: [CurrencyAmount]
    let openedAt: Date?

    private var initials: String {
        let words = person.name.split(separator: " ").prefix(2)
        let letters = words.compactMap(\.first).map { String($0).uppercased() }.joined()
        return letters.isEmpty ? "?" : letters
    }

    private var caption: String {
        let owesYou = balances.contains { $0.amount > 0 }
        let youOwe = balances.contains { $0.amount < 0 }
        let direction = owesYou && youOwe ? "You owe each other" : owesYou ? "Owes you" : youOwe ? "You owe" : "Settled"
        guard !balances.isEmpty, let openedAt else {
            return direction
        }
        return "\(direction) · since \(openedAt.formatted(.dateTime.day().month(.abbreviated)))"
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(initials)
                .font(.caption.weight(.bold))
                .foregroundStyle(balances.isEmpty ? Color.secondary : Brand.night)
                .frame(width: 36, height: 36)
                .background(balances.isEmpty ? Theme.neutralSoft : (balances[0].amount > 0 ? Brand.sand : Brand.blend), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(person.name)
                    .lineLimit(1)
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                ForEach(balances) { balance in
                    MoneyText(amount: abs(balance.amount), showsCurrency: balance.currency != Money.defaultCurrency, currency: balance.currency)
                        .foregroundStyle(Ledger.debtColor(balance.amount))
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Who to settle with, and how much is open.
struct SettleRequest: Identifiable {
    let person: Person
    let balance: CurrencyAmount
    var id: String { "\(person.id)-\(balance.currency)" }
}

extension View {
    /// Asks which account the repayment went through, then records it.
    func settleUpDialog(_ request: Binding<SettleRequest?>, accounts: [Account], context: ModelContext) -> some View {
        confirmationDialog(
            request.wrappedValue.map { $0.balance.amount > 0 ? "Where did \($0.person.name) pay you?" : "How did you pay \($0.person.name)?" } ?? "",
            isPresented: Binding(get: { request.wrappedValue != nil }, set: { if !$0 { request.wrappedValue = nil } }),
            titleVisibility: .visible,
            presenting: request.wrappedValue
        ) { item in
            ForEach(accounts.filter { !$0.isArchived && $0.currency == item.balance.currency }) { account in
                Button(account.name) {
                    Ledger.settleUp(item.person, balance: item.balance, account: account, context: context)
                    Haptics.success()
                    request.wrappedValue = nil
                }
            }
        } message: { item in
            if accounts.contains(where: { !$0.isArchived && $0.currency == item.balance.currency }) {
                Text("Records \(abs(item.balance.amount).money(item.balance.currency)) \(item.balance.amount > 0 ? "received" : "paid"), so the balance is settled.")
            } else {
                Text("You have no account in \(item.balance.currency). Add one on Home first.")
            }
        }
    }
}

struct PersonDetailView: View {
    @Bindable var person: Person

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \LedgerEntry.date, order: .reverse) private var entries: [LedgerEntry]
    @Query(sort: [SortDescriptor(\Account.sortOrder), SortDescriptor(\Account.createdAt)]) private var accounts: [Account]
    @State private var confirmingDelete = false
    @State private var settling: SettleRequest?

    private var personEntries: [LedgerEntry] { entries.filter { $0.person == person } }

    var body: some View {
        let balances = Ledger.debtBalances(of: person, in: personEntries)

        List {
            Section {
                if balances.isEmpty {
                    Text("Settled")
                        .font(.title3.bold())
                        .foregroundStyle(.secondary)
                }
                ForEach(balances) { balance in
                    Text(Ledger.debtDescription(balance, name: person.name))
                        .font(.title3.bold())
                        .foregroundStyle(Ledger.debtColor(balance.amount))
                    Button {
                        settling = SettleRequest(person: person, balance: balance)
                    } label: {
                        Label(balances.count > 1 ? "Settle \(balance.currency)" : "Settle up", systemImage: "checkmark.circle")
                    }
                }
            }
            .cardRows()
            Section {
                TextField("Name", text: $person.name)
                TextField("Name in bank messages", text: Binding(
                    get: { person.bankName ?? "" },
                    set: { person.bankName = $0.trimmed.isEmpty ? nil : $0 }
                ))
                .textInputAutocapitalization(.characters)
            } footer: {
                Text("When a CliQ message has this name, this person is suggested.")
            }
            .cardRows()
            Section("History") {
                if personEntries.isEmpty {
                    Text("Nothing yet.").foregroundStyle(.secondary)
                }
                ForEach(personEntries) { entry in
                    EntryLink(entry: entry)
                }
            }
            .cardRows()
            Section {
                Button("Delete person", role: .destructive) {
                    confirmingDelete = true
                }
            }
            .cardRows()
        }
        .themedBackground()
        .settleUpDialog($settling, accounts: accounts, context: context)
        .navigationTitle(person.name)
        .confirmationDialog("Delete \(person.name)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                context.delete(person)
                try? context.save()
                dismiss()
            }
        } message: {
            Text("Their transactions stay, without a person.")
        }
    }
}
