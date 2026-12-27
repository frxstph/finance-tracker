# Finance Tracker: architecture spec (v1)

Personal, offline Android finance tracker. One user, one phone, no accounts, no
network. This file is the contract the implementation must follow.

## 1. Constraints that shape everything

- **No local toolchain.** The code is written in an environment with no Flutter
  or Dart SDK and no access to pub.dev. GitHub Actions is the only compiler.
  So: prefer boring, long-stable APIs; keep dependencies few; no code
  generation (no build_runner, freezed, drift, json_serializable).
- **The `android/` folder is not committed.** CI generates it with
  `flutter create` in a temp folder and copies it in, so the Gradle files always
  match the Flutter version CI installs.
- **Stable signing key.** `ci/debug.keystore` is committed (private repo,
  personal app). CI copies it to `~/.android/debug.keystore` before building.
  The Flutter template signs release builds with the debug config, so every
  APK has the same signature and installs over the previous one without
  wiping data. Never regenerate this file.
- **Offline.** No INTERNET permission needed by app code. No analytics, no
  network calls, no Firebase.
- **No personal data in the repo.** No hardcoded bill names, loan names or
  amounts. The app starts empty and the user adds their own. Tests use
  made-up numbers.

## 2. Stack

- Flutter, stable channel, Dart 3, Material 3. Android only.
- Dependencies (keep to this list; use caret constraints on a recent stable
  major, CI resolves exact versions):
  - `sqflite` (storage), `path`, `path_provider`
  - `image_picker` (camera and gallery)
  - `intl` (peso and date formatting)
  - `archive` (zip for backup)
  - `share_plus` (hand the backup file to Drive, Files, etc.)
  - `file_picker` (choose a backup file to restore)
- Dev: `flutter_test`, `flutter_lints`, `sqflite_common_ffi` only if needed for
  repository tests (prefer not to: keep repository thin and test pure logic).
- State: plain `ChangeNotifier` (`AppState`) exposed through an
  `InheritedNotifier`. No provider/riverpod/bloc packages.

## 3. Money and dates

- All amounts are **integer centavos** (`int`). Never `double` in storage or
  math. Parse user input "1,250.50" → 125050. Format with `intl` as `₱1,250.50`
  (drop `.00` when whole: `₱1,250`).
- Dates stored as ISO `yyyy-MM-dd` text (local date, no time zone math).
  Month key is `yyyy-MM`.

## 4. Data model (SQLite, schema version 1)

```sql
CREATE TABLE bills (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  amount INTEGER NOT NULL,          -- expected monthly amount, centavos
  active INTEGER NOT NULL DEFAULT 1 -- 0 = archived, hidden from new months
);
CREATE TABLE loans (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  principal INTEGER NOT NULL,       -- total owed when added, centavos
  created TEXT NOT NULL             -- yyyy-MM-dd
);
CREATE TABLE entries (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  type TEXT NOT NULL,               -- income | bill | one_time | daily | loan_payment
  amount INTEGER NOT NULL,          -- always positive, centavos
  note TEXT NOT NULL DEFAULT '',
  date TEXT NOT NULL,               -- yyyy-MM-dd
  bill_id INTEGER REFERENCES bills(id),   -- set only when type = bill
  loan_id INTEGER REFERENCES loans(id),   -- set only when type = loan_payment
  photo TEXT,                       -- file name inside receipts/ dir, or NULL
  created_at TEXT NOT NULL          -- ISO timestamp
);
CREATE INDEX idx_entries_date ON entries(date);
```

Rules:
- `type = bill` requires `bill_id`; `type = loan_payment` requires `loan_id`.
- Deleting a bill or loan that has entries is not allowed; archive the bill
  (`active = 0`) instead. A loan with entries can't be deleted; a loan with no
  entries can.
- Deleting an entry deletes its photo file.
- Photos are copied into `<app documents>/receipts/<timestamp>_<random>.jpg`
  (picked with `imageQuality: 70, maxWidth: 1600`). Only the file name is
  stored in the DB, never an absolute path.

## 5. The calculation rules (pure Dart, unit tested)

Put these in `lib/domain/` with no Flutter or sqflite imports.

For a selected month `M`:

- `income(M)` = sum of `income` entries dated in M.
- `spent(M)` = sum of `bill` + `one_time` + `daily` entries in M.
- `loanPaid(M)` = sum of `loan_payment` entries in M.
- **Cash on hand** `cash(M) = income(M) − spent(M) − loanPaid(M)`.
  Each month starts from ₱0: no carry-over from earlier months. (The user
  asked for this explicitly.) Can be negative; show it in the danger color.
- **Still owed** = for every loan, `max(0, principal − all payments ever)`,
  summed. This is across all time, not per month.
- **Bills left this month** = active bills with no `bill` entry (matching
  `bill_id`) dated in M. Show the count and the sum of their expected amounts.
  A bill is "paid" for M once at least one entry for it exists in M.
- **Net position** = `cash(M) − stillOwed − billsLeftAmount(M)` (v1.5;
  loan dues are not subtracted again, they are inside `stillOwed`).
- **Breakdown** = totals per type for M.

Loan payments are not expenses: they must never be added into `spent`.

## 6. Screens

Bottom navigation with 4 tabs plus a floating "Add" button on every tab.

1. **Dashboard** (home). Month switcher (‹ November 2026 ›) at the top. Four
   stat cards: Cash on hand, Still owed, Bills left (count + amount), Net
   position. Under them a simple breakdown list (Income, Bills, One-time,
   Daily, Loan payments) with amounts. No chart library in v1.
2. **Entries.** List for the selected month, newest first, grouped by day.
   Each row: type icon, note (or type name), amount (income green with `+`,
   others plain), small camera icon when a photo exists. Tap → entry detail
   (shows photo full width, edit, delete with confirm).
3. **Bills.** Active bills with paid/unpaid state for the selected month.
   Unpaid row has a "Pay" button → opens Quick add prefilled (type bill, that
   bill, its amount, today). Add/edit/archive bills from here.
4. **Loans.** Each loan: name, principal, paid so far, balance, a progress
   bar. "Pay" button → Quick add prefilled (type loan_payment, that loan).
   Add/edit loans; delete only when it has no payments.

**Quick add** (full-screen dialog/route): amount field focused with number
keyboard, type selector (5 segmented chips), bill picker when type = bill,
loan picker when type = loan_payment, note, date (defaults today), "Add
photo" (camera or gallery), Save. Validation: amount > 0; bill/loan chosen
when needed. Saving returns to where the user was and refreshes totals. It
must be faster than writing in a notebook: 3 taps for a plain daily spend.

**Settings** (app bar icon on Dashboard): Export backup, Restore backup,
app version text.

Empty states are invitations with one action each ("Add your first bill").

## 7. Backup

- **Export:** build `finance-backup-YYYYMMDD-HHmm.zip` in the temp dir
  containing `data.json` (`{"version":1,"bills":[…],"loans":[…],"entries":[…]}`)
  and every file from `receipts/` under `receipts/`. Share it with
  `share_plus`.
- **Restore:** pick a zip with `file_picker`, validate `version == 1`, confirm
  with the user ("This replaces everything on this phone"), then inside one
  DB transaction delete all rows and insert the backup's rows keeping their
  ids; replace the `receipts/` folder contents. On any error, leave the
  existing data untouched and show the error.

## 8. Code layout

```
lib/
  main.dart                 app entry, theme, AppState wiring
  domain/
    models.dart             Entry, Bill, Loan, EntryType (plain classes, toMap/fromMap)
    money.dart              parseCentavos, formatPeso
    summary.dart            MonthSummary + computeSummary(...) — the rules in §5
    dates.dart              month key helpers, add month, labels
  data/
    db.dart                 open DB, schema, migrations
    repository.dart         CRUD + queries; thin, no business rules
    photos.dart             copy/delete/resolve receipt files
    backup.dart             export/restore zip
  state/
    app_state.dart          ChangeNotifier: selected month, loaded lists, summary; actions
  ui/
    home_shell.dart         bottom nav + FAB
    dashboard_page.dart, entries_page.dart, bills_page.dart, loans_page.dart
    quick_add_page.dart, entry_detail_page.dart, settings_page.dart
    widgets/                stat_card.dart, month_switcher.dart, etc.
test/
  money_test.dart, summary_test.dart, dates_test.dart
ci/debug.keystore           fixed signing key (do not regenerate)
.github/workflows/build.yml
pubspec.yaml, analysis_options.yaml, README.md, .gitignore
```

## 9. CI (`.github/workflows/build.yml`)

Triggers: push to `main`, and `workflow_dispatch`. `permissions: contents: write`.

Steps:
1. `actions/checkout@v4`
2. `actions/setup-java@v4` (temurin 21; Android lint on current Flutter needs Java 21)
3. `subosito/flutter-action@v2` (channel stable, cache on)
4. Generate the Android scaffold and copy it in:
   `flutter create --platforms=android --org ph.patrick --project-name finance_tracker /tmp/scaffold`
   then `cp -r /tmp/scaffold/android ./android`
5. Set the launcher label to "Finance Tracker" (sed on
   `android/app/src/main/AndroidManifest.xml`, `android:label`).
6. `mkdir -p ~/.android && cp ci/debug.keystore ~/.android/debug.keystore`
7. `flutter pub get`
8. `flutter analyze --no-fatal-infos --no-fatal-warnings`
9. `flutter test`
10. `flutter build apk --release --build-number=${{ github.run_number }}`
11. Rename to `finance-tracker-${{ github.run_number }}.apk`; upload with
    `actions/upload-artifact@v4`.
12. Publish a GitHub Release tagged `build-${{ github.run_number }}` with the
    APK attached (`gh release create` with `GH_TOKEN: ${{ github.token }}`),
    so the APK is one tap to download on the phone.

The keystore password, alias and key password are the Android debug defaults
(`android` / `androiddebugkey` / `android`).

## 10. Not in v1

Receipt text reading (ML Kit), charts, the month-ahead forecast, sub-labels
for daily spending, carry-over between months, multiple currencies, iOS.
Leave clean seams (the `domain/` layer) but write no code for these.

## 11. Quality bar

- `flutter analyze` clean of errors. No `dynamic` soup; null-safe; `const`
  where natural.
- Every `async` gap that touches `BuildContext` checks `mounted` /
  `context.mounted`.
- No deprecated APIs where a stable replacement has existed for a year or
  more, but when unsure between a new API and an old one that is certain to
  exist, choose the one certain to compile on current stable Flutter.
- UI copy: sentence case, short, plain words, peso amounts.
- Unit tests cover §3 and §5 including: empty month, negative cash, loan
  overpayment clamped at 0, bill paid twice in a month, entries on month
  boundaries, parse/format round trips.

## 12. v1.1 changes (loan plans, money received, contextual add button)

These amend the sections above; where they disagree, this section wins.

**New entry type `loan_received`** ("Loan received"). Linked to a loan via
`loan_id`. Raises cash but is not income:
`cash(M) = income(M) + loanReceived(M) − spent(M) − loanPaid(M)`.
It is created only by the new-loan form (toggle "Add this money to cash",
on by default, off for loans taken before using the app), dated today, for
the loan's full amount. It is not offered in the quick add type chips, but
an existing one can still be edited. Deleting a loan with no payments also
deletes its `loan_received` entries (one transaction).

**Loan repayment plan.** Schema v2 adds to `loans`:
`plan TEXT NOT NULL DEFAULT 'full'` (`full` | `monthly`),
`months INTEGER NOT NULL DEFAULT 1`, `start_month TEXT` (`yyyy-MM`).
Upgrading from v1 sets `start_month` to the month the loan was created.
- `full`: one payment of everything, due in `start_month`.
- `monthly`: `months` payments from `start_month`. Installment =
  `ceil(principal / months)` centavos; the plan never expects more than the
  principal.
- **Due in month M** = (installments expected by the end of M, capped at
  the principal) − (payments dated up to the end of M), clamped to
  `[0, balance]`. Nothing is due before `start_month`; a missed month rolls
  into the next; paying ahead covers later months.

**Dashboard.** "Bills left" becomes **"Left to pay"**: unpaid bills plus loan
amounts due this month. The breakdown gains "Loans received".

**Loans tab.** Has the month switcher. Each card shows the plan
("₱X a month · N of M paid · Dec 2026 to May 2027" or "Pay in full by
Nov 2026"), paid of total, and what's due in the selected month. "Pay"
prefills the amount due (or the balance when nothing is due).

**Add button follows the tab.** Dashboard and Entries: "Add entry". Bills:
"Add bill". Loans: "Add loan" (opens the full-screen loan form).

**Backup.** Exports `version: 2` (loans carry plan fields). Restores version
1 or 2; version-1 loans read as pay in full.

## 13. v1.2 changes (payment amounts, photos)

- **Pay amounts fill themselves.** Choosing a loan in quick add (or opening
  it from a Pay button) fills the amount due this month, else the balance;
  choosing a bill fills its monthly amount. A filled amount is replaced when
  another bill or loan is picked, never an amount the user typed. With one
  open loan, it is picked automatically. Paid-off loans are hidden from the
  payment picker.
- **Photo button** sits under the amount and picker, labelled "Add photo of
  payment" for loan payments and "Add receipt photo" otherwise.
- **Loan photo.** Schema v3 adds `loans.photo TEXT` (file name in
  `receipts/`, same rules as entry photos). Set in the loan form ("Add photo
  of agreement"); shown as a thumbnail on the loan card that opens full
  screen with pinch to zoom. Deleted with the loan. Included in backups
  (same receipts folder); backup format stays version 2 with an optional
  `photo` on loans.

## 14. v1.3 changes (pay screen)

- **Suggested payment** = due this month if anything is; otherwise the next
  installment (paying ahead), capped at the balance. Never the whole
  balance of a monthly loan just because nothing is due yet. Used by the
  pay screen and by quick add.
- **Pay screen.** A loan's Pay button opens a short confirm screen, not the
  full entry form: what the payment is ("Due this month", "Payment 1 of 6 ·
  Dec 2026"), the amount in large type with a "Change" link, balance after
  it, "Add photo of payment", date paid (today), and a full-width "Confirm
  payment" button.

## 15. v1.4 changes (bill pay screen)

- One shared `ConfirmPaymentPage` (lib/ui/confirm_payment_page.dart) backs
  every Pay button; `lib/ui/pay_pages.dart` fills it for bills and loans.
- **Bills' Pay** now opens it: "Monthly bill · November 2026", the bill's
  usual amount in large type ("Change" to edit), "Add photo of receipt",
  date paid, "Confirm payment". The date defaults to today when the selected
  month is the current one, otherwise the 1st of the selected month, so the
  payment marks that month's bill as paid.

## 16. v1.6 changes (dashboard colors)

Stat card values: Cash on hand green above ₱0, red below. Left to pay
orange while anything is unpaid. Still owed red while any loan has a
balance. Net position green above ₱0, red below. Zero stays the plain text
color. Colors come from `incomeColor`, `billsColor` and `debtColor` in
lib/ui/theme.dart, with lighter shades in dark mode.

## 17. v1.7 changes (carry-over, monthly income, entry filters, forecast)

**Cash carries over.** Replaces "each month starts at ₱0" (§5).
`openingCash(M)` = all money in − all money out dated before M;
`cash(M) = openingCash(M) + monthChange(M)`. Money in = income and loan
received; everything else is money out. The dashboard shows "Started month
with ₱X" under cash on hand.

**Monthly income sources.** Schema v4: table `incomes(id, name, amount, day
1–31, active)`, and `entries.income_id` (only on income entries). A source
is expected each month until an income entry linked to it is dated in that
month. Day 29–31 falls on the last day of shorter months. Delete only when
never received; otherwise archive. Backup version 3 adds `incomes`
(versions 1–2 still restore, with no incomes).

**Monthly tab** (was "Bills"): "Monthly income" section (each with
"Receive" → the shared confirm screen, dated today in the current month or
the source's day in another month) above "Monthly bills". Its add button
asks which one to add. Quick add's Income type has an optional "Monthly
income" picker ("Other income (not monthly)" by default).

**Entries tab.** Filter chips: All, Income (incl. loans received),
Spending (bills, one-time, daily), One-time, Loan payments; an "All months"
chip that drops the month switcher. A total line: net for All, sum
otherwise.

**Forecast ("If all paid").** A dashboard toggle. `forecastMonths(from:
current month, to: selected month)` simulates each month: start cash
(actual for the current month, the previous month's projected end after
that) + recorded entries in the month + monthly income not yet received −
active bills not yet paid − the loan payments each plan expects (catch-up
included; payments the forecast already assumed in earlier months count as
made). End cash, loans owed after those payments, and net position = end
cash − owed after. Months before the current one have no forecast; the
dashboard says so and shows the actual numbers. A "How it adds up" card
lists the sum.

## 18. v1.8 changes (bill schedules)

Schema v5 adds to `bills`: `frequency TEXT NOT NULL DEFAULT 'monthly'`
(`monthly` | `weekly` | `daily` | `once`), `times INTEGER` (null = no end),
`start_date TEXT` (yyyy-MM-dd; null only for monthly bills made before
v1.8, which stay due every month). `amount` is the amount each time.

**Times due in month M** (`billDueCount`, lib/domain/bill_schedule.dart):
monthly = 1 from the start month, for `times` months; weekly/daily = every
7 days / every day from the start date that falls in M, up to `times`
payments in all; once = 1 in the due date's month. **Paid** = number of bill
entries for it in M. Left = due − paid (not below 0); left amount = left ×
amount. "Left to pay", net position and the forecast all use this.

Bill form (full screen): name, amount each time, How often chips, first
payment / due date, "Only a set number of times" + count, and a preview
line. List rows: "₱500 a week · 6 times · 2 of 5 paid"; when nothing is due:
"Starts Jan 2027", "Due Dec 2026", "Finished" or "Not this month". Backup
version 4 (1–3 still restore; their bills read as monthly).

Also: the empty-row hints on the Monthly tab are gone, and cash on hand's
detail line reads "Running balance".

## 19. v1.8.1 (loan card layout)

Loan cards read top to bottom in four bands: name with Pay and the menu;
the balance as one large number (dark text, green when paid off) with "left of
₱total"; the progress bar with "₱paid paid · n of m paid" and "₱x / month"
under it; then a colored status pill (orange "Due this month · ₱x", grey
"Starts …", green "Nothing due this month" / "Paid off") beside the date
range. Same information as before, grouped.

## 20. v1.9 changes (adjustments, sums, accounts, week blocks)

**Adjustments.** Entry types `adjust_in` / `adjust_out` (one "Adjustment"
chip with "Add to cash" / "Take from cash"). They move cash and carry over
but are neither income nor spending; the breakdown shows their net.
**Count my cash** (tap the Cash on hand card): enter the real amount; the
difference from `cashNow` (all entries dated up to today) is saved as an
adjustment dated today, note "Cash count".

**Sums in amount boxes.** `parseCentavos` also evaluates `a op b op c…`
with + − × ÷ (also * /), × and ÷ first; numbers after × or ÷ are plain
factors; results round to the centavo; negative, unfinished, ÷0 or too
large → null. Amount fields show + − × ÷ buttons while focused, "= ₱605"
under a sum, and replace the sum with its total when focus leaves.

**My accounts** (QR icon on the Dashboard). Schema v6 table
`accounts(id, name, details, photo)`. Each card shows the QR image (tap for
full screen on white), the details with a copy button, and share (image +
text). Photos live in the receipts folder and go into backups. Backup
version 5 (1–4 still restore).

**Week blocks in "If all paid".** Schema v6 adds `loans.due_day` (optional
1–31). `weekBlocks` splits a forecast month into 1–7, 8–14, 15–21, 22–end:
recorded entries on their day; monthly income not yet received on its day;
each bill payment still due on its due day (`billDueDays`); each loan
payment the forecast expects on the loan's due day. Overdue items or items
without a due day count on today (current month) or the 1st (later
months). Block end cash chains; the last equals the forecast's end cash.
The card warns about the first upcoming block that ends below ₱0.

## 21. v1.9.1 (one color rule)

Lists use one rule: money in green with "+", money out red with "−" (true
minus sign), zero muted grey (`flowColor`, `signedPeso`). Balances (cash
at a point in time) are dark bold text, red only below ₱0
(`balanceColor`). Week blocks show the date range as the heading and end
with a labelled "Cash after" line; "How it adds up" and the "This month"
breakdown follow the same rule, and the breakdown ends with "Net this
month". The four stat cards keep their own colors.

## 22. v1.10 changes (calculator, money tools, safe to spend)

All math is pure Dart in lib/domain/calc.dart, unit tested.

**Calculator** (calculator icon on the Dashboard). `evaluateExpression`:
+ − × ÷ (× ÷ first), leading or after-× minus, postfix % (÷100), commas
ignored; null for unfinished lines or ÷0. Keypad C ⌫ % ÷ / 7–9 × / 4–6 − /
1–3 + / 00 0 . =; the last 10 results stay for the session (tap to reuse).
"Use ₱x in a new entry" opens Add entry with the amount.

**Loan tab.** `quoteLoan`: add-on (% a month on the full amount every
month: interest = P × r × n, payment = ⌈total ÷ n⌉) or yearly reducing
balance (standard amortization, payment rounded up to the centavo).
Shows each month, total, interest; "Add as a loan" opens the loan form
filled in with the total and months.

**Split tab.** Even split; any leftover centavos go to one person.

**Afford tab.** `canAfford`: takes the amount out of every week block from
the purchase date to the end of the next month in "If all paid" and
reports the lowest block-end cash (and where), plus month-end cash.
Affordable when the lowest stays at or above ₱0.

**Safe to spend** (Dashboard, "Now", current month only). Payday = the
earliest monthly income still to come (this month if on or after today and
not yet received, else next month); none set → end of month. Set aside =
every bill and loan payment the week blocks place before payday (overdue
count today) plus anything recorded after today in that window. Per day =
(cash up to today − set aside) ÷ days from today to payday (today counts,
at least 1); shows "Short by ₱x" when negative. Tap for the breakdown.

## 23. v1.10.1 (safe to spend looks past payday; "Can I buy it?")

**Safe to spend** now also keeps back money for after payday: budget =
min(free before payday, lowest week-block end cash from today through the
end of the month after payday's month). Per day = budget ÷ days. The
breakdown shows "Kept for bills after payday" and the tightest week.

**"Can I buy it?"** (was "Afford"): "How much is it?", "When would you buy
it?" (Today / After payday / Pick a date), then a plain answer ("Yes, you
can buy it" or "Not on …", with how short and when). The purchase week is
checked day by day (income later in the week does not count yet), later
weeks by their end cash. When the answer is no, `earliestAffordable`
scans up to 62 days ahead and offers the earliest safe day.

## 24. v1.11 clarity pass (same math, plainer words)

- **Modes renamed:** "Now / If all paid" → "Today / Plan ahead", with a
  one-line note under Plan ahead. Plan cards: Month-end cash, Loans left,
  Pay to come, Net position (short details that fit).
- **Safe to spend** leads with one sentence: "₱650 a day · Until Pay on the
  19th (8 days), with all bills covered", or "Hold off spending · You'll be
  ₱X short around 1–7 Dec / before payday", or "Nothing spare". "See how"
  opens the breakdown: cash now, due before payday, left before payday,
  lowest later (when lower), then short by or you can spend / each day.
- **Can I buy it?** first checks the same date with ₱0: if that is already
  short, it says "You're already short" (how much without it, how much with
  it) instead of blaming the purchase and offering no safe day.
- **Due-day nudge:** bills with no start date (`billHasDueDay` false) and
  loans with a balance and no due day are counted on the 1st or today,
  which can make early weeks look short. A banner on the Dashboard and in
  "Can I buy it?" opens **Set due days**: one list, a day box each. A bill's
  start date becomes that day in the month of its first payment (or this
  month), so months it was already due stay due (`startDateForDueDay`).

## 25. v1.11.1 Dashboard polish and the Scan button

Design: the "Dashboard polish v1.11.1" and "Scan button concept" canvases.

- **One card format.** `widgets/info_card.dart` (`InfoCard`) is shared by
  Safe to spend and the due-day banner: icon + title on one row, an optional
  big headline, body text, then actions at the bottom left. Body and actions
  start at the same left edge, so the two cards line up.
- **Due-day banner** is shorter ("4 loans need a due day" / "Plans may look
  short until you set them.") with **Set due days** and **Later**. Later
  hides it until the set of items without a due day changes or the app
  restarts (`AppState.showDueDayNudge`, `hideDueDayNudge`; in memory only).
- **Safe to spend** shows whole pesos a day (rounded down), a shorter
  sentence, and a **"Payday in N days"** pill on the title row (tomorrow /
  today wording; hidden when there is no monthly income).
- **Today's date** ("22" over "Sun") sits at the right end of the Today /
  Plan ahead row, shown only on the current month (v1.14.2: beside another
  month it read like a date in that month).
- **Amounts stay on one line.** `formatPeso` uses a true minus sign
  ("−₱1,250") and from ₱1,000,000 up rounds off the centavos
  ("₱1,145,578"). Stat card values already shrink to fit (`FittedBox`).
- **Scan button.** The tab bar is Dashboard, Entries, a raised Scan circle,
  Monthly, Loans. Scan opens "Add a spend": Scan a receipt and Choose a photo
  say "Coming soon" (receipt OCR is the next update); Add without a photo
  opens the normal add screen. The + button is gone from Dashboard and
  Entries; Monthly and Loans keep their own Add.
- Smaller fixes: "Tap to count" caption, tighter month row.

## 26. v1.12 Receipt scan, app lock, CSV export

**Receipt scan.** Scan (middle of the tab bar) → Scan a receipt (phone's
camera app) or Choose a photo → "Reading the receipt…" →
`QuickAddPage(scan: ScannedReceipt)` titled **Check and save**, with the
photo attached and the amount, date and store (as the note) filled in. A
note at the top says what was read; nothing saves without the person
tapping Save.
- `data/receipt_reader.dart`: ML Kit text recognition (Latin, on the phone,
  no internet). Lines on the same row are joined left to right so a label
  and its amount stay together.
- `domain/receipt_parser.dart` (unit tested): total from the best labelled
  line (grand total, amount due, … total; never subtotal, cash, change,
  VAT), else the largest amount that isn't cash/change; date month-first
  like PH receipts, not in the future, at most ~13 months old; store from
  the first name-like line near the top.
- Android: `ci/android/proguard-rules.pro` silences R8 for ML Kit's other
  scripts.

**App lock.** Settings › App lock: Lock the app (4 or 6 digit PIN, typed
twice), Change PIN, Use fingerprint or face.
- `data/lock_store.dart`: settings in `app_lock.json` (not in backups). Only
  a salted SHA-256 of the PIN is stored.
- `state/lock_controller.dart` (`LockScope`): locks on start and after the
  app has been away ≥ 1 minute; 5 wrong PINs → wait 30 s. `whileAway()`
  wraps the camera, gallery, file picker and share sheet so returning from
  them doesn't lock.
- `ui/lock_screen.dart` sits over every page via `MaterialApp.builder`, in
  its own Navigator. "Forgot PIN?" explains that the only way back in is
  clearing app data and restoring a backup.
- Android: `ci/android/MainActivity.kt` (FlutterFragmentActivity for
  local_auth; `finance_tracker/window` channel hides the recent-apps
  preview on Android 13+ while the lock is on, screenshots still allowed),
  USE_BIOMETRIC permission. CI copies these in after `flutter create`.

**CSV export.** Settings › Export entries (CSV): every entry, oldest first,
columns Date, Type, Amount (plain number, money out negative), In or out,
For (bill / loan / income name), Note, Has photo. UTF-8 with BOM for Excel;
cells starting with = + - @ get a ' so sheets don't run them.
(`domain/csv_export.dart`, `data/csv_file.dart`.)

## 27. v1.13 Due date reminders and the home screen widget

Both are written natively in `ci/android/` (no extra Flutter packages) and
fed from Dart over the `finance_tracker/window` channel
(`data/device_bridge.dart`). `state/device_sync.dart` pushes new data a
second after anything changes and whenever the app comes back to the front;
it only sends when something actually changed.

**Reminders** (Settings › Reminders › Due date reminders; off until turned
on, asks for notification permission on Android 13+; the choice is kept in
`prefs.json` via `data/app_prefs.dart`).
- `AppState.upcomingDues`: unpaid bills and loan payments this month and
  next, from the same week blocks the Dashboard uses; items with no due day
  are skipped.
- `domain/reminders.dart` (unit tested): per due day, one notification at
  6 pm the evening before ("Due tomorrow") and one at 8 am on the day ("Due
  today"); same-day items grouped, biggest first, "and N more", total; only
  future times within 35 days. Ids are yyyymmdd×10+1/2.
- Android: `Reminders.kt` saves the list and sets inexact
  `setAndAllowWhileIdle` alarms (no exact-alarm permission);
  `ReminderReceiver` posts the notification (channel "Due date reminders");
  `BootReceiver` sets the alarms again after a restart or app update.

**Widget** "Safe to spend" (`SafeToSpendWidget.kt`, layout
`res/layout/safe_to_spend_widget.xml`, 3×2): the Safe to spend headline in
its colour, "Payday in N days" (counted on the phone from the saved payday
date, refreshed hourly), and "As of Sun 22 Nov". While App lock is on it
shows "Locked" instead of the amount. Tapping opens the app.

CI copies every `ci/android/*.kt` next to MainActivity (taking its package
line), merges `ci/android/res/`, and adds the receivers and the
POST_NOTIFICATIONS / RECEIVE_BOOT_COMPLETED / USE_BIOMETRIC permissions to
the manifest.

## 28. v1.13.1 Scan fixes

- Release builds: keep rules for ML Kit and the plugin
  (`ci/android/proguard-rules.pro`); text reading returned nothing on the
  phone.
- Reading errors are no longer swallowed: `ReceiptGuess.error` and
  `ReceiptGuess.lines` reach Check and save, which says what went wrong and
  offers "See the text it read".
- Parser: "Amount" (e-wallet / bank screens) as a last-resort label;
  amounts on the row under "balance" etc. are ignored; "NOV 19" with no
  year; the store is only looked for above the first amount, skipping
  status-bar rows and bank-app headings. Tests use the text of a GCash
  receipt and a bank app screen.

## 29. v1.13.2 App lock broke navigation

The lock screen's own Navigator (in `MaterialApp.builder`) picked up
MaterialApp's HeroController from the surrounding `HeroControllerScope`. A
HeroController serves one navigator; the lock screen's took it, and when it
was removed the root navigator was left without one, so pushing pages
(Settings and others) failed in release builds. Fixed by wrapping the lock
screen's Navigator in `HeroControllerScope.none`.

## 30. v1.13.3 Reading GCash and bank screenshots

Tuned on a set of real GCash screenshots (send money, QR pay, bank
transfer, loan payment, load). Tests keep their layout and wording with
made-up names, numbers and amounts.
- Dates: "Oct 31,2026" (no space after the comma), "Nov 15 2026,", and
  reader slips "0ct" / "N0v" / "Ju1" / "Auq" fixed before matching.
- Amounts: "4.000.00" (dot read for a comma); zero amounts ignored.
- Store: hidden names on transfers ("JU•••N S.") become "Sent to JU…N S.";
  "Sent via" rows skipped.
- `ReceiptGuess.reference`: the Ref No. / Reference No. digits, for spotting
  the same receipt twice (needed by "Add several photos").
- "See the text it read" removed from Check and save; errors still show.

Next (planned, see the "Add several receipts" canvas): pick up to 30
photos → read each → "Check before adding" with Ready / Check / Needs a
fix / Possible duplicate (same reference, or same amount and date) → fix
one by one → add → summary with Undo all.

## 31. v1.13.4 Widget redone

Design: "Home screen widget" canvas. Solid background (no transparency),
26dp corners. Top row "Safe to spend" + the date the numbers are from; big
amount ("₱650") with "a day" beside it in the same colour; bottom row a
payday pill and "Next: Water · Tue" (`nextDueText` in
`state/device_sync.dart`, from `AppState.upcomingDues`). Widgets narrower
than 250dp use `safe_to_spend_widget_small.xml` (amount, "a day", payday).
Amounts always show, app lock or not (the person's call: the widget exists
to show the number). Data keys: big, suffix, tone, payday, date, nextDue.

## 32. v1.14 Choose photos (one or several)

Design: "Add several receipts" canvas. The Scan sheet has three choices:
Scan a receipt (camera), Choose photos (gallery, multi-select), Add without
a photo.
- One photo → Check and save, as with the camera (`_readOne`).
- Several (the picker stops at 30; older pickers that ignore the limit are cut to the first 30) → `ImportPage`: reads each on the phone with a
  progress grid (Stop and review what's read), then **Check before
  adding**: summary (count, date range, total ticked), filters (All /
  Needs attention / Ready), a row per photo with tick box, thumbnail,
  amount, date, type and status pill.
- `domain/bulk_import.dart` (unit tested) `reviewDrafts`: Needs a fix (no
  amount, no date, future date: not ticked), Possible duplicate (same
  reference as an earlier photo, or same amount and date as an earlier
  photo or an existing money-out entry: not ticked), Check (reader guessed
  the date's year or the amount, or the date is over 60 days old: ticked),
  Ready (ticked). A hand-fixed photo skips the Check hints.
- Tapping a row opens **Fix one**: the photo (pinch to zoom), amount,
  date (outlined when missing), Daily / One-time, note; Save and next walks
  through the photos still needing a fix or a check; Leave it out unticks.
- "Ticked ones go in as" sets the type for all.
- Add → `AppState.addEntries` (photos copied into receipts) → summary:
  count, total by type, left out (and duplicates), cash and Safe to spend
  before → after, **Undo all** (`deleteEntriesById`).
- Reader flags behind Check: `ReceiptGuess.amountGuessed` (no labelled
  total; `labelledTotal` vs `largestAmount`) and `dateGuessed` (no year).

## 33. v1.14.3 Widget look: dark glass

Design: "Home screen widget" canvas, "Picked" artboard (from four
directions: dark glass, light frost, green card, split). Same layout as
v1.13.4, restyled:
- Background `widget_background.xml`: smoky see-through tint (#750E1411)
  with a 1dp light edge (#2EFFFFFF), 28dp corners. Android widgets can't
  blur the wallpaper, so the glass is a tint.
- Two soft circles top-right (`widget_circles.xml`: white 6%, a lighter
  shade of the glass, and white 10%, a step lighter; the 2×2 has only the
  first, `widget_circles_small.xml`), in an ImageView behind the text. The root is
  `@android:id/background` with `clipToOutline` so Android 12+ clips them
  to the rounded corners.
- Spaced capitals for "SAFE TO SPEND", condensed bold amount in mint
  (#A6F2C9; light red / light orange when short or nothing spare), white
  "a day", mint payday pill with a calendar icon, bell icon before the next
  bill.

## 34. v1.15 In-app scan camera

Design: "Scan button concept" canvas, screen 3. Scan › Scan a receipt opens
`ScanCameraPage` (camera package) instead of the phone's camera app:
- Full-screen viewfinder with green corners. A few times a second
  (every 450 ms) the live picture is read with ML Kit (NV21 frames →
  `InputImage.fromBytes`, rotation from the sensor; portrait locked).
- Lines it sees get faint outlines; the line holding the total gets a
  green box, the date a light-green one (`_TextBoxesPainter`, same
  coordinate mapping as ML Kit's example).
- A live chip: "Looking for a receipt…" → "Looking for the total…" →
  "Total found: ₱500.00" → "… · hold still" once the same total shows on
  consecutive frames; the shutter glows then.
- Light (torch) toggle; Choose photos instead; Type it instead.
- The shutter takes a full photo, which is read again (`ReceiptReader`)
  for Check and save.
- If the camera can't start (no permission, error), the screen says why and
  offers "Use the phone's camera" (the old image_picker flow).
- The camera is released when the app is paused and reopened on resume;
  `_starting` stops the permission prompt's pause/resume from opening two.
- CI adds the CAMERA permission.

## 35. v1.16 Spending chart

Design: "Spending chart" canvas. A Spending card on the Dashboard (Today
view, current month) with four ranges (`widgets/spending_card.dart`,
totals in `domain/spending.dart`, unit tested). Everyday = Daily +
One-time; bills and loans = Bill + Loan payment; income, loans received
and adjustments are not spending.
- **30 days:** a bar per day of everyday spending, the dashed Safe to
  spend line, days over it in orange, tap a bar for its day and amount;
  bills and loans listed under the chart.
- **Weeks:** this month's quarter-month blocks (1–7, 8–14, 15–21, 22–end)
  beside last month's in grey, the current block striped; the line under
  the total compares month-to-date with last month by the same date.
- **Months:** the last 12 months, everyday with bills and loans stacked on
  top, current month striped; highest and lowest full month.
- **Quarters:** Q1–Q4 of this year, totals over the bars; compares the last
  two full quarters and gives the bills-and-loans share.

## 36. v1.17 Receipts recorded as the right loan or bill payment

`domain/receipt_match.dart` (unit tested) `matchPayment(guess,
candidates)`; candidates from `AppState.paymentCandidates` (loans with a
balance, expected = this month's suggested payment; active bills,
expected = the bill amount).
- By name: every identifying word of the loan or bill name (generic words
  like loan, bill, payment, dues dropped) is on the receipt as a whole
  word: "GLoan Dues" → GLoan. Several by name → the one whose expected
  amount matches (within 1% or ₱5); still a tie → no match.
- By amount alone: only when the receipt says loan (or bill / biller) and
  exactly one candidate of that kind expects that amount.
- No match → Daily, as before.

Check and save opens with the type and link set (`initialType`,
`initialLoanId` / `initialBillId`) and the note says "This looks like a
payment for GLoan, so it's set as Loan payment · GLoan." Choose photos:
each draft keeps its match (`ImportDraft.match`, `typeLabel`), "Ticked
ones go in as" only changes unmatched drafts, Fix one offers the matched
type as a chip, and entries are saved with `loanId` / `billId`; the summary
counts loan and bill payments separately.

## 37. v1.18 Savings in Monthly

A savings is a `Bill` with `savings = true` (schema v7:
`bills.savings INTEGER NOT NULL DEFAULT 0`; backup version 6, older
backups read as bills). It works like a bill underneath: it has a
schedule, setting it aside is a `bill` entry linked by `billId`, it leaves
cash, and Left to pay, Safe to spend, Net position and the forecast keep
it aside. What differs:
- Monthly tab: its own **Savings** section under Bills, in the same plain
  style ("1 to set aside · ₱1,000", "All set aside this month"). The
  button says **Set aside**, the chip "✓ Set aside", and each tile adds
  "Saved so far ₱X": every entry ever linked to it
  (`savedSoFar(entries, bills)`, archived savings included).
- Add to Monthly offers Monthly income / Bill / **Savings**; the form
  title says New savings / Edit savings.
- ⋮ menu: **Move to Savings** on a bill, **Move to Bills** on a savings
  (`AppState.setBillSavings`); entries stay linked, so history moves with
  it.
- `MonthSummary.saved` (set aside this month) and `billsPaid` (bill
  entries minus savings); `payBillsLeft` / `savingsLeft` split
  `billsLeft`. `spent` still includes savings so the cash maths is
  unchanged. Dashboard: Left to pay detail "1 bill, 1 savings, 1 loan
  due"; This month shows Bills and Savings as separate lines.
- Spending chart uses `AppState.spendingEntries` (every entry except
  savings), so setting money aside is not spending.
- Entry page labels a savings entry "Savings".

## 38. v1.18 Paid off section on the Loans tab

`domain/paid_off.dart` (unit tested) `splitPaidOff(loans, entries)`:
loans with a balance stay as cards in their usual order; loans with
nothing left go into **Paid off**, most recently finished first
(`finishedMonth` = month of the last loan payment). The section is a card
at the bottom, closed by default: "Paid off · 2" and "₱25,600 paid in
full". Opened, one line per loan (name, "Finished Nov 2026", amount
paid, ›); tapping opens the loan's full card (photo included) with every
payment listed, each opening its entry.

## 39. v1.19 Accounts: where the money is

Plain-language double entry: every entry says which account it touched,
and the balances always add up to the app's cash.
- **Accounts** are the saved accounts (`accounts` table, the QR ones) plus
  the built-in **Cash** (no row; `account_id` null). Schema v8 adds
  `entries.account_id`, `entries.to_account_id`, `entries.usd_amount`,
  `entries.owed` and `accounts.usd`; backup version 7 (older backups read
  as Cash, pesos). Old entries need no migration: they are Cash.
- `domain/accounts.dart` (unit tested): `accountBalances(entries,
  upToDate)` (Cash = `cashKey`), `fundBalances(entries, bills)` →
  `FundBalance` (setAside, taken, putBack, takenToReturn; `balance`,
  `owed`), dollar helpers `toPesoCentavos`, `toUsdCents`, `formatUsd`.
- New entry types, none in the type chips: `transfer` (from
  `account_id` to `to_account_id`; `signedAmount` 0, so no total
  changes), `savingsTake` (out of a savings fund into an account; money in,
  not income; `owed` = "I'll put it back"), `savingsBack` (put back; money
  out, not spending). `MonthSummary.fromSavings` = taken − put back, part
  of `monthChange`. Spending chart and bill status ignore all three.
- **Dollars:** amounts are always stored in pesos. A dollar account (Wise,
  `usd`) shows its balance as `formatUsd(toUsdCents(balance, rate))` with
  "≈ ₱X at ₱64" under it; typing in $ converts at the rate and keeps
  `usd_amount` for the record. One rate in Settings and on Your money
  (`AppPrefs.usdRate`, centavos per $1, default 6400; not in backups).
- **Screens:** Dashboard Cash on hand opens **Your money**
  (`money_page.dart`): total, Move money, Count all, each account (tap:
  Count, Move money from it, Edit, QR), savings funds with what they hold
  and "You owe it ₱X", Dollar rate. `money_sheets.dart`: Move money sheet
  (Between accounts / From savings with the "I'll put it back" switch, on by
  default), Put back dialog (with Keep it), dollar rate dialog. Counting is
  per account (`AppState.countAccount`): the difference is an adjustment on
  that account only. Add entry, Pay, Set aside and Received get From/Into
  account chips (hidden until you add an account; Cash first). A
  "You owe Savings ₱X" card sits above Safe to spend (Later hides it until
  the app restarts). "Saved so far" on Monthly is now what the fund holds.
- Transfers and savings moves can't be edited, only deleted and made
  again. An account with entries can't be deleted.

## 40. v1.20 Owed: I owe and Owed to me

The Loans tab is now **Owed**, with a segmented switch (`owedShowsToMe`,
which the Add button reads).
- **Debts** (schema v9: table `debts` — name, kind, amount, created,
  due_date, note — and `entries.debt_id`; backup version 8, older backups
  have none) hold people and jobs. Loans keep their own table and cards.
  `DebtKind`: `lent` and `job` (owed to you), `borrowed` and `later` (you
  owe).
- Entry types `lent`, `collected`, `borrowed`, `repaid` (`isDebtMove`): money
  moves but it is never income or spending; `MonthSummary.fromPeople` is
  part of `monthChange`. Lending or borrowing writes the opening entry with
  the debt in one transaction (`insertDebtWithEntry`). Paying a debt:
  `collected` for lent money, an **income** entry for a job, `repaid` for
  borrowed money, a **one-time** spend for pay later (`paymentTypeFor`).
- `domain/debts.dart` (unit tested): `debtPaidTotals`, `debtRemaining`,
  `iOweTotal`, `owedToMeTotal`. `computeSummary(debts:)` adds what you owe
  people to **Still owed** (so Net position on the Dashboard includes it).
- **I owe:** "You owe" (loans + people), loan cards (`LoanCards`), People
  with Pay back, money taken from your own savings (shown, not in the
  total), Paid off loans, and Paid back people. **Owed to me:** Lent money
  and Waiting for payment, each with Collect (partial is fine), and
  Collected. Tapping a row opens `DebtPage`: what's left, history, delete
  (removes its entries too).
- **Your money** leads with **Net worth** = Cash on hand + Savings + Owed
  to you − loans − what you owe people.

## 41. v1.21 Everyday budget, number-first Hold off, Kept in

- **Everyday budget:** one monthly amount for daily and one-time spending
  (bills, loans and savings have their own plan). Stored in the new
  `settings` table (schema v10, backed up as `settings` in backup version
  9): `everyday_budget`, `budget_warn`, `budget_warned_month`,
  `budget_warned_at`. `domain/budget.dart` (unit tested):
  `everydaySpentIn`, `BudgetStatus` (left, over, overBy, nearly at 80%,
  used, perDay over the days left), `budgetStatus`, `budgetHints` (last
  month, average of the last three months that had spending).
- **Screens:** Dashboard card under Safe to spend (current month, only
  with a budget): what's left or "over budget", a bar (green, orange from
  80%, red over), "₱3,200 spent · 11 days left · about ₱430 a day"; tap to
  edit. Monthly tab starts with an Everyday budget section (Set a budget /
  Edit). `budget_sheet.dart`: amount, hints, Warn me at 80%, No budget.
- **80% reminder:** `DeviceSync._budgetReminder` adds one reminder (id
  yyyymm×10+9) 20 seconds after spending first reaches 80% in a month, when
  Reminders are on and the budget asks for it; it stays in the list for the
  month so later pushes don't cancel it.
- **Hold off, number first:** Safe to spend when short shows "₱6,458
  short" with "Hold off spending…" under it. The widget shows "₱6,458"
  + "short" in red; when you're over the everyday budget (and not short)
  its title becomes "Everyday budget" with "₱650" + "over budget" in
  orange (`title` key; `widget_title` in both layouts; the small widget's
  amount auto-sizes).
- **Kept in:** a savings fund can say where its money is (`bills.kept_in`),
  shown as "Saved so far ₱6,000 · in GoTyme" and on Your money.

## 42. v1.22 Tiles you can tap

The Dashboard is now Safe to spend, the everyday budget and the four tiles,
with no scrolling. Each tile's detail line ends with "›":
- **Cash on hand** → Your money.
- **Still owed** → the Owed tab on I owe (`HomeShell.showTab`, which other
  screens use to switch tabs).
- **Left to pay** → `_LeftToPaySheet`: bills, loan payments and savings
  still due this month, each with Pay / Set aside, and a link to Monthly.
- **Net position** → `MonthPage`: how it's worked out (cash on hand − bills
  and savings left − still owed), the This month breakdown and the
  Spending chart, which moved off the Dashboard.

## 43. v1.23 Profiles ("books")

Separate sets of everything: accounts, entries, bills, loans, Owed,
savings, budget and receipt photos.
- `data/books.dart` (unit tested): `Book` (id, name, optional own PIN as a
  salted SHA-256), `BookStore` (`books.json` in the documents folder; no
  file means one book, "Personal"). Book 1 keeps the original files
  (`finance.db`, `receipts/`), so nothing moves for people with one book;
  others use `finance_<id>.db` and `receipts_<id>/`.
  `openAppDatabase(fileName:)` and `PhotoStore.open(folder:)` take them.
- `state/books_controller.dart`: owns the open book's database, AppState
  and DeviceSync. Switching opens the other database, builds a new
  AppState and DeviceSync (so the widget and reminders follow the open
  book), bumps `generation` and the app rebuilds from the Dashboard
  (`BooksApp` keys `FinanceApp` by it); the old database closes after the
  frame. `BooksScope` gives screens the controller. A book with its own PIN
  is never opened at start: the app starts in book 1 and asks for the PIN
  when you switch. Book 1 uses the app lock instead of its own PIN.
- **Screens** (`books_pages.dart`): with more than one book the Dashboard
  title is the book's name with ▾, opening Switch books; New books (name,
  start with nothing or a copy of your account names at ₱0, optional own
  PIN); Settings › Books (open, rename, add/remove PIN, delete with
  confirmation; not book 1, not the open one).
- Backups and CSV exports are per book.

## 44. v1.25 Grouped cards and parallax headers (Entries, Monthly)

Tried first behind test switches: v1.24 had parallax on the Dashboard and
app-wide card shadows (dropped, they didn't feel better); v1.24.1 had
Grouped cards on Entries and Monthly (kept). v1.25 makes the grouped look
standard and removes the switch (the old prefs.json keys are ignored).

- **GroupCard** (widgets/group_card.dart): rows (ListTiles) in one card,
  rounded 20, with thin inset lines between rows. Light mode: white
  (surfaceContainerLowest) on two very light green-tinted shadows (1 px
  and 18 px blur). Dark mode: surfaceContainerHigh, no shadow.
- **Entries:** each day's rows in one GroupCard under its day header.
- **Monthly:** the rows of each section (Everyday budget, Monthly income,
  Bills, Savings) in one GroupCard; space between sections instead of
  dividers. Archived lists stay outside the cards.
- Both pages sit on `groupedPageColor` (surfaceContainerLow), and the app
  bar takes the same colour on those two tabs.
- **ParallaxHeader** (widgets/parallax_header.dart): the first child of
  the list (Entries: month, filter chips, total; Monthly: month). It reads
  the scroll position of the list it is in (`Scrollable.maybeOf`), moves
  its content down by half the scroll offset (so it travels at half speed)
  and fades it out over 180 px. A ClipRect keeps the content inside the
  header's own space, so it slips away behind an edge rather than showing
  through between cards. Phones set to reduce motion get a plain header.

v1.25.1 uses ParallaxHeader on the other summary screens too, so scrolling
feels the same everywhere: Dashboard (month, then Today / Plan ahead, each
in its own header), This month (Net position card), Owed (I owe / Owed to
me switch), a debt's page (amount left) and Your money (Net worth card).
Forms, Settings and the QR accounts list have no summary on top and keep
a plain list.

v1.25.2 smooths the motion after a screen recording showed it jumping on
the Dashboard, which only scrolls a little. The ClipRect is gone (the
header was being cut off while it sank inside its own box), the header now
lags by 25% instead of 50% (it drifts up at 75% of the scroll speed), and
the fade is eased (Curves.easeOut over 140 px). The child sits in a
RepaintBoundary, so scrolling only moves and fades an already-drawn layer.
The Dashboard's month and Today / Plan ahead rows are one header again, so
they move together.

## 45. v1.25.3 Screens stay above the system bar

Newer Android draws apps edge to edge, under the system navigation bar.
The tabs were fine (the NavigationBar takes the inset), but screens opened
on top of them, like the Calculator, had their bottom under the Android
buttons. Every pushed screen's body is now wrapped in
`SafeArea(top: false)`: Calculator (all four tabs), Settings, Your money,
This month, the bill, loan, account and entry forms, entry and loan
details, a debt's page, Accounts, Books, New book and Set due days. iPhone
gets the same gap above its home bar. Screens that already had a bottom
bar or their own SafeArea (Confirm payment, Import, PIN, lock, camera)
are unchanged.

## 46. v1.26 Quality of life

- **Month bar always visible** (Dashboard, Entries, Monthly):
  `PinnedMonthBar` puts `MonthSwitcher` above the page's list in a Stack,
  so the list scrolls under it; a NotificationListener turns on a thin
  shadow once anything has slid under. Entries hides the bar on "All
  months" and while searching. `MonthSwitcher` (52 px): arrows, a swipe
  left or right on the bar (velocity over 250), tap the month for the
  month picker, and "Back to Dec" when another month is showing. The
  inline Owed › Loans month switcher uses the same widget.
- **Month picker** (`showMonthPicker`): a year with its twelve months in a
  4×3 grid. `AppState.monthsWithEntries` greys out months with no entries;
  this month has an outline; the selected month is filled.
  `AppState.showMonth` jumps there.
- **Tap the tab again to go to the top**: `tabReselect` (a ChangeNotifier
  in widgets/tab_scroll.dart) is fired by the tab bar; each tab's list is
  built through `TabScroll(tab:)`, which owns its ScrollController and
  animates to 0 (jumps under reduce motion).
- **Small Add button**: the shell listens for UserScrollNotifications;
  scrolling down sets `isExtended: false` on the Monthly and Owed Add
  buttons, scrolling up (or reaching the top, or switching tabs) brings
  the label back.
- **Undo** (`showUndo` in widgets/dialogs.dart, 5 seconds, closed by hand
  as newer Flutter keeps action snack bars open):
  - Delete (entry page, or long-press › Delete) no longer asks first:
    `deleteEntryWithUndo` deletes with `keepPhoto: true`, Undo calls
    `restoreEntry` (inserts the same row and id back), and once Undo is
    gone `dropPhoto` deletes the photo file if no entry uses it.
  - Pay, Set aside and Received: `saveEntry` now returns the entry's id;
    Confirm payment shows "Paid ₱3,000" with Undo, which removes that
    entry (`deleteEntriesById`).
- **Search in Entries** (domain/search.dart, `entryMatches`): looks through
  every month; matches every typed word against the title, note, type and
  account, or an amount ("289", "₱2,140", "289.50"; whole pesos match as
  you type). The search field replaces the filter chips.
- **Long-press an entry**: Edit, Copy as new (QuickAddPage `copyOf`: same
  type, amount, note, bill or loan, account, dated today, no photo; only
  for kinds you can add by hand) and Delete (with Undo).
- **Compare to last month** in the Spending chart's Months view: everyday
  spending this month so far against last month by the same date
  (`monthToDate`), and the last full month against the one before.
  Dashboard tiles stay as they were.
- **Vibration**: a light tap on Pay, Received, Set aside, Save and Delete,
  and a selection click when the month changes.
- **Salary row**: the Received chip is a small outlined pill and the
  amount line stays on one line.

## 47. v1.26.1 Coin pal icon, delete confirmation, save pulse

- **App icon: Coin pal** (a smiling gold coin peeking out of a pocket, on
  green). ci/android/res holds legacy and round PNGs for every density,
  an adaptive icon (mipmap-anydpi-v26: background colour #1F6B45, the
  mascot as foreground inside the 66 dp safe zone, and a one-colour
  monochrome layer for Android 13+ themed icons) and `ic_stat_coin`, a
  white coin-and-pocket silhouette used as the reminders' notification
  icon. The source drawing and its Happy / Wink / Yay moods are in
  docs/brand/ for later in-app use.
- **Delete asks again**: `askDeleteEntry` ("Delete this entry?") runs
  before every delete (entry page and long-press); Undo stays as a backup.
  Pay, Received and Set aside always kept their confirm screen.
- **Save pulse** (widgets/save_pulse.dart): with the light vibration on
  Pay, Received, Set aside and Save, a green check pops in mid-screen and
  a soft ring grows and fades (800 ms) on the root overlay, so it keeps
  playing after the page closes. Ignores taps; skipped under reduce
  motion.

## 48. v1.27 Playful premium look

From the "Playful premium" mockup (calm, premium surfaces with tactile,
playful touches). The middle Scan button is unchanged.

- **Fonts, bundled** (fonts/, OFL): Outfit 600–800 for titles and big
  numbers (`displayFont`, via the text theme's display/headline/titleLarge
  styles), Inter 400–700 for everything else (`bodyFont`). Neither Outfit
  nor Inter-Latin has ₱, so every style falls back to `InterExt` (Inter
  Latin Extended), which does. Converted from @fontsource woff2 with
  fontTools.
- **Colours** (`appColorScheme`): warm ivory page #F6F4EF, white cards
  (surfaceContainerLowest/Low/Container) with a 1 px #E6E1D8 border
  (outlineVariant), ink #1F1E1B, muted #6B665C, one green #1F6B45 with
  tint #E3EEE6. No surface tint anywhere. A warm dark scheme to match.
- **Components** (`buildTheme`): cards radius 20 with a border and no
  elevation; stadium buttons; filled white inputs radius 14; pill chips;
  ivory sheets and dialogs; floating dark snack bars with a mint action;
  app bar on the page colour with no scroll tint; white tab bar with a
  thin top line (home_shell); Scan keeps its green circle, now with a
  soft green glow. GroupCard uses the same border instead of a shadow,
  and grouped pages sit on the page colour.
- **Dark Safe to spend card** (Dashboard `_SafeToSpendCard`): near-black
  hero card, "SAFE TO SPEND" label and payday countdown, the amount in
  Outfit 800 (red-ish when short, amber when nothing spare), a status
  chip (Bills covered / Hold off spending / Nothing spare), the sentence,
  and "See how ›". Tapping anywhere opens the same explanation.
- **Add entry** (QuickAddPage): the amount is shown big ("How much?") and
  typed on `KeycapPad`: 1–9, ".", "0", "00", + − × and ⌫ (hold to clear),
  keys that press down 4 px and click. Sums still work ("= ₱605" shows
  under). For a daily or one-time spend dated today, "Safe to spend after
  this" shows the new amount a day, or how far short it would leave you
  (`safeAfterSpending` in calc.dart). Types are tiles (TypeSelector), three
  to a row, with a check badge. Save is a big green "✓ Save ₱X" at the
  bottom; the pad hides while the phone keyboard is up for the note.
- **Monthly**: Pay / Set aside buttons are near-black; paid rows show a
  tilted green PAID (or SAVED) stamp (`PaidStamp`), which drops in with a
  bounce when a row is paid while on screen (`StampSwitcher`).
- **Tab pop**: the selected tab icon (`PopIcon`) pops 0.82 → 1.14 → 1 as
  Material's pill grows behind it. Still under reduce motion.

## 49. v1.28 Quality of life and polish

**Launch actions.** A widget, app icon shortcut or notification opens the
app with an intent extra `launch` = `scan` | `add` | `count` | `monthly`
(`ci/android/Launch.kt`, one PendingIntent request code per action so
extras never mix). `MainActivity` keeps it in `pendingLaunch` (only on a
fresh `onCreate`, and on `onNewIntent`, which also calls `launch` on the
channel). `HomeShell` asks with `takeLaunch` after its first frame, on
resume and on `launch`; when the app is locked it waits for the unlock.

**Widgets.** `ScanWidget` (green square with Coin pal; scan button only
below 100 dp) opens the scan camera. The Safe to spend widget is now the
near-black card from the app, with a green Scan button (`widget_scan`).

**Shortcuts.** Dynamic shortcuts (API 25+) set in `MainActivity.onCreate`:
Scan a receipt, Add a spend, Count my cash.

**Hide amounts.** `lib/ui/privacy.dart`: `amountsHidden` (a ValueNotifier,
started from `AppPrefs.startHidden`) and `peso()`, used instead of
`formatPeso` on the screens you look at (Dashboard, Entries, Monthly, Owed,
Loans, Your money, the chart). Forms always show real amounts. The eye
calls `AppState.refreshView()` so every screen that reads AppScope redraws.

**Recent and usual.** `lib/domain/recent.dart`: `recentSpends` (newest
three daily / one-time spends with a note, one per note) for the "Again?"
chips, and `usualAccount` (account on the newest entry of a type) as the
default account on a new entry until you pick another.

**Nudges.** `paydayReminders` (8 am on each monthly income's day, this month
and next, unless received; id kind 3; tap opens Monthly) and
`checkInReminders` (next 7 evenings at the chosen time, skipping days with
a spend; id kind 4; tap and the "Add a spend" button open Add entry). Both
go through the existing reminder list; `Reminders.kt` now carries
`action`, `button` and `buttonAction`.

**Weekly backup.** `BooksController.weeklyBackup()` runs when a book opens
and on resume: if the last one for this book is 7+ days old, it builds the
zip and `saveBackup` copies it with MediaStore into Download/Finance
backups as `finance-<book>-yyyy-MM-dd.zip`, deleting older ones of that
book past four (Android 10+, no permission). Time kept in `AppPrefs`.

**Theme.** `AppPrefs.theme` (light / dark / system) drives `themeMode`;
the MaterialApp sits in a ListenableBuilder on the prefs.

**Coin pal and wins.** Mascot PNGs in `assets/mascot/`. `EmptyState` now
shows Coin pal with a title and a dark button; `TipCard` is a one-time tip
(closed tips kept in `AppPrefs`). `AppState.celebration` is set when a loan
payment or a debt payment brings the balance to zero; `HomeShell` shows
`showCelebration` (Coin pal "yay" with painted confetti) once the payment
screen has closed.

**Motion.** Safe to spend counts to its new value (TweenAnimationBuilder,
700 ms); tabs fade and slide 1.5% up (220 ms); chart bars grow from the
bottom (600 ms) and replay on range change. All skip under reduce motion.

**New book setup.** `setup_page.dart`: three steps (money now per account,
monthly income with day, monthly bills with day), each optional, Skip at
the top. Done saves accounts, counts (as adjustments), incomes and bills
(start date from `startDateForDueDay`). Opens once after creating a book,
and on a first start with an empty book.

## 50. v1.28.1 One copy of the app

`flutter create` now gives MainActivity `android:taskAffinity=""`. With no
affinity, every intent started with FLAG_ACTIVITY_NEW_TASK (the Scan
widget, the Safe to spend widget, app icon shortcuts, notification taps)
opened a new task, so several copies of the app ran at once, each with its
own Flutter engine and database connection. The build now removes that
attribute, so the default affinity (the package) applies: those taps bring
back the running app (singleTop + CLEAR_TOP delivers onNewIntent).

## 51. v1.29 Leftovers from the polish batch

- **Nothing today.** `Reminder.dismiss` adds a second notification button
  (check-in only) that sends `finance_tracker.DISMISS` to
  `ReminderReceiver`, which cancels that notification. Buttons that open
  the app pass the notification id as the `notification` extra and
  `MainActivity` cancels it.
- **Under budget.** `budgetWin` (reminders.dart): last month's daily and
  one-time spending was above zero and within the everyday budget, and
  that month wasn't cheered yet (`budget_cheered_month`, per book).
  `HomeShell` calls `AppState.checkBudgetWin()` on open (not on a brand
  new book), which sets `celebration`.
- **Theme cards.** Settings › Look shows three small pictures of the app
  (light, dark, half and half for Phone) with the selected outline and
  check badge from the type tiles.

## 52. v1.30 Privacy everywhere and the money summary

- **Eye on every tab.** `HomeShell._actions()` puts the eye first on all
  four tabs. Showing amounts goes through `confirmShowAmounts`
  (`privacy_gate.dart`): biometrics if on, else the PIN, only when the app
  lock is on. Hiding never asks.
- **Widget.** `DeviceSync.widgetData()` sends ₱•••• as the big number while
  `amountsHidden` is on; the eye calls `refreshView()`, which re-pushes.
- **Import summary.** The "Added N entries" page uses `peso()`.
- **Money summary.** `moneySummaryText` (`state/money_summary.dart`) builds
  plain text for an AI chat: money per account, Safe to spend, due before
  payday, net worth, upcoming dues, income, regular bills, loans, people,
  the month shown and the budget. Dashboard's "Copy my money summary" puts
  it on the clipboard (asks for the PIN first while hidden).
- **Buttons.** Side-by-side Outlined + Filled rows are 2:3 and their label
  scales down instead of wrapping (large font sizes).

## 53. v1.31 Better scan

- **Reading transfers.** `domain/receipt_transfer.dart`: `findTransfer`
  (a "Transfer to / Sent to / Recipient" label, then the first line that
  reads like a name, skipping bank lines and account numbers; the bank
  line becomes `recipientBank`). `parseReceipt` stores it on the guess and
  uses the person as the store.
- **From account.** `sourceLines` are the "sent via / paid with / paid: /
  transfer from" lines (and the line under). `matchAccount` checks them
  first, else an account named exactly once anywhere that isn't where the
  money went. `matchToAccount` finds the receiving bank among your
  accounts. Add entry (single store scan) and Check and save both use it;
  otherwise the usual account.
- **Bills.** `matchPayment` ignores source lines, and a transfer to a
  person matches only by its recipient, so "Sent via BPI" no longer picks
  a bill called BPI.
- **What was this?** `ImportDraft.kind` (`TransferKind`: spend, lent,
  paidBack, own) is needed before a person transfer can be added
  (`reviewDrafts` marks it Needs a fix). Saving: spend → an entry with its
  account; lent → `addDebt` (Owed to me, optional pay-back date); paid back
  → `payDebt` on the picked I owe item; own → `transferMoney`. Each keeps
  the receipt photo; Undo all removes the entries and the new Owed items.
  A single scan of a transfer opens Check and save for that one photo.

## 54. v1.32 Just count my money, and the Daily result

- **Daily result** (`domain/daily_result.dart`): for each day of the month
  up to today, `earned` = the day's share of active monthly incomes,
  `fixed` = the day's share of `fixedCostsIn` (non-savings bills due that
  month + the installment of each loan still being paid), `spent` = daily
  and one-time entries that day, `extra` = income entries with no income
  source (a sideline) on their day. Shares split the month total exactly
  (`_share`). Bill and loan payments themselves aren't counted again.
  `AppState.dailyResultFor`, the Daily result page (bars up/down, tap a
  day) and a Today tile on Dashboard; also a line in the money summary.
- **Count mode** (`AppPrefs.countMode`, asked on first start and in
  Settings › How you keep track). `AppState.saveCount`: per account, a drop
  becomes `daily` entries ("Counted spending") spread over the days since
  `last_count` (`spreadOverDays`, at most 14); a rise is set with an
  adjustment. The "Count my cash" shortcut opens it in count mode.
- **Count mode home**: "Will I make it to payday?" (Yes / No from Safe to
  spend), "Can I buy it?" (`safeAfterSpending` on the typed price), and
  tiles for the last count and today's result. Log mode keeps the Safe to
  spend card, with the Today tile under it.

## 55. v1.33 Financial statements

- **Categories** (`lib/domain/categories.dart`): `ExpenseCategory` (Food,
  Rent, Utilities, Communication, Transportation, Education and kids,
  Medical, Household and personal, Recreation, Miscellaneous). Shown as
  "<label> expense" in statements. `entries.category` (DB v11, TEXT, may
  be null). `guessCategory` checks the remembered map first (setting
  `category_memory`, JSON of note key → category), then whole-word store
  words. Add entry and Check and save show `CategoryPicker` chips for
  daily and one-time spends; the pick follows the note until you change
  it, and a change is remembered for that note.
- **Statements** (`lib/domain/statements.dart`), all pure and tested:
  - `incomeStatement`: income by source ("Salary income", "Other
    income"), expenses by category. Bills use their name to guess a
    category; savings bills and loan payments are left out (a loan
    payment lowers Loans payable). Unsorted spends are "Not sorted";
    count-mode spending is "Counted, not sorted".
  - `cashFlowStatement`: every `EntryType` goes to operating, investing
    (savings, lending) or financing (loans, borrowing) with its
    `signedAmount`, so beginning + net change = end cash (cash and
    accounts, not savings funds).
  - `balanceSheet` as of a date: cash, each account, savings, receivables;
    loans payable per loan and payable to people. Net worth change over a
    month equals net income unless a new loan or a correction landed.
- **Screen** (`lib/ui/statements_page.dart`): tabs Income / Cash flow /
  Balance, month arrows, Month/Year on the income statement, a "vs last
  month" column (green when better; for expenses, down is better),
  negatives in brackets. Copy for AI (`statementsText`) and Save as PDF
  (`statementsPdf`, package `pdf`, Inter TTFs so ₱ prints) asking for the
  PIN first when amounts are hidden.
- **Dashboard**: Net position now shows net worth and opens the Balance
  sheet; a Financial statements card shows net income, net change in cash
  and net worth for the month open, plus a link to the old month page.
  Copy summary gains an income statement line.

## 56. v1.33.1 One-time or installment, and back to Today

- **I owe has one way in.** The Add button (`showAddOwed`) opens
  `LoanFormPage` on I owe; the sheet is only for Owed to me now.
  `DebtKind.borrowed` and `later` can't be picked any more but stay in the
  code: items added before keep their Pay back / Pay buttons, history and
  backups. `LoanPlan.full` reads "One-time" and `monthly` "Installment"
  (database values unchanged).
- **Loan form:** One-time or Installment first (One-time by default; the
  loan calculator still opens it on Installment). One-time has a single
  "Pay by" box: a picked day sets `start_month` and `due_day`, the x goes
  back to any day that month. "Add this money to my balance" picks the
  account (`saveLoan(accountId:)`). Off = an item you're paying off, or a
  loan from before the app: a liability with no money added, so net worth
  drops by the whole loan and no expense is recorded.
- **Scanned pay backs:** "Who did you pay back?" lists open loans as well
  as older I owe items, the ones with the person's first name on top
  (`samePerson`). Picking a loan sets `ImportDraft.paidLoanId` and saves a
  `loanPayment` (`entryType`, `isPlainEntry`).
- **Today / Plan ahead** is a `ValueNotifier` owned by `HomeShell`. Leaving
  Dashboard, or pressing it again, sets it back to Today; if Plan ahead had
  moved to a later month, pressing Dashboard goes back to this month too.
  An older month you were looking at stays.
- **Fixed from v1.33:** `saveEntry` and `addEntries` rebuilt the entry
  without `category`, so a picked category was lost (spends with a note
  were still sorted by the note).
- **Tests on real screens:** `test/support/fake_app.dart` has in-memory
  stand-ins (`FakeRepository`, settings, books, lock) and `pumpApp`, which
  shows a screen at 360 x 780 with the app's own fonts, so a row that
  spills over fails the test.

## 57. v1.33.2 Fits the phone, and items bought with a loan

- **Bottom sheets** all open with `showAppSheet` (`widgets/app_sheet.dart`).
  From Android 15 the app is drawn behind the phone's own buttons, and
  `showModalBottomSheet` leaves the bottom to you, even with
  `useSafeArea`. `showAppSheet` keeps every sheet above the phone's
  buttons and the keyboard. A test fails if a sheet is opened any other
  way.
- **Cards** in a list share one `cardMargin` (`theme.dart`): 16 at the
  sides, 12 between. List rows have 16 on both sides (`listTileTheme`).
- **Amounts never break over two lines.** Tiles and statement columns
  shrink a long amount instead. The "vs last month" column is in whole
  pesos.
- **Items bought with a loan** (`loans.got_item`, `loans.category`, DB
  v12). The loan form asks "What did you get?":
  - Money: added to the account you pick (a `loanReceived` entry).
  - An item: no money comes in; `incomeStatement(loans:)` counts the full
    price as an expense on the day you got it, in its category (picked, or
    guessed from the name). Paying it back is not an expense. Cash flow
    doesn't change on that day.
  - Older loan: from before the app; a liability only, as before v1.33.2.
    Loans already in the app stay this way until you edit them.
- **Statements:** Net loss says how much more was spent than came in,
  instead of a negative savings rate. The PDF puts the Balance sheet on
  its own page.
- **Tests on a copy of a real phone.** `test/support/fake_app.dart` is
  360 x 800 with a status bar and three Android buttons.
  `support/sample_book.dart` is a full made-up book, and
  `support/places.dart` lists every page and sheet and how to open it.
  `test/layout_test.dart` opens each one, scrolls it half a screen at a
  time and checks that:
  - nothing you can tap is behind the phone's buttons;
  - cards line up and are 12 apart;
  - amounts are whole and on one line;
  - sheets with a text box stay above the keyboard.

  New pages and sheets go in `places.dart`.

## 58. v1.34 Everyday budget widget

Design: "Finance tracker: budget widget" canvas. Native, in
`ci/android/BudgetWidget.kt`, in the same card style as Safe to spend.

- **Data:** `DeviceSync.widgetData()` sends `budget`, `budgetSpent`
  (centavos, "0" = no budget), `budgetMonth` and `budgetHidden` with the
  Safe to spend data.
- **Worked out in the widget**, so it's right between app opens: days left,
  the amount a day (whole pesos, rounded down) and the new month, which
  starts at the full budget until the app sends new numbers. It redraws
  about once an hour. The 80% and over rules are the same as
  `BudgetStatus`; change both together.
- **Layouts by size:** under 135 dp tall is slim, under 250 dp wide is
  small, else wide. No budget uses `budget_widget_empty.xml`.
- **Nothing is cut:** the amount is measured and made smaller until it fits
  with the words beside it. With large text the side text goes first.
- **Bar:** three `ProgressBar`s, one per colour, one shown. A widget can't
  recolour a bar before Android 12.
- **Taps:** the card launches `budget` (`HomeShell._openBudget`: Dashboard
  with the budget sheet, after the PIN when locked). + launches `add`.
- **Checked on an Android 15 emulator** at 360 x 800 with the three Android
  buttons, normal and large text: every size and state, setting a budget
  from the widget, and +.
