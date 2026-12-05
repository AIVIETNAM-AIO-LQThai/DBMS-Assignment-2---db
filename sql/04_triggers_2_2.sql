-- =====================================================================================
-- Part 2.2 — Triggers
--   2.2.1  Business constraint: a room (unit) is never given to two bookings on overlapping
--          nights, and never assigned while it is blocked (rules M2 and M4).
--   2.2.2  Derived attribute: FOLIO.Balance, computed bottom-up:
--          step 1  ITEM_CHARGE Amount = Quantity x UnitPrice, TAX Amount = rate x its charge
--          step 2  FOLIO.Balance = live charges + tax + refunds + adjustments - payments
--          step 3  RESERVATION.BalanceDue = sum of its folios' Balance
-- =====================================================================================
USE hotel_pms;

DROP PROCEDURE IF EXISTS sp_AssertUnitFree;
DROP TRIGGER IF EXISTS trg_assign_bi_unit_free;
DROP TRIGGER IF EXISTS trg_assign_bu_unit_free;
DROP TRIGGER IF EXISTS trg_block_bi_unit_free;
DROP TRIGGER IF EXISTS trg_block_bu_unit_free;
DROP TRIGGER IF EXISTS trg_event_bi_reinstate;
DROP TRIGGER IF EXISTS trg_tx_bi_derive;
DROP TRIGGER IF EXISTS trg_tx_bu_derive;
DROP TRIGGER IF EXISTS trg_tx_ai_balance;
DROP TRIGGER IF EXISTS trg_tx_au_balance;
DROP TRIGGER IF EXISTS trg_tx_ad_balance;
DROP TRIGGER IF EXISTS trg_folio_au_balance_due;

DELIMITER //

-- =====================================================================================
-- 2.2.1  ONE UNIT, ONE BOOKING PER NIGHT
--
-- Business constraint: on any night, a unit (physical room) belongs to at most one live booking,
-- and it cannot be assigned on a night when it is blocked (out of service). A booking is "live"
-- unless it is CANCELLED or NO_SHOW. Nights are half-open ranges [FromDate, ToDate), so a guest
-- leaving on the 7th and the next guest arriving on the 7th do not clash.
--
-- Why a trigger: the rule compares a new row with OTHER rows of ROOM_ASSIGNMENT and UNIT_BLOCK and
-- with the booking's status in RESERVATION; a CHECK can only see one row.
--
-- DML operations that can violate it:
--   INSERT ROOM_ASSIGNMENT                    a new assignment overlaps another one or a block
--   UPDATE ROOM_ASSIGNMENT (UnitID, dates)    moving a guest to another unit or other dates
--   INSERT UNIT_BLOCK                         blocking a unit that already has a guest
--   UPDATE UNIT_BLOCK (dates)                 stretching a block over a guest's nights
--   INSERT RESERVATION_STATUS_EVENT           reinstating a CANCELLED / NO_SHOW booking whose
--                                             unit was meanwhile given to someone else
-- Operations that cannot violate it: any DELETE (it only frees nights), cancelling a booking.
-- =====================================================================================

-- Shared check: is unit p_UnitID free over [p_From, p_To)? The assignment being changed is identified
-- by (p_ResID, p_LineNo, p_SkipFrom) so it does not clash with itself.
CREATE PROCEDURE sp_AssertUnitFree(IN p_UnitID INT, IN p_From DATE, IN p_To DATE,
                                   IN p_ResID INT, IN p_LineNo INT, IN p_SkipFrom DATE)
BEGIN
    DECLARE v_UnitNo VARCHAR(10);
    DECLARE v_Active BOOLEAN;
    DECLARE v_Code VARCHAR(12);
    DECLARE v_From, v_To DATE;
    DECLARE v_BlockType VARCHAR(15);
    DECLARE v_Reason VARCHAR(255);

    SELECT UnitNo, IsActive INTO v_UnitNo, v_Active FROM ACCOMMODATION_UNIT WHERE UnitID = p_UnitID;
    IF NOT v_Active THEN
        CALL sp_Fail(CONCAT('Unit ', v_UnitNo, ' is inactive and cannot be assigned.'));
    END IF;

    SELECT r.ConfirmationCode, a.FromDate, a.ToDate INTO v_Code, v_From, v_To
    FROM ROOM_ASSIGNMENT a
    JOIN RESERVATION r ON r.ReservationID = a.ReservationID
    WHERE a.UnitID = p_UnitID
      AND a.FromDate < p_To AND p_From < a.ToDate                       -- the two night ranges overlap
      AND r.Status NOT IN ('CANCELLED', 'NO_SHOW')
      AND NOT (a.ReservationID <=> p_ResID AND a.RoomLineNo <=> p_LineNo AND a.FromDate <=> p_SkipFrom)
    ORDER BY a.FromDate LIMIT 1;
    IF v_Code IS NOT NULL THEN
        CALL sp_Fail(CONCAT('Unit ', v_UnitNo, ' is already assigned to booking ', v_Code,
                            ' from ', v_From, ' to ', v_To, '.'));
    END IF;

    SELECT BlockType, StartDate, EndDate, Reason INTO v_BlockType, v_From, v_To, v_Reason
    FROM UNIT_BLOCK
    WHERE UnitID = p_UnitID AND StartDate < p_To AND p_From < EndDate
    ORDER BY StartDate LIMIT 1;
    IF v_BlockType IS NOT NULL THEN
        CALL sp_Fail(CONCAT('Unit ', v_UnitNo, ' is ', v_BlockType, ' from ', v_From, ' to ', v_To, ': ', v_Reason));
    END IF;
END //

CREATE TRIGGER trg_assign_bi_unit_free BEFORE INSERT ON ROOM_ASSIGNMENT FOR EACH ROW
BEGIN
    CALL sp_AssertUnitFree(NEW.UnitID, NEW.FromDate, NEW.ToDate, NULL, NULL, NULL);
END //

CREATE TRIGGER trg_assign_bu_unit_free BEFORE UPDATE ON ROOM_ASSIGNMENT FOR EACH ROW
BEGIN
    IF NEW.UnitID <> OLD.UnitID OR NEW.FromDate <> OLD.FromDate OR NEW.ToDate <> OLD.ToDate THEN
        CALL sp_AssertUnitFree(NEW.UnitID, NEW.FromDate, NEW.ToDate, OLD.ReservationID, OLD.RoomLineNo, OLD.FromDate);
    END IF;
END //

-- Blocking a unit: no live guest on those nights, and no second block over the same nights (M4)
CREATE TRIGGER trg_block_bi_unit_free BEFORE INSERT ON UNIT_BLOCK FOR EACH ROW
BEGIN
    DECLARE v_UnitNo VARCHAR(10);
    DECLARE v_Code VARCHAR(12);
    DECLARE v_From, v_To DATE;
    SELECT UnitNo INTO v_UnitNo FROM ACCOMMODATION_UNIT WHERE UnitID = NEW.UnitID;
    SELECT r.ConfirmationCode, a.FromDate, a.ToDate INTO v_Code, v_From, v_To
    FROM ROOM_ASSIGNMENT a JOIN RESERVATION r ON r.ReservationID = a.ReservationID
    WHERE a.UnitID = NEW.UnitID AND a.FromDate < NEW.EndDate AND NEW.StartDate < a.ToDate
      AND r.Status NOT IN ('CANCELLED', 'NO_SHOW')
    ORDER BY a.FromDate LIMIT 1;
    IF v_Code IS NOT NULL THEN
        CALL sp_Fail(CONCAT('Unit ', v_UnitNo, ' is assigned to booking ', v_Code, ' from ', v_From, ' to ', v_To,
                            '; move that guest before blocking it.'));
    END IF;
    SELECT StartDate, EndDate INTO v_From, v_To FROM UNIT_BLOCK
    WHERE UnitID = NEW.UnitID AND StartDate < NEW.EndDate AND NEW.StartDate < EndDate LIMIT 1;
    IF v_From IS NOT NULL THEN
        CALL sp_Fail(CONCAT('Unit ', v_UnitNo, ' already has a block from ', v_From, ' to ', v_To, '.'));
    END IF;
END //

CREATE TRIGGER trg_block_bu_unit_free BEFORE UPDATE ON UNIT_BLOCK FOR EACH ROW
BEGIN
    DECLARE v_UnitNo VARCHAR(10);
    DECLARE v_Code VARCHAR(12);
    DECLARE v_From, v_To DATE;
    IF NEW.UnitID <> OLD.UnitID OR NEW.StartDate <> OLD.StartDate OR NEW.EndDate <> OLD.EndDate THEN
        SELECT UnitNo INTO v_UnitNo FROM ACCOMMODATION_UNIT WHERE UnitID = NEW.UnitID;
        SELECT r.ConfirmationCode, a.FromDate, a.ToDate INTO v_Code, v_From, v_To
        FROM ROOM_ASSIGNMENT a JOIN RESERVATION r ON r.ReservationID = a.ReservationID
        WHERE a.UnitID = NEW.UnitID AND a.FromDate < NEW.EndDate AND NEW.StartDate < a.ToDate
          AND r.Status NOT IN ('CANCELLED', 'NO_SHOW')
        ORDER BY a.FromDate LIMIT 1;
        IF v_Code IS NOT NULL THEN
            CALL sp_Fail(CONCAT('Unit ', v_UnitNo, ' is assigned to booking ', v_Code, ' from ', v_From, ' to ', v_To,
                                '; move that guest before blocking it.'));
        END IF;
        SELECT StartDate, EndDate INTO v_From, v_To FROM UNIT_BLOCK
        WHERE UnitID = NEW.UnitID AND StartDate < NEW.EndDate AND NEW.StartDate < EndDate
          AND NOT (UnitID = OLD.UnitID AND StartDate = OLD.StartDate) LIMIT 1;
        IF v_From IS NOT NULL THEN
            CALL sp_Fail(CONCAT('Unit ', v_UnitNo, ' already has a block from ', v_From, ' to ', v_To, '.'));
        END IF;
    END IF;
END //

-- Reinstating a CANCELLED or NO_SHOW booking brings its assignments back to life: they must still be free
CREATE TRIGGER trg_event_bi_reinstate BEFORE INSERT ON RESERVATION_STATUS_EVENT FOR EACH ROW FOLLOWS trg_event_bi
BEGIN
    DECLARE v_Current VARCHAR(20);
    DECLARE v_Code, v_Other VARCHAR(12);
    DECLARE v_UnitNo VARCHAR(10);
    DECLARE v_From, v_To DATE;
    SELECT Status, ConfirmationCode INTO v_Current, v_Code FROM RESERVATION WHERE ReservationID = NEW.ReservationID;
    IF v_Current IN ('CANCELLED', 'NO_SHOW') AND NEW.NewStatus NOT IN ('CANCELLED', 'NO_SHOW') THEN
        SELECT u.UnitNo, r2.ConfirmationCode, b.FromDate, b.ToDate INTO v_UnitNo, v_Other, v_From, v_To
        FROM ROOM_ASSIGNMENT a
        JOIN ROOM_ASSIGNMENT b      ON b.UnitID = a.UnitID AND b.ReservationID <> a.ReservationID
                                   AND a.FromDate < b.ToDate AND b.FromDate < a.ToDate
        JOIN RESERVATION r2         ON r2.ReservationID = b.ReservationID AND r2.Status NOT IN ('CANCELLED', 'NO_SHOW')
        JOIN ACCOMMODATION_UNIT u   ON u.UnitID = a.UnitID
        WHERE a.ReservationID = NEW.ReservationID
        LIMIT 1;
        IF v_UnitNo IS NOT NULL THEN
            CALL sp_Fail(CONCAT('Cannot reinstate ', v_Code, ': unit ', v_UnitNo, ' now belongs to booking ', v_Other,
                                ' from ', v_From, ' to ', v_To, '.'));
        END IF;
    END IF;
END //

-- =====================================================================================
-- 2.2.2  DERIVED ATTRIBUTE FOLIO.Balance (and RESERVATION.BalanceDue built on it)
--
-- FOLIO.Balance = SUM over the folio's non-voided transactions of
--                 +Amount for ROOM_CHARGE, ITEM_CHARGE, TAX, REFUND and ADJUSTMENT (signed)
--                 -Amount for PAYMENT
-- It uses two attributes that are themselves derived, so they are computed FIRST, in the BEFORE
-- trigger of the same row:
--   ITEM_CHARGE.Amount = 0 if included in the package, otherwise Quantity x UnitPrice
--                        (UnitPrice is copied from PRODUCT_SERVICE when posted)
--   TAX.Amount         = PERCENT: AppliedRate% of its charge's Amount (rounded to whole VND)
--                        PER_ITEM: AppliedRate x its charge's Quantity; otherwise AppliedRate
-- Then RESERVATION.BalanceDue is recomputed from the folio balances.
--
-- DML operations that change FOLIO.Balance:
--   INSERT FOLIO_TRANSACTION                   a new charge, tax line, payment, refund or adjustment
--   UPDATE FOLIO_TRANSACTION Amount/Quantity    an edit of a line's value
--   UPDATE FOLIO_TRANSACTION Status             voiding a line (VOIDED lines no longer count)
--   DELETE FOLIO_TRANSACTION                   removing a PENDING line
-- A transaction never moves to another folio (trg_tx_bu_rules), so only one folio is affected.
-- DML operations that change RESERVATION.BalanceDue: any change of a folio's Balance (above).
-- When a charge's amount changes, its tax lines must be recomputed too; MySQL does not allow a trigger
-- to update other rows of its own table, so the update procedure (2.1) touches the tax lines right after.
-- =====================================================================================

-- Step 1 (insert): copy the folio's property and reservation, flag late lines, compute derived amounts
CREATE TRIGGER trg_tx_bi_derive BEFORE INSERT ON FOLIO_TRANSACTION FOR EACH ROW PRECEDES trg_tx_bi_rules
BEGIN
    DECLARE v_PropertyID INT;
    DECLARE v_ResID INT;
    DECLARE v_BizDate DATE;
    DECLARE v_Rule VARCHAR(16);
    DECLARE v_Rate DECIMAL(14,4);
    DECLARE v_ParentAmount DECIMAL(14,2);
    DECLARE v_ParentQty INT;
    DECLARE v_ParentDate DATE;
    DECLARE v_ParentStatus VARCHAR(8);
    DECLARE v_ItemPrice DECIMAL(14,2);

    SELECT f.PropertyID, f.ReservationID, p.BusinessDate INTO v_PropertyID, v_ResID, v_BizDate
    FROM FOLIO f JOIN PROPERTY p ON p.PropertyID = f.PropertyID WHERE f.FolioID = NEW.FolioID;
    IF v_PropertyID IS NULL THEN
        CALL sp_Fail(CONCAT('Folio ', NEW.FolioID, ' does not exist.'));
    END IF;
    SET NEW.PropertyID = v_PropertyID;
    SET NEW.ReservationID = v_ResID;

    IF NEW.TransactionType = 'ITEM_CHARGE' THEN
        IF NEW.Quantity IS NULL OR NEW.Quantity <= 0 THEN
            CALL sp_Fail('An item charge needs a quantity greater than 0.');
        END IF;
        IF NEW.UnitPrice IS NULL THEN
            SELECT UnitPrice INTO v_ItemPrice FROM PRODUCT_SERVICE WHERE OfferingID = NEW.ItemID;
            SET NEW.UnitPrice = v_ItemPrice;
        END IF;
        SET NEW.IsIncluded = COALESCE(NEW.IsIncluded, FALSE);
        SET NEW.Amount = IF(NEW.IsIncluded, 0, NEW.Quantity * NEW.UnitPrice);

    ELSEIF NEW.TransactionType = 'TAX' THEN
        SELECT Amount, Quantity, ServiceDate, Status INTO v_ParentAmount, v_ParentQty, v_ParentDate, v_ParentStatus
        FROM FOLIO_TRANSACTION WHERE TransactionID = NEW.ParentTransactionID;
        SELECT CalcRule, Rate INTO v_Rule, v_Rate FROM TAX_FEE WHERE TaxID = NEW.TaxID;
        SET NEW.ServiceDate = COALESCE(NEW.ServiceDate, v_ParentDate);
        SET NEW.AppliedRate = COALESCE(NEW.AppliedRate, v_Rate);
        SET NEW.Amount = CASE v_Rule
                             WHEN 'PERCENT'  THEN ROUND(v_ParentAmount * NEW.AppliedRate / 100, 0)
                             WHEN 'PER_ITEM' THEN NEW.AppliedRate * COALESCE(v_ParentQty, 1)
                             ELSE NEW.AppliedRate END;
        IF v_ParentStatus = 'PENDING' THEN
            SET NEW.Status = 'PENDING';
        END IF;
    END IF;

    -- charges dated after the business date wait as PENDING; lines dated before it are late entries (B24)
    IF NEW.ServiceDate > v_BizDate AND NEW.TransactionType IN ('ROOM_CHARGE', 'ITEM_CHARGE', 'TAX')
       AND NEW.Status = 'POSTED' THEN
        SET NEW.Status = 'PENDING';
    END IF;
    SET NEW.IsLateEntry = (NEW.ServiceDate < v_BizDate);
END //

-- Step 1 (update): keep the derived amounts right when quantity, price or the parent charge changes
CREATE TRIGGER trg_tx_bu_derive BEFORE UPDATE ON FOLIO_TRANSACTION FOR EACH ROW PRECEDES trg_tx_bu_rules
BEGIN
    DECLARE v_Rule VARCHAR(16);
    DECLARE v_ParentAmount DECIMAL(14,2);
    DECLARE v_ParentQty INT;
    DECLARE v_BizDate DATE;

    IF NEW.TransactionType = 'ITEM_CHARGE' THEN
        IF NEW.Quantity IS NULL OR NEW.Quantity <= 0 THEN
            CALL sp_Fail('An item charge needs a quantity greater than 0.');
        END IF;
        SET NEW.Amount = IF(NEW.IsIncluded, 0, NEW.Quantity * NEW.UnitPrice);
    ELSEIF NEW.TransactionType = 'TAX' AND NEW.Status <> 'VOIDED' THEN
        SELECT Amount, Quantity INTO v_ParentAmount, v_ParentQty
        FROM FOLIO_TRANSACTION WHERE TransactionID = NEW.ParentTransactionID;
        SELECT CalcRule INTO v_Rule FROM TAX_FEE WHERE TaxID = NEW.TaxID;
        SET NEW.Amount = CASE v_Rule
                             WHEN 'PERCENT'  THEN ROUND(v_ParentAmount * NEW.AppliedRate / 100, 0)
                             WHEN 'PER_ITEM' THEN NEW.AppliedRate * COALESCE(v_ParentQty, 1)
                             ELSE NEW.AppliedRate END;
    END IF;
    IF NEW.ServiceDate <> OLD.ServiceDate THEN
        SELECT BusinessDate INTO v_BizDate FROM PROPERTY WHERE PropertyID = NEW.PropertyID;
        SET NEW.IsLateEntry = (NEW.ServiceDate < v_BizDate);
    END IF;
END //

-- Step 2: recompute the folio balance after every change of its transactions
CREATE TRIGGER trg_tx_ai_balance AFTER INSERT ON FOLIO_TRANSACTION FOR EACH ROW
BEGIN
    CALL sp_RecalcFolioBalance(NEW.FolioID);
END //

CREATE TRIGGER trg_tx_au_balance AFTER UPDATE ON FOLIO_TRANSACTION FOR EACH ROW
BEGIN
    IF NEW.Amount <> OLD.Amount OR NEW.Status <> OLD.Status THEN
        CALL sp_RecalcFolioBalance(NEW.FolioID);
    END IF;
END //

CREATE TRIGGER trg_tx_ad_balance AFTER DELETE ON FOLIO_TRANSACTION FOR EACH ROW
BEGIN
    CALL sp_RecalcFolioBalance(OLD.FolioID);
END //

-- Step 3: the reservation's balance due follows its folios
CREATE TRIGGER trg_folio_au_balance_due AFTER UPDATE ON FOLIO FOR EACH ROW
BEGIN
    IF NEW.ReservationID IS NOT NULL AND NEW.Balance <> OLD.Balance THEN
        UPDATE RESERVATION
        SET BalanceDue = (SELECT COALESCE(SUM(Balance), 0) FROM FOLIO WHERE ReservationID = NEW.ReservationID)
        WHERE ReservationID = NEW.ReservationID;
    END IF;
END //

DELIMITER ;
