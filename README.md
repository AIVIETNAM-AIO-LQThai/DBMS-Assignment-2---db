# Assignment 2 – Hotel platform database (MySQL 8)

A multi-property hotel management system in the style of Cloudbeds: all 51 tables of the
Assignment 1 design, sample data, triggers, procedures and functions, and a small web app
that works only through the procedures.

## What is where

| Brief | File | Objects |
|---|---|---|
| 1.1 Tables and constraints | `sql/01_schema.sql` | 51 tables, 107 foreign keys, 173 CHECK constraints, UNIQUE keys, generated columns |
| 1.1 Semantic constraints that need a trigger | `sql/03_triggers_constraints.sql` (+ helpers in `sql/02_helpers.sql`) | plan limits, access grants, status history, segments, check-in/out, billing rules, stock, feedback |
| 1.2 Sample data | `sql/05_sample_data.sql` | 5+ meaningful rows in every table, loaded through all triggers |
| 2.1 Insert / update / delete on one table | `sql/07_procedures_2_1.sql` | `sp_InsertFolioTransaction`, `sp_UpdateFolioTransaction`, `sp_DeleteFolioTransaction` on **FOLIO_TRANSACTION** |
| 2.2.1 Business-rule trigger | `sql/04_triggers_2_2.sql` | a unit is never given to two bookings on the same night, nor while blocked |
| 2.2.2 Derived-attribute trigger | `sql/04_triggers_2_2.sql` | `FOLIO.Balance` (after item/tax amounts), then `RESERVATION.BalanceDue` |
| 2.3 Two query procedures | `sql/08_procedures_2_3.sql` | `sp_SearchFolioTransactions` (JOIN + WHERE + ORDER BY), `sp_RevenueReport` (JOIN + WHERE + GROUP BY + HAVING + ORDER BY) |
| 2.4 Two functions with cursors | `sql/06_functions_2_4.sql` | `fn_QuoteStay`, `fn_OccupancyRate` |
| Presentation statements | `sql/09_demo_tests.sql` | every test with its expected result written next to it |
| 3.1 – 3.3 App | `app/` | Flask web app: transaction list, posting form, reports |

`sql/hotel_pms_full.sql` contains files 01–08 in order, so one run builds everything.

## 1. Build the database

1. Install **MySQL Server 8.0.16 or later** and **MySQL Workbench** (both free; 8.0.16 is the first
   version that enforces CHECK constraints).
2. In Workbench, open `sql/hotel_pms_full.sql` and run the whole script (the lightning icon).
   It creates the database `hotel_pms`. Running it again resets every table to the sample data.
3. Check: `SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = 'hotel_pms';` returns 51.

## 2. Run the demo statements

Open `sql/09_demo_tests.sql` and run one statement at a time (cursor on the statement, Ctrl+Enter).
Statements marked `-> ERROR` are supposed to fail with the message written below them.
The hotel's "today" is **business date 5 Dec 2026** at Riverside Saigon Hotel.

## 3. Run the app

Needs Python 3.10 or later.

```
cd app
pip install -r requirements.txt
set DB_PASSWORD=your_mysql_root_password        (Windows)
export DB_PASSWORD=your_mysql_root_password     (macOS / Linux)
python app.py
```

Then open http://127.0.0.1:5000. Optional settings: `DB_HOST`, `DB_PORT`, `DB_USER` (default `root`), `DB_NAME`.

- **Transactions** (3.2): list from `sp_SearchFolioTransactions` with property, date range, type, status
  and text search; click a column to sort; Edit, Void and Delete on each row; folio balances on top.
- **Post a transaction** and each transaction's page (3.1): insert, update, void and delete through the
  2.1 procedures, with checks in the browser and the database's own error messages.
- **Reports** (3.3): `sp_RevenueReport` (with the HAVING threshold), `fn_OccupancyRate` and `fn_QuoteStay`.
- **Working as** (top right) chooses which user account acts. Try Long (receptionist) and Trang (manager):
  only the manager may void. Huy's account is locked, and Hoa has no billing rights.

## Notes

- Money is in VND, whole numbers. All dates and times are the property's local time.
- Plan limits (rule B3) compare subscriptions with today's real date, so build the database on a computer
  whose clock is after 20 Nov 2026.
- `screenshots/` holds the app screens used in the report.
