# PulseJar

A personal iPhone finance app. All data stays on the phone (SwiftData), with no server.

- Accounts (bank, cash, e-wallet, savings, card) with balances checked against the bank's reported balance. Each account has its own currency (JOD by default) and, for other currencies, a value in JOD that you set. Totals are in JOD, and each transaction keeps the rate it was recorded with
- Expense and income categories, with remembered merchant categories
- Debts: lend, borrow and repayments per person
- Bank SMS read through a Shortcuts automation. Purchases, salary and ATM withdrawals (into Cash) are recorded directly, CliQ transfers and cash deposits wait for review, reversals cancel the original payment, and internal transfers are merged into one entry
- Calendar by day, week, month or year, with what every account held on a day
- Spending per category for a day, week, month, year or custom range
- Balance before and after every transaction
- Home screen widget with an account's balance and this month's in and out
- JSON backup and restore through the Files app

## Layout

- `Packages/PulseJarCore`: bank message parser (pure Swift, tested on Linux too)
- `PulseJar`: the SwiftUI app (models, ingest logic, screens, Shortcuts action)
- `PulseJarWidget`: the home screen widget; `Shared` holds what it has in common with the app
- `project.yml`: XcodeGen spec; the `.xcodeproj` is generated, not committed
- `.github/workflows/build.yml`: runs the parser tests, then builds an unsigned `PulseJar.ipa`

## Build (no Mac needed)

Every push to `main` (or **Actions → Build IPA → Run workflow**) runs the parser tests, builds an unsigned `PulseJar.ipa` with version `1.0.<run number>`, and publishes it as a GitHub Release (`build-<run number>`) together with a SideStore source file, `apps.json`.

Install and update through SideStore (the repository must be public so SideStore can download the release):

1. In SideStore, open **Sources → +** and add:
   `https://github.com/YaqoubYousef/pulsejar/releases/latest/download/apps.json`
2. Install PulseJar from that source. SideStore signs it with your free Apple ID.
3. After a new push, open SideStore and pull to refresh. The new build appears under **Updates**.
4. Refresh the app in SideStore at least every 7 days. Your data is kept across refreshes and updates.

Parser tests locally (needs Swift or Docker):

```bash
docker run --rm -v "$PWD/Packages/PulseJarCore:/pkg" -w /pkg swift:6.0 swift test
```

## Work on it

Each feature has its own branch and is merged into `dev`. Pushing `dev` or `feature/**` runs `.github/workflows/check.yml`, which tests and compiles without publishing. Only `main` publishes a release.

## Add the widget

When SideStore asks about app extensions, keep them: the widget is one. Open PulseJar once, then hold the home screen → **Edit → Add Widget → PulseJar**. To change its account, hold the widget → **Edit Widget**.

## Set up automatic recording

In the app: **Settings → Record messages automatically**.
