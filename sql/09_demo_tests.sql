-- =====================================================================================
-- Presentation script: statements that demonstrate parts 2.1 – 2.4 on the sample data.
-- Run ONE statement at a time (MySQL Workbench: put the cursor on it and press Ctrl+Enter).
-- Statements marked "-> ERROR" are meant to fail; the message shown is the point of the test.
-- Some steps change data. To start over, run hotel_pms_full.sql again (it rebuilds everything).
-- The hotel's "today" is business date 2026-12-05 at Riverside Saigon Hotel (PropertyID 1).
-- Accounts used:  6 = Trang (front office manager)   7 = Long (receptionist)
--                 10 = Huy (LOCKED former employee)    12 = Night Audit (service account)
--                 17 = Hoa (room attendant, no billing rights)
-- =====================================================================================
USE hotel_pms;

-- =====================================================================================
-- 2.2.1  Trigger: one unit, one booking per night
-- =====================================================================================
-- Who is in which unit, and which units are blocked
SELECT a.ReservationID, r.ConfirmationCode, r.Status, u.UnitNo, a.FromDate, a.ToDate
FROM ROOM_ASSIGNMENT a JOIN RESERVATION r USING (ReservationID) JOIN ACCOMMODATION_UNIT u USING (UnitID)
WHERE a.PropertyID = 1 ORDER BY u.UnitNo, a.FromDate;
SELECT u.UnitNo, b.StartDate, b.EndDate, b.BlockType, b.Reason FROM UNIT_BLOCK b JOIN ACCOMMODATION_UNIT u USING (UnitID);

-- (a) UPDATE that is fine: move Ms Sato (RSG9C3L1, 10-13 Dec) from unit 302 to the free unit 304
UPDATE ROOM_ASSIGNMENT SET UnitID = 6 WHERE ReservationID = 4 AND RoomLineNo = 1 AND FromDate = '2026-12-10';
-- ... and back
UPDATE ROOM_ASSIGNMENT SET UnitID = 4 WHERE ReservationID = 4 AND RoomLineNo = 1 AND FromDate = '2026-12-10';

-- (b) UPDATE that clashes: give Mr Dubois (RSG6P2D7, 9-11 Dec) unit 302, which Ms Sato has from 10 Dec
UPDATE ROOM_ASSIGNMENT SET UnitID = 4 WHERE ReservationID = 6 AND RoomLineNo = 1 AND FromDate = '2026-12-09';
-- -> ERROR: Unit 302 is already assigned to booking RSG9C3L1 from 2026-12-10 to 2026-12-13.

-- (c) INSERT that clashes: put the family (RSG2B8X5) into unit 301 from 6 Dec while the Smiths are there until 7 Dec
INSERT INTO ROOM_ASSIGNMENT (ReservationID, RoomLineNo, FromDate, ToDate, PropertyID, UnitID, AssignmentType, MoveReason, AssignedByAccountID)
VALUES (3, 1, '2026-12-06', '2026-12-08', 1, 3, 'MOVE', 'GUEST_REQUEST', 6);
-- -> ERROR: Unit 301 is already assigned to booking RSG4K7Q2 from 2026-12-03 to 2026-12-07.

-- (d) UPDATE into a block: stretch Ms Sato's stay in unit 302 over the photo-shoot block on 15 Dec
UPDATE ROOM_ASSIGNMENT SET ToDate = '2026-12-16' WHERE ReservationID = 4 AND RoomLineNo = 1 AND FromDate = '2026-12-10';
-- -> ERROR: Unit 302 is BLOCKED from 2026-12-15 to 2026-12-16: Travel magazine photo shoot

-- (e) INSERT on the other table: block unit 301 for repairs while the Smiths are in it
INSERT INTO UNIT_BLOCK (UnitID, StartDate, EndDate, BlockType, Reason, CreatedByAccountID)
VALUES (3, '2026-12-06', '2026-12-08', 'OUT_OF_SERVICE', 'Leaking shower', 8);
-- -> ERROR: Unit 301 is assigned to booking RSG4K7Q2 from 2026-12-03 to 2026-12-07; move that guest before blocking it.

-- (f) Nights are half-open: the Smiths leave on the morning of 7 Dec, so a block from 7 Dec is fine
INSERT INTO UNIT_BLOCK (UnitID, StartDate, EndDate, BlockType, Reason, CreatedByAccountID)
VALUES (3, '2026-12-07', '2026-12-08', 'OUT_OF_SERVICE', 'Leaking shower', 8);
DELETE FROM UNIT_BLOCK WHERE UnitID = 3 AND StartDate = '2026-12-07';

-- (g) Reinstating a cancelled booking: Ms Garcia's RSG5H6T4 held unit 303 on 8-10 Dec; since her
--     cancellation, unit 303 went to Mr Dubois from 9 Dec. Trang (who may revert statuses) tries:
INSERT INTO RESERVATION_STATUS_EVENT (ReservationID, EventNo, NewStatus, EffectiveAt, RecordedAt, Reason, RecordedByAccountID)
VALUES (5, 0, 'CONFIRMED', NOW(), NOW(), 'Guest called back, wants the booking after all', 6);
-- -> ERROR: Cannot reinstate RSG5H6T4: unit 303 now belongs to booking RSG6P2D7 from 2026-12-09 to 2026-12-11.

-- =====================================================================================
-- 2.2.2  Trigger: derived attribute FOLIO.Balance (and RESERVATION.BalanceDue)
-- =====================================================================================
-- The Smiths have two folios on booking RSG4K7Q2: folio 1 (room) and folio 9 (Mrs Smith's extras)
SELECT FolioID, FolioName, Balance FROM FOLIO WHERE ReservationID = 1;
SELECT ConfirmationCode, BalanceDue FROM RESERVATION WHERE ReservationID = 1;

-- INSERT an item charge WITHOUT an amount: step 1 computes Amount = 3 x 160,000 = 480,000,
-- step 2 adds it to folio 9, step 3 adds it to the booking's balance due
INSERT INTO FOLIO_TRANSACTION (FolioID, TransactionType, ServiceDate, ItemID, Quantity, Description, PostedByAccountID)
VALUES (9, 'ITEM_CHARGE', '2026-12-05', 11, 3, 'Demo: 3 cocktails', 7);
SET @demo = LAST_INSERT_ID();
SELECT TransactionID, Quantity, UnitPrice, Amount FROM FOLIO_TRANSACTION WHERE TransactionID = @demo;
SELECT FolioID, Balance FROM FOLIO WHERE FolioID = 9;
SELECT BalanceDue FROM RESERVATION WHERE ReservationID = 1;

-- INSERT a tax line on it: its Amount (8% of 480,000 = 38,400) is computed from the charge first
INSERT INTO FOLIO_TRANSACTION (FolioID, TransactionType, ParentTransactionID, TaxID, Description, PostedByAccountID)
VALUES (9, 'TAX', @demo, 1, 'Demo: VAT', 7);
SELECT FolioID, Balance FROM FOLIO WHERE FolioID = 9;

-- UPDATE the quantity 3 -> 1: the charge drops to 160,000 and the balance follows
-- (the tax line is recomputed when it is touched; procedure sp_UpdateFolioTransaction does that for you)
UPDATE FOLIO_TRANSACTION SET Quantity = 1 WHERE TransactionID = @demo;
UPDATE FOLIO_TRANSACTION SET Amount = Amount WHERE ParentTransactionID = @demo AND TransactionType = 'TAX';
SELECT TransactionID, TransactionType, Amount FROM FOLIO_TRANSACTION WHERE @demo IN (TransactionID, ParentTransactionID);
SELECT FolioID, Balance FROM FOLIO WHERE FolioID = 9;

-- UPDATE status to VOIDED (tax line first): voided lines stop counting
UPDATE FOLIO_TRANSACTION SET Status = 'VOIDED', VoidedAt = NOW(), VoidedByAccountID = 6
WHERE ParentTransactionID = @demo AND TransactionType = 'TAX';
UPDATE FOLIO_TRANSACTION SET Status = 'VOIDED', VoidedAt = NOW(), VoidedByAccountID = 6 WHERE TransactionID = @demo;
SELECT FolioID, Balance FROM FOLIO WHERE FolioID = 9;

-- INSERT a payment: payments are subtracted
INSERT INTO FOLIO_TRANSACTION (FolioID, TransactionType, ServiceDate, Amount, PaymentMethod, ExternalPaymentRef, PostedByAccountID)
VALUES (9, 'PAYMENT', '2026-12-05', 734500, 'CARD', 'POS-DEMO-001', 7);
SELECT FolioID, Balance FROM FOLIO WHERE FolioID = 9;              -- 0: Mrs Smith's extras are settled
SELECT BalanceDue FROM RESERVATION WHERE ReservationID = 1;

-- DELETE a PENDING line: the planned airport transfer on 7 Dec (transaction 54) is removed
DELETE FROM FOLIO_TRANSACTION WHERE TransactionID = 54;
SELECT FolioID, Balance FROM FOLIO WHERE FolioID = 1;

-- =====================================================================================
-- 2.1  Procedures on FOLIO_TRANSACTION
-- =====================================================================================
-- INSERT (success): Night Audit posts tonight's room night; the amount comes from the Bed & Breakfast
-- plan (BAR 1,600,000 + 200,000) and VAT 8% is added automatically
CALL sp_InsertFolioTransaction(1, 'ROOM_CHARGE', '2026-12-05', NULL, 1, 1, NULL, NULL, NULL, NULL,
                               NULL, NULL, NULL, 'Night of 5 Dec', NULL, 12, @new);
SELECT TransactionID, TransactionType, Amount, Status, Description FROM FOLIO_TRANSACTION WHERE TransactionID >= @new;

-- INSERT (success): 2 Tiger beers from the minibar; service charge and VAT follow
CALL sp_InsertFolioTransaction(1, 'ITEM_CHARGE', '2026-12-05', NULL, NULL, NULL, 6, 2, NULL, NULL,
                               NULL, NULL, NULL, 'Minibar', NULL, 7, @beer);
SELECT TransactionID, TransactionType, Quantity, Amount FROM FOLIO_TRANSACTION WHERE TransactionID >= @beer;

-- INSERT errors, each with its own message
CALL sp_InsertFolioTransaction(2, 'ITEM_CHARGE', '2026-12-05', NULL, NULL, NULL, 6, 1, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 7, @x);
-- -> ERROR: Folio "Kim Min-jun" is CLOSED; reopen it before posting.
CALL sp_InsertFolioTransaction(1, 'PAYMENT', '2026-12-05', 500000, NULL, NULL, NULL, NULL, NULL, NULL, 'CASH', NULL, NULL, NULL, NULL, 10, @x);
-- -> ERROR: Account huy.dinh@riversidehospitality.vn is LOCKED and cannot post transactions.
CALL sp_InsertFolioTransaction(1, 'PAYMENT', '2026-12-05', 500000, NULL, NULL, NULL, NULL, NULL, NULL, 'CASH', NULL, NULL, NULL, NULL, 17, @x);
-- -> ERROR: hoa.ngo@riversidehospitality.vn has no FOLIO_POST privilege at Riverside Saigon Hotel.
CALL sp_InsertFolioTransaction(1, 'PAYMENT', '2026-12-05', 500000.50, NULL, NULL, NULL, NULL, NULL, NULL, 'CASH', NULL, NULL, NULL, NULL, 7, @x);
-- -> ERROR: Amounts are in VND and must be whole numbers.
CALL sp_InsertFolioTransaction(1, 'PAYMENT', '2026-12-05', 500000, NULL, NULL, NULL, NULL, NULL, NULL, 'CARD', NULL, NULL, NULL, NULL, 7, @x);
-- -> ERROR: A CARD payment needs the terminal, bank or wallet reference.
CALL sp_InsertFolioTransaction(1, 'ROOM_CHARGE', '2026-12-04', NULL, 1, 1, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 7, @x);
-- -> ERROR: Date 2026-12-04 is before the business date 2026-12-05; a late-entry reason is required.
CALL sp_InsertFolioTransaction(1, 'ROOM_CHARGE', '2026-12-04', NULL, 1, 1, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'Forgot to post', 7, @x);
-- -> ERROR: Room 1 of booking RSG4K7Q2 is already charged for the night of 2026-12-04 (transaction 44).
CALL sp_InsertFolioTransaction(1, 'ROOM_CHARGE', '2026-12-09', NULL, 1, 1, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 7, @x);
-- -> ERROR: Night 2026-12-09 is outside segment 1 of room 1 (2026-12-03 to 2026-12-07).
CALL sp_InsertFolioTransaction(6, 'ROOM_CHARGE', '2026-12-05', 100000, 1, 1, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 7, @x);
-- -> ERROR: Room charges can only be posted to a reservation folio, not to a house account.
CALL sp_InsertFolioTransaction(1, 'ITEM_CHARGE', '2026-12-05', NULL, NULL, NULL, 6, 60, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 7, @x);
-- -> ERROR: Only 42 of Tiger Beer 330ml left in stock; cannot post 60.
CALL sp_InsertFolioTransaction(1, 'ITEM_CHARGE', '2026-12-05', NULL, NULL, NULL, 15, 1, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 7, @x);
-- -> ERROR: Item Coca-Cola 330ml is inactive and cannot be sold.
CALL sp_InsertFolioTransaction(1, 'ITEM_CHARGE', '2026-12-05', NULL, NULL, NULL, 14, 1, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 7, @x);
-- -> ERROR: Item Lantern-making Class belongs to another organization.
CALL sp_InsertFolioTransaction(1, 'REFUND', '2026-12-05', 5000000, NULL, NULL, NULL, NULL, NULL, 26, 'CARD', 'POS-R-1', NULL, NULL, NULL, 7, @x);
-- -> ERROR: Refund 5,000,000 exceeds the 3,000,000 still refundable on payment 26.
CALL sp_InsertFolioTransaction(1, 'ADJUSTMENT', '2026-12-05', -50000, NULL, NULL, NULL, NULL, NULL, 44, NULL, NULL, 'ok', NULL, NULL, 7, @x);
-- -> ERROR: An adjustment needs a reason of at least 5 characters (it is audited).

-- UPDATE (success): change the beer quantity 2 -> 3; amount, taxes and balance follow
CALL sp_UpdateFolioTransaction(@beer, NULL, 3, NULL, 'Minibar (recounted)', NULL, 7);
SELECT TransactionID, TransactionType, Quantity, Amount FROM FOLIO_TRANSACTION WHERE @beer IN (TransactionID, ParentTransactionID);
-- UPDATE (success): the manager voids it; its tax lines are voided with it and the stock comes back
CALL sp_UpdateFolioTransaction(@beer, NULL, NULL, NULL, 'Guest says he did not drink them', 'VOIDED', 6);
SELECT TransactionID, Status FROM FOLIO_TRANSACTION WHERE @beer IN (TransactionID, ParentTransactionID);
SELECT StockQuantity FROM PRODUCT_SERVICE WHERE OfferingID = 6;

-- UPDATE errors
CALL sp_UpdateFolioTransaction(37, NULL, NULL, NULL, NULL, 'VOIDED', 7);
-- -> ERROR: long.bui@riversidehospitality.vn has no FOLIO_VOID privilege at Riverside Saigon Hotel.
CALL sp_UpdateFolioTransaction(44, NULL, NULL, NULL, NULL, 'VOIDED', 6);
-- -> ERROR: Day 2026-12-04 is closed by Night Audit (business date 2026-12-05); correct it with an adjustment or refund, not a void.
CALL sp_UpdateFolioTransaction(37, NULL, NULL, 99000, NULL, NULL, 6);
-- -> ERROR: The amount of an item charge is quantity x unit price; change the quantity instead.
CALL sp_UpdateFolioTransaction(36, NULL, NULL, NULL, 'note', NULL, 6);
-- -> ERROR: Transaction 36 is already VOIDED; it can no longer be changed.
CALL sp_UpdateFolioTransaction(18, NULL, NULL, 1000000, NULL, NULL, 6);
-- -> ERROR: Folio 2 is CLOSED; reopen it before changing its transactions.
CALL sp_UpdateFolioTransaction(55, NULL, NULL, NULL, NULL, 'POSTED', 7);
-- -> ERROR: Date 2026-12-06 is after the business date 2026-12-05; the line stays PENDING until Night Audit reaches it.

-- DELETE (success): the family cancels the planned airport pick-up (PENDING transaction 55)
CALL sp_DeleteFolioTransaction(55, 7);
-- DELETE errors: posted and voided lines are never deleted
CALL sp_DeleteFolioTransaction(44, 7);
-- -> ERROR: Transaction 44 is POSTED: posted lines are never deleted. Void it or post an adjustment.
CALL sp_DeleteFolioTransaction(36, 7);
-- -> ERROR: Transaction 36 is VOIDED: it is the audit trail of a correction and stays.

-- =====================================================================================
-- 2.3  Query procedures
-- =====================================================================================
-- Everything on the Smiths' booking on 4-5 Dec
CALL sp_SearchFolioTransactions(1, '2026-12-04', '2026-12-05', NULL, NULL, 'Smith');
-- Only payments in the last week, any guest
CALL sp_SearchFolioTransactions(1, '2026-11-28', '2026-12-05', 'PAYMENT', 'POSTED', NULL);
-- Revenue groups of Saigon Riverside Hospitality in Nov-Dec 2026 with at least 500,000 VND net
CALL sp_RevenueReport(1, '2026-11-01', '2026-12-31', 500000);
-- Raise the bar: only groups with at least 5,000,000 VND
CALL sp_RevenueReport(1, '2026-11-01', '2026-12-31', 5000000);
-- Errors
CALL sp_SearchFolioTransactions(1, '2026-12-05', '2026-12-01', NULL, NULL, NULL);
-- -> ERROR: The "to" date is before the "from" date.
CALL sp_RevenueReport(99, '2026-11-01', '2026-12-31', 0);
-- -> ERROR: Organization 99 does not exist.

-- =====================================================================================
-- 2.4  Functions
-- =====================================================================================
SELECT fn_QuoteStay(1, 2, '2026-12-10', '2026-12-13', 2, 0, TRUE) AS bar_deluxe_3_nights;      -- 4,800,000
SELECT fn_QuoteStay(2, 2, '2026-12-18', '2026-12-22', 2, 1, TRUE) AS nrf_across_peak;          -- 7,290,000
SELECT fn_QuoteStay(3, 3, '2026-12-05', '2026-12-08', 2, 1, TRUE) AS bb_family_suite;          -- 9,000,000
SELECT fn_QuoteStay(1, 2, '2026-12-20', '2026-12-21', 2, 0, TRUE);
-- -> ERROR: Plan BAR needs at least 2 nights for arrival on 2026-12-20; this stay has 1.
SELECT fn_QuoteStay(2, 2, '2026-12-23', '2026-12-26', 2, 0, TRUE);
-- -> ERROR: Plan NRF is not for sale on the night of 2026-12-24.
SELECT fn_QuoteStay(4, 1, '2026-12-31', '2027-01-02', 1, 0, TRUE);
-- -> ERROR: Plan CORP is closed to arrivals on 2026-12-31.
SELECT fn_QuoteStay(1, 2, '2026-12-05', '2026-12-08', 3, 0, TRUE);
-- -> ERROR: Type DLX takes at most 2 adult(s), 1 child(ren) and 3 guest(s) in total.

SELECT fn_OccupancyRate(1, '2026-12-01', '2026-12-08') AS rsg_first_week;                      -- 24.49
SELECT fn_OccupancyRate(1, '2026-12-01', '2026-12-31') AS rsg_december;
SELECT p.PropertyName, fn_OccupancyRate(p.PropertyID, '2026-11-01', '2026-12-01') AS november
FROM PROPERTY p ORDER BY november DESC;
SELECT fn_OccupancyRate(1, '2026-12-08', '2026-12-01');
-- -> ERROR: The end date must be after the start date (the end date itself is not counted).
SELECT fn_OccupancyRate(42, '2026-12-01', '2026-12-08');
-- -> ERROR: Property 42 does not exist.
