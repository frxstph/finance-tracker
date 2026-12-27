# Finance Tracker

A personal, offline finance tracker for Android. One phone, one user, no
accounts, no internet. You record money in and money out, and it shows where
you stand this month.

## Features

- **Dashboard** with a month switcher and four numbers: cash on hand, still
  owed, left to pay this month (unpaid bills plus loan amounts due) and net
  position, plus a breakdown by type.
- **Quick add** for income, bills, one-time spends, daily spends and loan
  payments. A plain daily spend takes three taps: Add, type the amount, Save.
- **Receipt photos** from the camera or gallery, stored on the phone.
- **Bills** with a paid/unpaid state per month and a one-tap "Pay".
- **Loans**, one-time (pay by a date) or installment (monthly over a number
  of months), with what's due this month, paid so far and a progress bar.
  A new loan can put the money into Cash or one of your accounts, and can
  keep a photo of its agreement or IOU.
- **Pay amounts fill themselves**: pick a loan and the amount due this month
  is filled in; pick a bill and its monthly amount is.
- **Bills on any schedule**: monthly, weekly, daily or one time, optionally
  for a set number of payments (e.g. weekly, 6 times).
- **Safe to spend**: what you can spend each day until payday, after setting
  aside every bill and loan payment due before it.
- **Calculator** with history, plus a loan calculator (add-on or yearly
  interest), bill splitter and "Can I afford this?" check.
- **Adjustments and "Count my cash"**: correct cash up or down without it
  counting as income or spending.
- **Sums in amount boxes**: type 450+120+35 and the total is used.
- **My accounts**: your GCash, BPI or Maya QR codes and account details,
  ready to show, copy or share.
- **Week by week** in "If all paid": days 1–7, 8–14, 15–21 and 22–end, with a
  warning for a week that runs short.
- **Monthly income** on a set day (salary every 19th, pay on the 15th) with a
  Receive button, next to monthly bills on the Monthly tab.
- **Entries list filters**: income, spending, one-time, loan payments, for
  one month or all months, with totals.
- **Forecast ("If all paid")**: where cash and net position land at the end
  of any month if expected income arrives and every bill and loan payment
  is made.
- **An add button that follows the tab**: add an entry, a bill or a loan.
- **Backup and restore** as a single zip you can keep in Drive or Files.
- Light and dark themes that follow the phone.

How the numbers work:

- Cash on hand carries over: what you had at the end of last month plus this
  month's income and loans received, minus spending and loan payments.
  Every month starts from ₱0 (no carry-over).
- Still owed = what is left on every loan, across all time.
- Net position = your net worth: money, savings and what people owe you,
  minus everything you owe. Tap it for the Balance sheet.
- Loan payments are never counted as spending, and money received from a
  loan is never counted as income.
- A monthly loan expects one installment a month; a missed month rolls into
  the next, and paying ahead covers later months.

## Screenshots

_Coming soon._

## How the APK is built

There is no local build. Every push to `main` runs
[`.github/workflows/build.yml`](.github/workflows/build.yml) on GitHub Actions:

1. Installs Java 21 and Flutter (stable).
2. Generates the `android/` folder with `flutter create` (it is not kept in
   the repo) and sets the app name to "Finance Tracker".
3. Installs the fixed signing key from `ci/debug.keystore`, so every build has
   the same signature and installs over the previous one without losing data.
4. Runs `flutter analyze` and the unit tests.
5. Builds a release APK and publishes it as a GitHub Release named
   `build-<number>`.

You can also start a build by hand from the Actions tab ("Run workflow").

## Installing on your phone

1. On the phone, open the repository's **Releases** page and pick the newest
   `build-…` release.
2. Download `finance-tracker-<number>.apk`.
3. Open the file. If Android asks, allow your browser or Files app to
   **install unknown apps** (Settings → Apps → Special access → Install
   unknown apps).
4. Tap Install. Later builds install over the old one and keep your data.

## Backup and restore

- **Export:** Dashboard → Settings → Export backup. The app builds
  `finance-backup-YYYYMMDD-HHmm.zip` (your data as `data.json` plus all
  receipt photos) and opens the share sheet so you can save it to Drive,
  Files or anywhere else.
- **Weekly backup:** on by default. Once a week, when you open the app, a
  backup is saved to Download › Finance backups (the newest four are kept
  for each book). Turn it off in Settings › Your data.
- **Restore:** Settings → Restore backup, pick the zip. The app checks the
  whole file first, then asks before replacing everything on the phone. If
  anything goes wrong, your current data is left as it was.

## Project layout

```
lib/
  main.dart        app entry, theme, state wiring
  domain/          pure Dart: models, money, dates, monthly summary rules
  data/            SQLite, receipt photos, backup zip
  state/           AppState (ChangeNotifier) and AppScope
  ui/              pages and small widgets
test/              tests for the money rules, and for screens opened like on a phone
ci/debug.keystore  fixed signing key (do not regenerate)
docs/              architecture spec
```

## Roadmap

Done in v1.12–v1.14: receipt scan, app lock (PIN + fingerprint/face), CSV
export, due date reminders, home screen widget, Choose photos (add up to 30
receipts at once with a check-before-adding review).

Done in v1.18: Savings in Monthly (its own section with "Set aside" and a
"Saved so far" total; leaves Cash on hand but isn't counted as spending)
and a Paid off section on the Loans tab.

Done in v1.19: accounts (Cash, GCash, Maya, banks, Wise in dollars) with
their own balances, transfers between them, counting per account, a dollar
rate in Settings, and taking from savings with an "I'll put it back"
reminder.

Done in v1.20: Owed. The Loans tab became Owed: I owe (loans, people you
borrowed from) and Owed to me (money you lent, jobs waiting to pay you),
with partial collect and pay back, and Net worth on Your money.

Done in v1.21: an everyday budget (daily and one-time spending) with a
Dashboard card and an 80% reminder, Hold off showing how much you'll be
short (in the app and the widget), and a Kept in label for savings.

Done in v1.22: the four Dashboard tiles open their details (Your money,
Owed, what's left to pay, and a This month page with the breakdown and
Spending chart), so the Dashboard fits on one screen.

Done in v1.23: profiles ("books"), such as Personal and Business, each with
its own accounts, entries, bills and loans, an optional PIN of its own,
and the widget following the open book.

Done in v1.25: Entries and Monthly in clean grouped cards, with a
parallax header that slides away as you scroll (v1.25.1: on every
summary screen).

Done in v1.26: month bar always visible (swipe, pick any month, Back to
this month), tap a tab to go to the top, Undo after Delete / Pay /
Received, search in Entries, long-press an entry to Edit / Copy / Delete,
last-month comparison in the Spending chart, and a light vibration on
saves.

Done in v1.26.1: the Coin pal app icon, "Delete this entry?" is back
(with Undo after), and a soft pulse with the vibration when you save.

Done in v1.27: the playful premium look: warm ivory and white cards,
Outfit and Inter fonts, a dark Safe to spend card, keycap number pad
with "Safe to spend after this", tile type picker, PAID stamps and
popping tab icons.

Done in v1.28: a Scan widget for the home screen (and a Scan button on
the Safe to spend widget, now in the dark card look), app icon shortcuts
(Scan a receipt, Add a spend, Count my cash), the eye to hide amounts,
"Again?" chips for recent spends, your usual account picked for you,
payday nudge, night check-in, Light / Dark / Phone theme, weekly backup to
Download › Finance backups, Coin pal on empty screens and tips, a
celebration when something is paid off, Safe to spend counting to its new
value, smoother tab changes, growing chart bars and a 3-step setup for new
books.

Fixed in v1.28.1: tapping a widget, shortcut or notification opened an
extra copy of the app; now it always comes back to the one that's open.

Done in v1.29: "Nothing today" on the night check-in (and the
notification closes when you tap Add a spend), a cheer from Coin pal when
last month's everyday spending stayed under budget, and picture cards for
Light / Dark / Phone.

Done in v1.30: the eye on every tab and on the home screen widget,
fingerprint or PIN to show hidden amounts (when the app lock is on),
"Copy my money summary" on Dashboard to paste into an AI chat, and
buttons that no longer wrap their words with large text.

Done in v1.31: better scan. The account comes from the receipt ("Sent via
BPI", "Paid: GCash"), the note is the store or the person's name, and a
transfer to a person asks what it was: a spend, lent to them, paid them
back, or moved to your own account. A bank's name on a receipt no longer
matches a bill with the same name. Smaller photo; tap it to see it big.

Done in v1.32: "Just count my money" mode (count what's in your wallet
and apps now and then; what went down is saved as spending over the days
since the last count), a home that answers "Will I make it to payday?"
and "Can I buy it?", and the Daily result: each day earns its share of
your monthly income, minus its share of bills and loans and what you
spent, so you see plus days and minus days.

**Waiting:** Weekly backup straight to a Google Drive folder.

Done in v1.33: financial statements, named the way accounting does.
Income statement (income minus expenses by category, so you see net
income or net loss), Statement of cash flows (operating, investing,
financing, from beginning cash to end cash) and Balance sheet (assets,
liabilities, net worth). Every line compares to last month; the income
statement also has a Year view. Copy them for an AI chat or save them
as a PDF. Spends get an expense category, picked from the store name
and remembered when you change it. Loan payments aren't expenses: they
lower Loans payable.

Done in v1.33.1: one way to add what you owe. Add on I owe opens a loan
and asks One-time or Installment (Borrowed and Pay later are gone; ones
added before still work), with a pay-by date and which account the money
went into. A scanned transfer can pay a loan back. Pressing Dashboard
always goes back to Today after Plan ahead. Fixed: the category you pick
is now saved with the spend, and the Financial statements card lines up
with the rest of the Dashboard.

Done in v1.33.2: every page and sheet fits the phone. Buttons no longer
hide behind the Android buttons (Everyday budget, Move money, Take from
savings and others), all Dashboard cards line up, and amounts stay on one
line. An item bought with a loan counts as an expense on the day you got
it: a new loan asks "What did you get?" (Money, An item or Older loan).
The tests now open every page and sheet on a copy of a real phone: its
size, its Android buttons and a full book.

Done in v1.34: a home screen widget for the everyday budget. It shows
what's left this month, a bar and how much can go each day, in three sizes
(wide, slim, small). It turns orange when the budget is nearly used and red
when it's over. Tap the card to open the budget, or + to add a spend.

**Ideas:** share a GCash screenshot straight into the app.

**Maybe:** polish the month-ahead plan (Plan ahead already covers most of
it).

**Later:**
- Wallets (cash, GCash, bank) with their own balances
- Spending categories and simple charts
- Savings goals
