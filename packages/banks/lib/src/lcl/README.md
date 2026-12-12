# LCL plug-in

Reads the **CSV export** of an LCL current account (`csv/reader.dart`), format `lcl-account`, EUR. No PDF reader
yet.

| File | Lines | Checks |
|------|-------|--------|
| `T_cpte_<agency>_<account>_du_<start>_au_<end>.csv` | first and last: `date;balance;;<agency> <account>` (opening, closing); between: 8 columns — date, amount, type, empty, description (money out), description (money in), LCL category code and name (ignored) | opening balance + every line = closing balance |

Exactly one of the two description columns is filled; ATM withdrawals and card refunds sit in the "money in" one,
so the sign comes from the amount only. Card lines (`CB  <merchant, 16 characters> DD/MM/YY`) give the purchase
date (`date`), the column-1 date becomes `postedDate`. Account ref: `account-` + the last 4 digits of the account
number.

Rules: `lclCsvRules` (descriptions; the type column is not reliable — card fees are typed `Virement`). Transfers
other than Wero (`VIR SEPA`, `VIR INST`, `VIR.PERMANENT`) can go to a person, a business or the owner's account
at another bank: counted as expenses with no category, sorted in review. A line no rule knows refuses the file.

## Why not the OFX export

LCL's OFX has the same lines (`TRNTYPE`, `DTPOSTED`, `TRNAMT`, `NAME` = the CSV description) plus a `FITID` that
looks like a hash of the line, but no opening balance: it could only be checked against the previous export. The
CSV checks itself. The generic OFX reader stays in the backlog (B29).
