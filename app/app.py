"""
Assignment 2 - Part 3: a small web app for the hotel platform database (MySQL 8).

Screens
  /transactions            3.2  list from sp_SearchFolioTransactions (search, filter, sort, void, delete)
  /transactions/new        3.1  insert through sp_InsertFolioTransaction
  /transactions/<id>       3.1  update / void / delete through sp_UpdateFolioTransaction, sp_DeleteFolioTransaction
  /reports                 3.3  sp_RevenueReport, fn_OccupancyRate, fn_QuoteStay

Every write goes through the stored procedures of part 2.1; the app never writes to a table directly.
Database errors raised by the procedures and triggers are shown to the user word for word.

Run:   pip install -r requirements.txt
       set DB_PASSWORD=...        (Windows)   or   export DB_PASSWORD=...   (macOS / Linux)
       python app.py              then open http://127.0.0.1:5000
"""
import os
import re
from datetime import date, datetime
from decimal import Decimal, InvalidOperation

import pymysql
from flask import Flask, flash, redirect, render_template, request, session, url_for

DB = dict(
    host=os.environ.get("DB_HOST", "127.0.0.1"),
    port=int(os.environ.get("DB_PORT", "3306")),
    user=os.environ.get("DB_USER", "root"),
    password=os.environ.get("DB_PASSWORD", ""),
    database=os.environ.get("DB_NAME", "hotel_pms"),
    charset="utf8mb4",
    autocommit=True,
    cursorclass=pymysql.cursors.DictCursor,
)

app = Flask(__name__)
app.secret_key = os.environ.get("APP_SECRET", "assignment-2-demo-key")

TYPES = ["ROOM_CHARGE", "ITEM_CHARGE", "TAX", "PAYMENT", "REFUND", "ADJUSTMENT"]
TYPE_LABELS = {"ROOM_CHARGE": "Room charge", "ITEM_CHARGE": "Item charge", "TAX": "Tax line",
               "PAYMENT": "Payment", "REFUND": "Refund", "ADJUSTMENT": "Adjustment"}
STATUSES = ["PENDING", "POSTED", "VOIDED"]
METHODS = ["CASH", "CARD", "BANK_TRANSFER", "E_WALLET", "OTA_VIRTUAL_CARD"]


# ----------------------------------------------------------------------------- database helpers
class DbError(Exception):
    """A business error from MySQL, carrying the message for the user."""


def connect():
    return pymysql.connect(**DB)


def friendly(err):
    """Turn a MySQL error into a sentence for the user."""
    code, msg = (err.args + (None, None))[:2]
    if code == 1644:                                   # SIGNAL from a procedure or trigger
        return msg
    if code == 3819:                                   # CHECK constraint
        name = re.search(r"'([^']+)'", msg or "")
        return f"The data breaks the rule {name.group(1) if name else ''} of the table."
    if code in (1451, 1452):
        return "This change would leave a reference to a record that does not exist."
    if code == 1062:
        return "This record already exists (duplicate value): " + (msg or "")
    if code in (2003, 1045, 1049):
        return f"Cannot reach the database ({msg}). Check DB_HOST, DB_USER, DB_PASSWORD and DB_NAME."
    return f"Database error {code}: {msg}"


def query(sql, args=None):
    with connect() as cn, cn.cursor() as cur:
        cur.execute(sql, args)
        return cur.fetchall()


def call(proc, args):
    """Call a stored procedure; return the rows of its first result set."""
    try:
        with connect() as cn, cn.cursor() as cur:
            cur.callproc(proc, args)
            rows = cur.fetchall()
            while cur.nextset():
                pass
            return rows
    except pymysql.MySQLError as e:
        raise DbError(friendly(e)) from None


def call_out(proc, args, out_index):
    """Call a procedure that has an OUT parameter and return that value."""
    try:
        with connect() as cn, cn.cursor() as cur:
            cur.callproc(proc, args)
            while cur.nextset():
                pass
            cur.execute(f"SELECT @_{proc}_{out_index} AS v")
            return cur.fetchone()["v"]
    except pymysql.MySQLError as e:
        raise DbError(friendly(e)) from None


def scalar(sql, args):
    try:
        with connect() as cn, cn.cursor() as cur:
            cur.execute(sql, args)
            row = cur.fetchone()
            return next(iter(row.values())) if row else None
    except pymysql.MySQLError as e:
        raise DbError(friendly(e)) from None


# ----------------------------------------------------------------------------- input parsing
def opt_int(value, field):
    value = (value or "").strip()
    if value == "":
        return None
    if not re.fullmatch(r"-?\d+", value):
        raise DbError(f"{field} must be a whole number.")
    return int(value)


def opt_money(value, field):
    """Accepts 1800000, 1,800,000 or 1.800.000 (Vietnamese grouping); a decimal part is passed on as is."""
    value = (value or "").strip().replace(" ", "")
    if value == "":
        return None
    if re.fullmatch(r"-?\d{1,3}(\.\d{3})+", value):     # 1.800.000
        value = value.replace(".", "")
    value = value.replace(",", "")                       # 1,800,000
    try:
        return Decimal(value)
    except InvalidOperation:
        raise DbError(f"{field} must be a number in VND, without a currency sign.") from None


def opt_date(value, field):
    value = (value or "").strip()
    if value == "":
        return None
    try:
        return datetime.strptime(value, "%Y-%m-%d").date()
    except ValueError:
        raise DbError(f"{field} must be a date (YYYY-MM-DD).") from None


def opt_text(value):
    value = (value or "").strip()
    return value or None


# ----------------------------------------------------------------------------- shared page data
@app.template_filter("vnd")
def vnd(value):
    if value is None:
        return ""
    return f"{Decimal(value):,.0f}"


@app.context_processor
def common():
    try:
        accounts = query("""SELECT a.AccountID, a.AccountKind, a.LoginEmail, a.AccountStatus,
                                   COALESCE(CONCAT_WS(' ', p.FirstName, p.LastName), a.AgentName) AS Name
                            FROM USER_ACCOUNT a LEFT JOIN PERSON p ON p.PersonID = a.PersonID
                            WHERE a.AccountID IN (SELECT AccountID FROM ACCESS_GRANT)
                               OR a.AccountID IN (SELECT OwnerAccountID FROM ORGANIZATION)
                            ORDER BY a.AccountKind, a.AccountID""")
        properties = query("SELECT PropertyID, PropertyName, BusinessDate, OrgID FROM PROPERTY ORDER BY PropertyID")
        db_ok = True
    except pymysql.MySQLError as e:
        accounts, properties, db_ok = [], [], False
        flash(friendly(e), "error")
    return dict(accounts=accounts, properties=properties, acting=acting_account(), db_ok=db_ok,
                TYPES=TYPES, TYPE_LABELS=TYPE_LABELS, STATUSES=STATUSES, METHODS=METHODS)


def acting_account():
    return session.get("acting", 7)          # default: Long, front desk agent


def current_property():
    return session.get("property", 1)


@app.post("/acting")
def set_acting():
    session["acting"] = int(request.form["account"])
    return redirect(request.form.get("next") or url_for("transactions"))


# ----------------------------------------------------------------------------- 3.2 list screen
@app.get("/")
def home():
    return redirect(url_for("transactions"))


@app.get("/transactions")
def transactions():
    f = request.args
    filters = dict(property=f.get("property") or str(current_property()), date_from=f.get("date_from", ""),
                   date_to=f.get("date_to", ""), type=f.get("type", ""), status=f.get("status", ""),
                   keyword=f.get("keyword", ""))
    rows, error = [], None
    try:
        prop = opt_int(filters["property"], "Property")
        session["property"] = prop
        d_from = opt_date(filters["date_from"], "From date")
        d_to = opt_date(filters["date_to"], "To date")
        if d_from and d_to and d_to < d_from:
            raise DbError('The "to" date is before the "from" date.')
        if len(filters["keyword"]) > 100:
            raise DbError("The search text can be at most 100 characters.")
        rows = call("sp_SearchFolioTransactions",
                    (prop, d_from, d_to, filters["type"] or None, filters["status"] or None, filters["keyword"] or None))
    except DbError as e:
        error = str(e)
    folios = query("""SELECT f.FolioID, f.FolioName, f.FolioKind, f.Status, f.Balance, r.ConfirmationCode, r.BalanceDue
                      FROM FOLIO f LEFT JOIN RESERVATION r ON r.ReservationID = f.ReservationID
                      WHERE f.PropertyID = %s ORDER BY f.Status DESC, f.FolioID""", (current_property(),))
    live = [r for r in rows if r["Status"] != "VOIDED"]
    totals = dict(count=len(rows), charges=sum(r["Amount"] for r in live if r["TransactionType"] not in ("PAYMENT", "REFUND")),
                  payments=sum(r["Amount"] for r in live if r["TransactionType"] == "PAYMENT"),
                  refunds=sum(r["Amount"] for r in live if r["TransactionType"] == "REFUND"))
    return render_template("transactions.html", rows=rows, filters=filters, error=error, folios=folios, totals=totals)


@app.post("/transactions/<int:tid>/void")
def void(tid):
    try:
        call("sp_UpdateFolioTransaction", (tid, None, None, None, opt_text(request.form.get("reason")), "VOIDED",
                                          acting_account()))
        flash(f"Transaction {tid} was voided, together with its tax lines.", "ok")
    except DbError as e:
        flash(str(e), "error")
    return redirect(request.form.get("next") or url_for("transactions"))


@app.post("/transactions/<int:tid>/delete")
def delete(tid):
    try:
        call("sp_DeleteFolioTransaction", (tid, acting_account()))
        flash(f"Pending transaction {tid} was deleted, together with its pending tax lines.", "ok")
        nxt = request.form.get("next") or ""
        return redirect(nxt if nxt.startswith("/transactions?") else url_for("transactions"))
    except DbError as e:
        flash(str(e), "error")
    return redirect(request.form.get("next") or url_for("transactions"))


# ----------------------------------------------------------------------------- 3.1 form screen
def form_data(property_id):
    """Everything the form needs to offer valid choices for one property."""
    folios = query("""SELECT f.FolioID, f.FolioName, f.FolioKind, f.Status, f.Balance, f.ReservationID, r.ConfirmationCode,
                             r.ArrivalDate, r.DepartureDate, r.Status AS ResStatus
                      FROM FOLIO f LEFT JOIN RESERVATION r ON r.ReservationID = f.ReservationID
                      WHERE f.PropertyID = %s AND f.Status = 'OPEN' ORDER BY f.FolioID""", (property_id,))
    segments = query("""SELECT s.ReservationID, s.RoomLineNo, s.SegmentNo, s.StartDate, s.EndDate, t.TypeCode, rp.PlanCode
                        FROM STAY_SEGMENT s JOIN ACCOMMODATION_TYPE t ON t.TypeID = s.TypeID
                        JOIN RATE_PLAN rp ON rp.RatePlanID = s.RatePlanID
                        WHERE s.PropertyID = %s ORDER BY s.ReservationID, s.RoomLineNo, s.SegmentNo""", (property_id,))
    items = query("""SELECT o.OfferingID, o.OfferingName, ps.Category, ps.UnitPrice, ps.TrackStock, ps.StockQuantity, o.IsActive
                     FROM PRODUCT_SERVICE ps JOIN OFFERING o ON o.OfferingID = ps.OfferingID
                     JOIN PROPERTY p ON p.OrgID = o.OrgID
                     WHERE p.PropertyID = %s AND (o.PropertyID IS NULL OR o.PropertyID = p.PropertyID)
                     ORDER BY o.IsActive DESC, ps.Category, o.OfferingName""", (property_id,))
    taxes = query("""SELECT TaxID, TaxName, Rate, CalcRule, AppliesTo, IsInclusive, ValidFrom, ValidTo FROM TAX_FEE
                     WHERE PropertyID = %s ORDER BY ValidFrom DESC, TaxID""", (property_id,))
    parents = query("""SELECT t.TransactionID, t.FolioID, t.TransactionType, t.ServiceDate, t.Amount, t.Status,
                              COALESCE(o.OfferingName, t.Description, t.PaymentMethod) AS Label
                       FROM FOLIO_TRANSACTION t LEFT JOIN OFFERING o ON o.OfferingID = t.ItemID
                       JOIN FOLIO f ON f.FolioID = t.FolioID
                       WHERE t.PropertyID = %s AND f.Status = 'OPEN' AND t.Status <> 'VOIDED'
                         AND t.TransactionType IN ('ROOM_CHARGE', 'ITEM_CHARGE', 'TAX', 'PAYMENT')
                       ORDER BY t.TransactionID DESC""", (property_id,))
    biz = scalar("SELECT BusinessDate FROM PROPERTY WHERE PropertyID = %s", (property_id,))
    return dict(folios=folios, segments=segments, items=items, taxes=taxes, parents=parents, business_date=biz)


def jsonable(rows):
    out = []
    for r in rows:
        out.append({k: (str(v) if isinstance(v, (date, datetime, Decimal)) else v) for k, v in r.items()})
    return out


@app.route("/transactions/new", methods=["GET", "POST"])
def new_transaction():
    prop = current_property()
    values = dict(request.form) if request.method == "POST" else {"type": request.args.get("type", "ITEM_CHARGE"),
                                                                    "folio": request.args.get("folio", "")}
    data = form_data(prop)
    if request.method == "POST":
        try:
            ttype = values.get("type")
            if ttype not in TYPES:
                raise DbError("Choose a transaction type.")
            folio = opt_int(values.get("folio"), "Folio")
            if folio is None:
                raise DbError("Choose the folio to post to.")
            service_date = opt_date(values.get("service_date"), "Service date")
            amount = opt_money(values.get("amount"), "Amount") if ttype in ("ROOM_CHARGE", "PAYMENT", "REFUND", "ADJUSTMENT") else None
            room_line = seg = item = qty = tax = parent = None
            if ttype == "ROOM_CHARGE":
                seg_key = values.get("segment") or ""
                if not re.fullmatch(r"\d+-\d+", seg_key):
                    raise DbError("Choose the booked room and segment.")
                room_line, seg = (int(x) for x in seg_key.split("-"))
            if ttype == "ITEM_CHARGE":
                item = opt_int(values.get("item"), "Item")
                qty = opt_int(values.get("quantity"), "Quantity")
            if ttype == "TAX":
                tax = opt_int(values.get("tax"), "Tax")
            if ttype in ("TAX", "REFUND", "ADJUSTMENT"):
                parent = opt_int(values.get("parent"), "Related transaction")
            new_id = call_out("sp_InsertFolioTransaction",
                              (folio, ttype, service_date, amount, room_line, seg, item, qty, tax, parent,
                               opt_text(values.get("method")) if ttype in ("PAYMENT", "REFUND") else None,
                               opt_text(values.get("reference")) if ttype in ("PAYMENT", "REFUND") else None,
                               opt_text(values.get("reason")) if ttype == "ADJUSTMENT" else None,
                               opt_text(values.get("description")), opt_text(values.get("late_reason")),
                               acting_account(), None), 16)
            flash(f"{TYPE_LABELS[ttype]} {new_id} was posted.", "ok")
            return redirect(url_for("transactions", property=prop, keyword=""))
        except DbError as e:
            flash(str(e), "error")
    return render_template("form.html", mode="new", values=values, tx=None, data=data,
                           data_json=dict(segments=jsonable(data["segments"]), parents=jsonable(data["parents"]),
                                          folios=jsonable(data["folios"]), items=jsonable(data["items"])))


@app.route("/transactions/<int:tid>", methods=["GET", "POST"])
def edit_transaction(tid):
    rows = query("""SELECT t.*, f.FolioName, f.Status AS FolioStatus, r.ConfirmationCode, o.OfferingName, tf.TaxName,
                           i.DocNo, ua.LoginEmail AS PostedBy, va.LoginEmail AS VoidedBy, p.BusinessDate, p.PropertyName
                    FROM FOLIO_TRANSACTION t JOIN FOLIO f ON f.FolioID = t.FolioID
                    JOIN PROPERTY p ON p.PropertyID = t.PropertyID
                    LEFT JOIN RESERVATION r ON r.ReservationID = t.ReservationID
                    LEFT JOIN OFFERING o ON o.OfferingID = t.ItemID
                    LEFT JOIN TAX_FEE tf ON tf.TaxID = t.TaxID
                    LEFT JOIN INVOICE i ON i.InvoiceID = t.InvoiceID
                    JOIN USER_ACCOUNT ua ON ua.AccountID = t.PostedByAccountID
                    LEFT JOIN USER_ACCOUNT va ON va.AccountID = t.VoidedByAccountID
                    WHERE t.TransactionID = %s""", (tid,))
    if not rows:
        flash(f"Transaction {tid} does not exist.", "error")
        return redirect(url_for("transactions"))
    tx = rows[0]
    children = query("""SELECT TransactionID, TransactionType, Amount, Status, Description FROM FOLIO_TRANSACTION
                        WHERE ParentTransactionID = %s ORDER BY TransactionID""", (tid,))
    values = dict(request.form) if request.method == "POST" else {
        "service_date": str(tx["ServiceDate"]), "quantity": tx["Quantity"] or "",
        "amount": f"{tx['Amount']:.0f}", "description": tx["Description"] or ""}
    if request.method == "POST":
        action = request.form.get("action", "save")
        try:
            if action == "post":
                call("sp_UpdateFolioTransaction", (tid, None, None, None, None, "POSTED", acting_account()))
                flash(f"Transaction {tid} is now POSTED.", "ok")
            else:
                new_date = opt_date(values.get("service_date"), "Service date")
                new_qty = opt_int(values.get("quantity"), "Quantity")
                new_amount = opt_money(values.get("amount"), "Amount")
                new_desc = opt_text(values.get("description"))
                # send only what really changed; the procedure treats NULL as "keep"
                new_date = new_date if new_date and new_date != tx["ServiceDate"] else None
                new_qty = new_qty if new_qty is not None and new_qty != tx["Quantity"] else None
                new_amount = new_amount if new_amount is not None and new_amount != tx["Amount"] and \
                    tx["TransactionType"] not in ("ITEM_CHARGE", "TAX") else None
                new_desc = new_desc if new_desc != tx["Description"] else None
                call("sp_UpdateFolioTransaction", (tid, new_date, new_qty, new_amount, new_desc, None, acting_account()))
                flash(f"Transaction {tid} was updated.", "ok")
            return redirect(url_for("edit_transaction", tid=tid))
        except DbError as e:
            flash(str(e), "error")
    return render_template("form.html", mode="edit", values=values, tx=tx, children=children, data=None, data_json=None)


# ----------------------------------------------------------------------------- 3.3 reports and functions
@app.get("/reports")
def reports():
    a = request.args
    orgs = query("SELECT OrgID, OrgName FROM ORGANIZATION ORDER BY OrgID")
    plans = query("""SELECT rp.RatePlanID, rp.PlanCode, rp.PublicName, rp.PropertyID, p.PropertyName
                     FROM RATE_PLAN rp JOIN PROPERTY p ON p.PropertyID = rp.PropertyID
                     WHERE rp.IsActive ORDER BY rp.PropertyID, rp.RatePlanID""")
    types = query("""SELECT TypeID, TypeCode, TypeName, PropertyID, MaxAdults, MaxChildren FROM ACCOMMODATION_TYPE
                     ORDER BY PropertyID, TypeID""")

    rev = dict(org=a.get("org", "1"), date_from=a.get("rev_from", "2026-11-01"), date_to=a.get("rev_to", "2026-12-31"),
               min_revenue=a.get("min_revenue", "0"))
    revenue, rev_error = [], None
    try:
        min_rev = opt_money(rev["min_revenue"], "Minimum revenue") or Decimal(0)
        revenue = call("sp_RevenueReport", (opt_int(rev["org"], "Organization"), opt_date(rev["date_from"], "From date"),
                                            opt_date(rev["date_to"], "To date"), min_rev))
    except DbError as e:
        rev_error = str(e)

    occ = dict(org=a.get("occ_org", "1"), date_from=a.get("occ_from", "2026-12-01"), date_to=a.get("occ_to", "2026-12-31"))
    occupancy, occ_error = [], None
    try:
        d1, d2 = opt_date(occ["date_from"], "From date"), opt_date(occ["date_to"], "To date")
        for p in query("SELECT PropertyID, PropertyName FROM PROPERTY WHERE OrgID = %s ORDER BY PropertyID",
                       (opt_int(occ["org"], "Organization"),)):
            rate = scalar("SELECT fn_OccupancyRate(%s, %s, %s)", (p["PropertyID"], d1, d2))
            occupancy.append(dict(p, Rate=rate))
    except DbError as e:
        occ_error = str(e)

    q = dict(plan=a.get("plan", "1"), type=a.get("type", "2"), arrival=a.get("arrival", "2026-12-10"),
             departure=a.get("departure", "2026-12-13"), adults=a.get("adults", "2"), children=a.get("children", "0"),
             rules=a.get("rules", "1" if "plan" not in a else ""))
    quote, quote_error = None, None
    if "plan" in a:
        try:
            quote = scalar("SELECT fn_QuoteStay(%s, %s, %s, %s, %s, %s, %s)",
                           (opt_int(q["plan"], "Rate plan"), opt_int(q["type"], "Room type"),
                            opt_date(q["arrival"], "Arrival"), opt_date(q["departure"], "Departure"),
                            opt_int(q["adults"], "Adults"), opt_int(q["children"], "Children"), q["rules"] == "1"))
        except DbError as e:
            quote_error = str(e)
    nights = None
    try:
        nights = (datetime.strptime(q["departure"], "%Y-%m-%d") - datetime.strptime(q["arrival"], "%Y-%m-%d")).days
    except ValueError:
        pass
    max_rev = max([r["NetRevenue"] for r in revenue] or [1]) or 1
    return render_template("reports.html", orgs=orgs, plans=plans, types=types, rev=rev, revenue=revenue,
                           rev_error=rev_error, max_rev=max_rev, occ=occ, occupancy=occupancy, occ_error=occ_error,
                           q=q, quote=quote, quote_error=quote_error, nights=nights)


if __name__ == "__main__":
    app.run(debug=True)
