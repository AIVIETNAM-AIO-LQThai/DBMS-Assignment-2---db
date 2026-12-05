-- =====================================================================================
-- Part 1.1 — Semantic constraints that need other rows, so a CHECK cannot enforce them.
-- (Everything a CREATE TABLE can enforce is in 01_schema.sql and is NOT repeated here.)
-- The two triggers required by part 2.2 are in 04_triggers_2_2.sql.
-- Rule codes (B3, M14, ...) refer to the Constraints section of the EERD specification.
-- =====================================================================================
USE hotel_pms;

DROP TRIGGER IF EXISTS trg_property_bi_plan_limit;
DROP TRIGGER IF EXISTS trg_unit_bi_plan_limit;
DROP PROCEDURE IF EXISTS sp_CheckGrant;
DROP TRIGGER IF EXISTS trg_grant_bi;
DROP TRIGGER IF EXISTS trg_grant_bu;
DROP TRIGGER IF EXISTS trg_event_bi;
DROP TRIGGER IF EXISTS trg_event_ai;
DROP PROCEDURE IF EXISTS sp_CheckSegment;
DROP TRIGGER IF EXISTS trg_segment_bi;
DROP TRIGGER IF EXISTS trg_segment_bu;
DROP TRIGGER IF EXISTS trg_resroom_bu;
DROP TRIGGER IF EXISTS trg_resroom_au;
DROP TRIGGER IF EXISTS trg_tx_bi_rules;
DROP TRIGGER IF EXISTS trg_tx_bu_rules;
DROP TRIGGER IF EXISTS trg_tx_bd_rules;
DROP TRIGGER IF EXISTS trg_tx_ai_stock;
DROP TRIGGER IF EXISTS trg_tx_au_stock;
DROP TRIGGER IF EXISTS trg_tx_ad_stock;
DROP TRIGGER IF EXISTS trg_feedback_bi;

DELIMITER //

-- ------------------------------------------------------------------------------------
-- B3: an organization's active properties and units never exceed its current plan's limits
-- ------------------------------------------------------------------------------------
CREATE TRIGGER trg_property_bi_plan_limit BEFORE INSERT ON PROPERTY FOR EACH ROW
BEGIN
    DECLARE v_Max INT;
    DECLARE v_PlanName VARCHAR(60);
    DECLARE v_Count INT;
    SELECT sp.MaxProperties, sp.PlanName INTO v_Max, v_PlanName
    FROM SUBSCRIPTION s JOIN SUBSCRIPTION_PLAN sp ON sp.PlanID = s.PlanID
    WHERE s.OrgID = NEW.OrgID AND s.Status IN ('TRIAL', 'ACTIVE', 'PAST_DUE')
      AND s.StartDate <= CURDATE() AND (s.EndDate IS NULL OR s.EndDate > CURDATE())
    ORDER BY s.StartDate DESC LIMIT 1;
    IF v_Max IS NULL THEN
        CALL sp_Fail(CONCAT('Organization ', NEW.OrgID, ' has no current subscription, so it cannot add a property.'));
    END IF;
    SELECT COUNT(*) INTO v_Count FROM PROPERTY WHERE OrgID = NEW.OrgID AND Status = 'ACTIVE';
    IF NEW.Status = 'ACTIVE' AND v_Count >= v_Max THEN
        CALL sp_Fail(CONCAT('Plan ', v_PlanName, ' allows ', v_Max, ' active properties; upgrade the subscription to add another.'));
    END IF;
END //

CREATE TRIGGER trg_unit_bi_plan_limit BEFORE INSERT ON ACCOMMODATION_UNIT FOR EACH ROW
BEGIN
    DECLARE v_Max INT;
    DECLARE v_PlanName VARCHAR(60);
    DECLARE v_Count INT;
    SELECT sp.MaxUnits, sp.PlanName INTO v_Max, v_PlanName
    FROM PROPERTY p
    JOIN SUBSCRIPTION s       ON s.OrgID = p.OrgID
    JOIN SUBSCRIPTION_PLAN sp ON sp.PlanID = s.PlanID
    WHERE p.PropertyID = NEW.PropertyID AND s.Status IN ('TRIAL', 'ACTIVE', 'PAST_DUE')
      AND s.StartDate <= CURDATE() AND (s.EndDate IS NULL OR s.EndDate > CURDATE())
    ORDER BY s.StartDate DESC LIMIT 1;
    SELECT COUNT(*) INTO v_Count
    FROM ACCOMMODATION_UNIT u JOIN PROPERTY p ON p.PropertyID = u.PropertyID
    WHERE p.OrgID = (SELECT OrgID FROM PROPERTY WHERE PropertyID = NEW.PropertyID) AND u.IsActive;
    IF NEW.IsActive AND v_Max IS NOT NULL AND v_Count >= v_Max THEN
        CALL sp_Fail(CONCAT('Plan ', v_PlanName, ' allows ', v_Max, ' active units in total; upgrade the subscription to add more.'));
    END IF;
END //

-- ------------------------------------------------------------------------------------
-- X5, B19, B22: a grant's role is built-in or the organization's own; a PROPERTY-scope role names a
-- property and an ORGANIZATION-scope role does not; approval privileges go only to person accounts
-- ------------------------------------------------------------------------------------
CREATE PROCEDURE sp_CheckGrant(IN p_AccountID INT, IN p_RoleID INT, IN p_OrgID INT, IN p_PropertyID INT)
BEGIN
    DECLARE v_RoleOrg INT;
    DECLARE v_Scope VARCHAR(12);
    DECLARE v_RoleName VARCHAR(60);
    DECLARE v_Kind VARCHAR(10);
    SELECT OrgID, GrantScope, RoleName INTO v_RoleOrg, v_Scope, v_RoleName FROM ROLE WHERE RoleID = p_RoleID;
    IF v_RoleOrg IS NOT NULL AND v_RoleOrg <> p_OrgID THEN
        CALL sp_Fail(CONCAT('Role ', v_RoleName, ' belongs to another organization and cannot be granted here.'));
    END IF;
    IF v_Scope = 'PROPERTY' AND p_PropertyID IS NULL THEN
        CALL sp_Fail(CONCAT('Role ', v_RoleName, ' is property-scoped; the grant must name a property.'));
    END IF;
    IF v_Scope = 'ORGANIZATION' AND p_PropertyID IS NOT NULL THEN
        CALL sp_Fail(CONCAT('Role ', v_RoleName, ' covers the whole organization; remove the property from the grant.'));
    END IF;
    SELECT AccountKind INTO v_Kind FROM USER_ACCOUNT WHERE AccountID = p_AccountID;
    IF v_Kind = 'SERVICE' AND EXISTS (
        SELECT 1 FROM ROLE_PRIVILEGE rp JOIN PRIVILEGE pr ON pr.PrivilegeID = rp.PrivilegeID
        WHERE rp.RoleID = p_RoleID
          AND pr.PrivilegeCode IN ('LATE_ENTRY_APPROVE', 'STATUS_REVERT', 'FOLIO_REOPEN', 'FOLIO_VOID',
                                   'ACCESS_MANAGE', 'SHIFT_APPROVE')) THEN
        CALL sp_Fail(CONCAT('Role ', v_RoleName, ' carries approval privileges, which only person accounts may hold.'));
    END IF;
END //

CREATE TRIGGER trg_grant_bi BEFORE INSERT ON ACCESS_GRANT FOR EACH ROW
BEGIN
    CALL sp_CheckGrant(NEW.AccountID, NEW.RoleID, NEW.OrgID, NEW.PropertyID);
END //

CREATE TRIGGER trg_grant_bu BEFORE UPDATE ON ACCESS_GRANT FOR EACH ROW
BEGIN
    CALL sp_CheckGrant(NEW.AccountID, NEW.RoleID, NEW.OrgID, NEW.PropertyID);
END //

-- ------------------------------------------------------------------------------------
-- M14: status events follow the allowed transitions (a reversal needs STATUS_REVERT), EventNo is
-- numbered per reservation, and RESERVATION.Status always equals the latest event's status
-- ------------------------------------------------------------------------------------
CREATE TRIGGER trg_event_bi BEFORE INSERT ON RESERVATION_STATUS_EVENT FOR EACH ROW
BEGIN
    DECLARE v_Prev VARCHAR(20);
    DECLARE v_PropertyID INT;
    DECLARE v_Code VARCHAR(12);
    DECLARE v_Ok BOOLEAN DEFAULT FALSE;
    DECLARE v_Revert BOOLEAN DEFAULT FALSE;
    DECLARE v_Next INT;

    IF NEW.EventNo IS NULL OR NEW.EventNo = 0 THEN
        SELECT COALESCE(MAX(EventNo), 0) + 1 INTO v_Next
        FROM RESERVATION_STATUS_EVENT WHERE ReservationID = NEW.ReservationID;
        SET NEW.EventNo = v_Next;
    END IF;

    SELECT PropertyID, ConfirmationCode INTO v_PropertyID, v_Code
    FROM RESERVATION WHERE ReservationID = NEW.ReservationID;

    -- the status in force just before this event (late events are placed by EffectiveAt)
    SELECT NewStatus INTO v_Prev
    FROM RESERVATION_STATUS_EVENT
    WHERE ReservationID = NEW.ReservationID AND EffectiveAt <= NEW.EffectiveAt
    ORDER BY EffectiveAt DESC, RecordedAt DESC, EventNo DESC LIMIT 1;

    SET v_Ok = CASE
        WHEN v_Prev IS NULL                   THEN NEW.NewStatus IN ('INQUIRY', 'CONFIRMATION_PENDING', 'CONFIRMED')
        WHEN v_Prev = 'INQUIRY'               THEN NEW.NewStatus IN ('CONFIRMATION_PENDING', 'CONFIRMED', 'CANCELLED')
        WHEN v_Prev = 'CONFIRMATION_PENDING'  THEN NEW.NewStatus IN ('CONFIRMED', 'CANCELLED')
        WHEN v_Prev = 'CONFIRMED'             THEN NEW.NewStatus IN ('IN_HOUSE', 'CANCELLED', 'NO_SHOW')
        WHEN v_Prev = 'IN_HOUSE'              THEN NEW.NewStatus IN ('CHECKED_OUT')
        ELSE FALSE END;
    SET v_Revert = (v_Prev, NEW.NewStatus) IN (('IN_HOUSE', 'CONFIRMED'), ('CHECKED_OUT', 'IN_HOUSE'),
                                               ('CANCELLED', 'CONFIRMED'), ('NO_SHOW', 'CONFIRMED'));
    IF NOT v_Ok AND NOT v_Revert THEN
        CALL sp_Fail(CONCAT('Booking ', v_Code, ' cannot go from ', COALESCE(v_Prev, '(new)'), ' to ', NEW.NewStatus, '.'));
    END IF;
    IF v_Revert AND NOT fn_HasPrivilege(NEW.RecordedByAccountID, v_PropertyID, 'STATUS_REVERT', NEW.RecordedAt) THEN
        CALL sp_Fail(CONCAT('Reverting booking ', v_Code, ' from ', v_Prev, ' to ', NEW.NewStatus,
                            ' needs the STATUS_REVERT privilege.'));
    END IF;
    IF v_Revert AND NEW.Reason IS NULL THEN
        CALL sp_Fail('A status reversal must give a reason.');
    END IF;
END //

CREATE TRIGGER trg_event_ai AFTER INSERT ON RESERVATION_STATUS_EVENT FOR EACH ROW
BEGIN
    UPDATE RESERVATION r
    SET r.Status = (SELECT e.NewStatus FROM RESERVATION_STATUS_EVENT e
                    WHERE e.ReservationID = NEW.ReservationID
                    ORDER BY e.EffectiveAt DESC, e.RecordedAt DESC, e.EventNo DESC LIMIT 1)
    WHERE r.ReservationID = NEW.ReservationID;
END //

-- ------------------------------------------------------------------------------------
-- B4 + M1 (part): a segment lies inside its reservation's stay, and the room's guests fit its type
-- ------------------------------------------------------------------------------------
CREATE PROCEDURE sp_CheckSegment(IN p_ResID INT, IN p_LineNo INT, IN p_TypeID INT, IN p_Start DATE, IN p_End DATE)
BEGIN
    DECLARE v_Arr, v_Dep DATE;
    DECLARE v_Adults, v_Children INT;
    DECLARE v_MaxA, v_MaxC, v_MaxO INT;
    DECLARE v_TypeCode VARCHAR(12);
    SELECT ArrivalDate, DepartureDate INTO v_Arr, v_Dep FROM RESERVATION WHERE ReservationID = p_ResID;
    IF p_Start < v_Arr OR p_End > v_Dep THEN
        CALL sp_Fail(CONCAT('Segment ', p_Start, ' to ', p_End, ' falls outside the stay ', v_Arr, ' to ', v_Dep, '.'));
    END IF;
    SELECT Adults, Children INTO v_Adults, v_Children
    FROM RESERVATION_ROOM WHERE ReservationID = p_ResID AND RoomLineNo = p_LineNo;
    SELECT MaxAdults, MaxChildren, MaxOccupancy, TypeCode INTO v_MaxA, v_MaxC, v_MaxO, v_TypeCode
    FROM ACCOMMODATION_TYPE WHERE TypeID = p_TypeID;
    IF v_Adults > v_MaxA OR v_Children > v_MaxC OR v_Adults + v_Children > v_MaxO THEN
        CALL sp_Fail(CONCAT('Room ', p_LineNo, ' has ', v_Adults, ' adults and ', v_Children, ' children; type ', v_TypeCode,
                            ' allows at most ', v_MaxA, ' adult(s), ', v_MaxC, ' child(ren), ', v_MaxO, ' guest(s).'));
    END IF;
END //

CREATE TRIGGER trg_segment_bi BEFORE INSERT ON STAY_SEGMENT FOR EACH ROW
BEGIN
    CALL sp_CheckSegment(NEW.ReservationID, NEW.RoomLineNo, NEW.TypeID, NEW.StartDate, NEW.EndDate);
END //

CREATE TRIGGER trg_segment_bu BEFORE UPDATE ON STAY_SEGMENT FOR EACH ROW
BEGIN
    CALL sp_CheckSegment(NEW.ReservationID, NEW.RoomLineNo, NEW.TypeID, NEW.StartDate, NEW.EndDate);
END //

-- ------------------------------------------------------------------------------------
-- B4 (guest count change), B7 (check-in) and B8 (check-out) on a booked room
-- ------------------------------------------------------------------------------------
CREATE TRIGGER trg_resroom_bu BEFORE UPDATE ON RESERVATION_ROOM FOR EACH ROW
BEGIN
    DECLARE v_Status VARCHAR(20);
    DECLARE v_Code VARCHAR(12);
    DECLARE v_Balance DECIMAL(14,2);
    DECLARE v_UnitNo VARCHAR(10);
    DECLARE v_Cond VARCHAR(10);
    DECLARE v_TypeCode VARCHAR(12);

    SELECT Status, ConfirmationCode, BalanceDue INTO v_Status, v_Code, v_Balance
    FROM RESERVATION WHERE ReservationID = NEW.ReservationID;

    IF NEW.Adults <> OLD.Adults OR NEW.Children <> OLD.Children THEN
        SELECT t.TypeCode INTO v_TypeCode
        FROM STAY_SEGMENT s JOIN ACCOMMODATION_TYPE t ON t.TypeID = s.TypeID
        WHERE s.ReservationID = NEW.ReservationID AND s.RoomLineNo = NEW.RoomLineNo
          AND (NEW.Adults > t.MaxAdults OR NEW.Children > t.MaxChildren OR NEW.Adults + NEW.Children > t.MaxOccupancy)
        LIMIT 1;
        IF v_TypeCode IS NOT NULL THEN
            CALL sp_Fail(CONCAT(NEW.Adults, ' adults and ', NEW.Children, ' children do not fit type ', v_TypeCode,
                                ', which this room is booked into.'));
        END IF;
    END IF;

    IF OLD.CheckedInAt IS NULL AND NEW.CheckedInAt IS NOT NULL THEN
        IF v_Status NOT IN ('CONFIRMED', 'IN_HOUSE') THEN
            CALL sp_Fail(CONCAT('Booking ', v_Code, ' is ', v_Status, '; only a CONFIRMED booking can check in.'));
        END IF;
        SELECT u.UnitNo, u.HousekeepingCondition INTO v_UnitNo, v_Cond
        FROM ROOM_ASSIGNMENT a JOIN ACCOMMODATION_UNIT u ON u.UnitID = a.UnitID
        WHERE a.ReservationID = NEW.ReservationID AND a.RoomLineNo = NEW.RoomLineNo
          AND a.FromDate <= DATE(NEW.CheckedInAt) AND a.ToDate > DATE(NEW.CheckedInAt)
        LIMIT 1;
        IF v_UnitNo IS NULL THEN
            CALL sp_Fail(CONCAT('Room ', NEW.RoomLineNo, ' of booking ', v_Code, ' has no unit assigned for ',
                                DATE(NEW.CheckedInAt), '; assign one before check-in.'));
        END IF;
        IF v_Cond NOT IN ('CLEAN', 'INSPECTED') THEN
            CALL sp_Fail(CONCAT('Unit ', v_UnitNo, ' is ', v_Cond, '; it must be CLEAN or INSPECTED before check-in.'));
        END IF;
    END IF;

    IF OLD.CheckedOutAt IS NULL AND NEW.CheckedOutAt IS NOT NULL AND v_Balance <> 0 THEN
        CALL sp_Fail(CONCAT('Booking ', v_Code, ' still owes ', FORMAT(v_Balance, 0), '; settle its folios before check-out.'));
    END IF;
END //

-- after check-in or check-out the unit needs cleaning
CREATE TRIGGER trg_resroom_au AFTER UPDATE ON RESERVATION_ROOM FOR EACH ROW
BEGIN
    IF (OLD.CheckedInAt IS NULL AND NEW.CheckedInAt IS NOT NULL)
       OR (OLD.CheckedOutAt IS NULL AND NEW.CheckedOutAt IS NOT NULL) THEN
        UPDATE ACCOMMODATION_UNIT u
        JOIN ROOM_ASSIGNMENT a ON a.UnitID = u.UnitID
        SET u.HousekeepingCondition = 'DIRTY'
        WHERE a.ReservationID = NEW.ReservationID AND a.RoomLineNo = NEW.RoomLineNo
          AND a.FromDate <= DATE(COALESCE(NEW.CheckedOutAt, NEW.CheckedInAt))
          AND a.ToDate >= DATE(COALESCE(NEW.CheckedOutAt, NEW.CheckedInAt));
    END IF;
END //

-- ------------------------------------------------------------------------------------
-- Billing rules on FOLIO_TRANSACTION. They run after trg_tx_bi_derive / trg_tx_bu_derive (file 04),
-- which fill in the folio's property and reservation and compute derived amounts first.
--   B9  nothing is posted to a closed folio         M10 a room charge's night lies inside its segment
--   B10 refunds never exceed their payment          M11 a void only before Night Audit closes that night
--   B11 an invoiced line cannot change              B12 stock never goes below zero
--   B24 a late line carries a reason                B25 an item belongs to the folio's organization/property
--   P1  posted and voided lines are never deleted
-- ------------------------------------------------------------------------------------
CREATE TRIGGER trg_tx_bi_rules BEFORE INSERT ON FOLIO_TRANSACTION FOR EACH ROW
BEGIN
    DECLARE v_FolioStatus VARCHAR(6);
    DECLARE v_BizDate DATE;
    DECLARE v_OrgID INT;
    DECLARE v_SegStart, v_SegEnd DATE;
    DECLARE v_ItemOrg, v_ItemProperty INT;
    DECLARE v_ItemActive, v_Track BOOLEAN;
    DECLARE v_Stock INT;
    DECLARE v_ItemName VARCHAR(120);
    DECLARE v_ParentType VARCHAR(12);
    DECLARE v_ParentStatus VARCHAR(8);
    DECLARE v_ParentAmount DECIMAL(14,2);
    DECLARE v_Taken DECIMAL(14,2);
    DECLARE v_TaxName VARCHAR(60);
    DECLARE v_TaxFrom, v_TaxTo DATE;
    DECLARE v_Applies VARCHAR(14);
    DECLARE v_Inclusive BOOLEAN;

    SELECT f.Status, p.BusinessDate, p.OrgID INTO v_FolioStatus, v_BizDate, v_OrgID
    FROM FOLIO f JOIN PROPERTY p ON p.PropertyID = f.PropertyID WHERE f.FolioID = NEW.FolioID;

    IF v_FolioStatus = 'CLOSED' THEN
        CALL sp_Fail(CONCAT('Folio ', NEW.FolioID, ' is CLOSED; nothing can be posted until it is reopened.'));
    END IF;
    IF NEW.Status = 'VOIDED' THEN
        CALL sp_Fail('A transaction cannot be created as VOIDED.');
    END IF;
    IF NEW.ServiceDate > v_BizDate AND NEW.TransactionType NOT IN ('ROOM_CHARGE', 'ITEM_CHARGE', 'TAX') THEN
        CALL sp_Fail(CONCAT('A ', NEW.TransactionType, ' cannot be dated after the business date ', v_BizDate, '.'));
    END IF;
    IF NEW.Status = 'PENDING' AND NEW.ServiceDate <= v_BizDate THEN
        CALL sp_Fail(CONCAT('Only lines dated after the business date ', v_BizDate, ' can be PENDING.'));
    END IF;
    IF NEW.IsLateEntry AND NEW.LateEntryReason IS NULL THEN
        CALL sp_Fail(CONCAT('Service date ', NEW.ServiceDate, ' is before the business date ', v_BizDate,
                            '; a late-entry reason is required.'));
    END IF;

    IF NEW.TransactionType = 'ROOM_CHARGE' THEN
        SELECT StartDate, EndDate INTO v_SegStart, v_SegEnd FROM STAY_SEGMENT
        WHERE ReservationID = NEW.ReservationID AND RoomLineNo = NEW.RoomLineNo AND SegmentNo = NEW.SegmentNo;
        IF v_SegStart IS NULL THEN
            CALL sp_Fail(CONCAT('Room ', NEW.RoomLineNo, ' segment ', NEW.SegmentNo, ' does not exist on this folio''s booking.'));
        END IF;
        IF NEW.ServiceDate < v_SegStart OR NEW.ServiceDate >= v_SegEnd THEN
            CALL sp_Fail(CONCAT('Night ', NEW.ServiceDate, ' is outside segment ', NEW.SegmentNo, ' of room ', NEW.RoomLineNo,
                                ' (', v_SegStart, ' to ', v_SegEnd, ').'));
        END IF;

    ELSEIF NEW.TransactionType = 'ITEM_CHARGE' THEN
        SELECT o.OrgID, o.PropertyID, o.IsActive, o.OfferingName, ps.TrackStock, ps.StockQuantity
        INTO v_ItemOrg, v_ItemProperty, v_ItemActive, v_ItemName, v_Track, v_Stock
        FROM PRODUCT_SERVICE ps JOIN OFFERING o ON o.OfferingID = ps.OfferingID
        WHERE ps.OfferingID = NEW.ItemID;
        IF v_ItemOrg <> v_OrgID THEN
            CALL sp_Fail(CONCAT('Item ', v_ItemName, ' belongs to another organization.'));
        END IF;
        IF v_ItemProperty IS NOT NULL AND v_ItemProperty <> NEW.PropertyID THEN
            CALL sp_Fail(CONCAT('Item ', v_ItemName, ' is sold only at another property.'));
        END IF;
        IF NOT v_ItemActive THEN
            CALL sp_Fail(CONCAT('Item ', v_ItemName, ' is inactive and cannot be sold.'));
        END IF;
        IF v_Track AND v_Stock < NEW.Quantity THEN
            CALL sp_Fail(CONCAT('Only ', v_Stock, ' of ', v_ItemName, ' left in stock; cannot post ', NEW.Quantity, '.'));
        END IF;

    ELSEIF NEW.TransactionType = 'TAX' THEN
        SELECT TransactionType, Status INTO v_ParentType, v_ParentStatus
        FROM FOLIO_TRANSACTION WHERE TransactionID = NEW.ParentTransactionID;
        IF v_ParentType NOT IN ('ROOM_CHARGE', 'ITEM_CHARGE') THEN
            CALL sp_Fail('A tax line must point at a room charge or an item charge on the same folio.');
        END IF;
        IF v_ParentStatus = 'VOIDED' THEN
            CALL sp_Fail(CONCAT('Transaction ', NEW.ParentTransactionID, ' is VOIDED; it cannot be taxed.'));
        END IF;
        SELECT TaxName, ValidFrom, ValidTo, AppliesTo, IsInclusive
        INTO v_TaxName, v_TaxFrom, v_TaxTo, v_Applies, v_Inclusive
        FROM TAX_FEE WHERE TaxID = NEW.TaxID;
        IF NEW.ServiceDate < v_TaxFrom OR (v_TaxTo IS NOT NULL AND NEW.ServiceDate > v_TaxTo) THEN
            CALL sp_Fail(CONCAT('Tax ', v_TaxName, ' is not in force on ', NEW.ServiceDate, '.'));
        END IF;
        IF (v_Applies = 'ACCOMMODATION' AND v_ParentType <> 'ROOM_CHARGE')
           OR (v_Applies = 'ITEMS' AND v_ParentType <> 'ITEM_CHARGE') THEN
            CALL sp_Fail(CONCAT('Tax ', v_TaxName, ' applies to ', v_Applies, ' only.'));
        END IF;
        IF v_Inclusive THEN
            CALL sp_Fail(CONCAT('Tax ', v_TaxName, ' is inclusive (already inside the price) and is not posted as a line.'));
        END IF;
        IF EXISTS (SELECT 1 FROM FOLIO_TRANSACTION WHERE ParentTransactionID = NEW.ParentTransactionID
                   AND TaxID = NEW.TaxID AND Status <> 'VOIDED') THEN
            CALL sp_Fail(CONCAT('Tax ', v_TaxName, ' is already applied to transaction ', NEW.ParentTransactionID, '.'));
        END IF;

    ELSEIF NEW.TransactionType = 'REFUND' THEN
        SELECT TransactionType, Status, Amount INTO v_ParentType, v_ParentStatus, v_ParentAmount
        FROM FOLIO_TRANSACTION WHERE TransactionID = NEW.ParentTransactionID;
        IF v_ParentType <> 'PAYMENT' OR v_ParentStatus = 'VOIDED' THEN
            CALL sp_Fail('A refund must point at a live payment on the same folio.');
        END IF;
        SELECT COALESCE(SUM(Amount), 0) INTO v_Taken FROM FOLIO_TRANSACTION
        WHERE ParentTransactionID = NEW.ParentTransactionID AND TransactionType = 'REFUND' AND Status <> 'VOIDED';
        IF NEW.Amount > v_ParentAmount - v_Taken THEN
            CALL sp_Fail(CONCAT('Refund ', FORMAT(NEW.Amount, 0), ' exceeds the ', FORMAT(v_ParentAmount - v_Taken, 0),
                                ' still refundable on payment ', NEW.ParentTransactionID, '.'));
        END IF;

    ELSEIF NEW.TransactionType = 'ADJUSTMENT' THEN
        SELECT TransactionType, Status, Amount INTO v_ParentType, v_ParentStatus, v_ParentAmount
        FROM FOLIO_TRANSACTION WHERE TransactionID = NEW.ParentTransactionID;
        IF v_ParentType NOT IN ('ROOM_CHARGE', 'ITEM_CHARGE', 'TAX') OR v_ParentStatus = 'VOIDED' THEN
            CALL sp_Fail('An adjustment must correct a live charge or tax line on the same folio.');
        END IF;
        SELECT COALESCE(SUM(Amount), 0) INTO v_Taken FROM FOLIO_TRANSACTION
        WHERE ParentTransactionID = NEW.ParentTransactionID AND TransactionType = 'ADJUSTMENT' AND Status <> 'VOIDED';
        IF NEW.Amount < 0 AND -NEW.Amount > v_ParentAmount + v_Taken THEN
            CALL sp_Fail(CONCAT('Discount ', FORMAT(-NEW.Amount, 0), ' is larger than what is left of charge ',
                                NEW.ParentTransactionID, ' (', FORMAT(v_ParentAmount + v_Taken, 0), ').'));
        END IF;
    END IF;
END //

CREATE TRIGGER trg_tx_bu_rules BEFORE UPDATE ON FOLIO_TRANSACTION FOR EACH ROW
BEGIN
    DECLARE v_FolioStatus VARCHAR(6);
    DECLARE v_BizDate DATE;
    DECLARE v_InvStatus VARCHAR(8);
    DECLARE v_DocNo VARCHAR(20);
    DECLARE v_SegStart, v_SegEnd DATE;
    DECLARE v_Taken DECIMAL(14,2);
    DECLARE v_ParentAmount DECIMAL(14,2);
    DECLARE v_Stock INT;
    DECLARE v_Track BOOLEAN;
    DECLARE v_ItemName VARCHAR(120);

    SELECT f.Status, p.BusinessDate INTO v_FolioStatus, v_BizDate
    FROM FOLIO f JOIN PROPERTY p ON p.PropertyID = f.PropertyID WHERE f.FolioID = OLD.FolioID;

    IF OLD.Status = 'VOIDED' THEN
        CALL sp_Fail(CONCAT('Transaction ', OLD.TransactionID, ' is VOIDED and can no longer be changed.'));
    END IF;
    IF NEW.FolioID <> OLD.FolioID OR NEW.TransactionType <> OLD.TransactionType OR NEW.PropertyID <> OLD.PropertyID THEN
        CALL sp_Fail('A transaction cannot move to another folio or change type; void it and post a new one.');
    END IF;
    IF v_FolioStatus = 'CLOSED' THEN
        CALL sp_Fail(CONCAT('Folio ', OLD.FolioID, ' is CLOSED; reopen it before changing its transactions.'));
    END IF;

    -- B11: a line on an issued invoice is frozen (attaching it to an invoice is the only change allowed)
    IF OLD.InvoiceID IS NOT NULL THEN
        SELECT Status, DocNo INTO v_InvStatus, v_DocNo FROM INVOICE WHERE InvoiceID = OLD.InvoiceID;
        IF v_InvStatus = 'ISSUED' THEN
            CALL sp_Fail(CONCAT('Transaction ', OLD.TransactionID, ' is on invoice ', v_DocNo,
                                '; cancel that invoice with a credit note first.'));
        END IF;
    END IF;
    IF NEW.InvoiceID IS NOT NULL AND OLD.InvoiceID IS NULL
       AND (NEW.Status <> 'POSTED' OR NEW.TransactionType NOT IN ('ROOM_CHARGE', 'ITEM_CHARGE', 'TAX', 'ADJUSTMENT')) THEN
        CALL sp_Fail('Only POSTED charges, tax lines and adjustments can be put on an invoice.');
    END IF;

    -- M11 + B10: when a void is allowed
    IF NEW.Status = 'VOIDED' THEN
        IF OLD.ServiceDate < v_BizDate THEN
            CALL sp_Fail(CONCAT('Day ', OLD.ServiceDate, ' is closed by Night Audit (business date ', v_BizDate,
                                '); correct it with an adjustment or refund, not a void.'));
        END IF;
        IF EXISTS (SELECT 1 FROM FOLIO_TRANSACTION WHERE ParentTransactionID = OLD.TransactionID
                   AND Status <> 'VOIDED') THEN
            CALL sp_Fail(CONCAT('Transaction ', OLD.TransactionID, ' has live tax lines, refunds or adjustments; void those first.'));
        END IF;
    END IF;

    IF OLD.Status = 'POSTED' AND NEW.Status = 'PENDING' THEN
        CALL sp_Fail('A POSTED transaction cannot go back to PENDING.');
    END IF;
    IF NEW.Status = 'POSTED' AND NEW.ServiceDate > v_BizDate THEN
        CALL sp_Fail(CONCAT('Date ', NEW.ServiceDate, ' is after the business date ', v_BizDate,
                            '; the line stays PENDING until Night Audit reaches it.'));
    END IF;
    IF NEW.Status = 'PENDING' AND NEW.ServiceDate <= v_BizDate THEN
        CALL sp_Fail(CONCAT('Only lines dated after the business date ', v_BizDate, ' can be PENDING.'));
    END IF;
    IF NEW.IsLateEntry AND NEW.LateEntryReason IS NULL THEN
        CALL sp_Fail(CONCAT('Service date ', NEW.ServiceDate, ' is before the business date ', v_BizDate,
                            '; a late-entry reason is required.'));
    END IF;

    IF NEW.TransactionType = 'ROOM_CHARGE' AND NEW.ServiceDate <> OLD.ServiceDate THEN
        SELECT StartDate, EndDate INTO v_SegStart, v_SegEnd FROM STAY_SEGMENT
        WHERE ReservationID = NEW.ReservationID AND RoomLineNo = NEW.RoomLineNo AND SegmentNo = NEW.SegmentNo;
        IF NEW.ServiceDate < v_SegStart OR NEW.ServiceDate >= v_SegEnd THEN
            CALL sp_Fail(CONCAT('Night ', NEW.ServiceDate, ' is outside segment ', NEW.SegmentNo, ' (', v_SegStart,
                                ' to ', v_SegEnd, ').'));
        END IF;
    END IF;

    IF NEW.TransactionType = 'REFUND' AND NEW.Status <> 'VOIDED' AND NEW.Amount <> OLD.Amount THEN
        SELECT Amount INTO v_ParentAmount FROM FOLIO_TRANSACTION WHERE TransactionID = NEW.ParentTransactionID;
        SELECT COALESCE(SUM(Amount), 0) INTO v_Taken FROM FOLIO_TRANSACTION
        WHERE ParentTransactionID = NEW.ParentTransactionID AND TransactionType = 'REFUND'
          AND Status <> 'VOIDED' AND TransactionID <> NEW.TransactionID;
        IF NEW.Amount > v_ParentAmount - v_Taken THEN
            CALL sp_Fail(CONCAT('Refund ', FORMAT(NEW.Amount, 0), ' exceeds the ', FORMAT(v_ParentAmount - v_Taken, 0),
                                ' still refundable on payment ', NEW.ParentTransactionID, '.'));
        END IF;
    END IF;
    IF NEW.TransactionType = 'PAYMENT' AND NEW.Status <> 'VOIDED' AND NEW.Amount < OLD.Amount THEN
        SELECT COALESCE(SUM(Amount), 0) INTO v_Taken FROM FOLIO_TRANSACTION
        WHERE ParentTransactionID = NEW.TransactionID AND TransactionType = 'REFUND' AND Status <> 'VOIDED';
        IF NEW.Amount < v_Taken THEN
            CALL sp_Fail(CONCAT('Payment ', NEW.TransactionID, ' cannot drop below the ', FORMAT(v_Taken, 0),
                                ' already refunded from it.'));
        END IF;
    END IF;
    IF NEW.TransactionType = 'ITEM_CHARGE' AND NEW.Status <> 'VOIDED' AND NEW.Quantity > OLD.Quantity THEN
        SELECT ps.TrackStock, ps.StockQuantity, o.OfferingName INTO v_Track, v_Stock, v_ItemName
        FROM PRODUCT_SERVICE ps JOIN OFFERING o ON o.OfferingID = ps.OfferingID WHERE ps.OfferingID = NEW.ItemID;
        IF v_Track AND v_Stock < NEW.Quantity - OLD.Quantity THEN
            CALL sp_Fail(CONCAT('Only ', v_Stock, ' more of ', v_ItemName, ' in stock; cannot raise the quantity to ',
                                NEW.Quantity, '.'));
        END IF;
    END IF;
END //

-- P1: posted and voided lines are the audit trail and are never deleted; only a PENDING line (a planned
-- future charge that never reached the guest's statement) may be removed
CREATE TRIGGER trg_tx_bd_rules BEFORE DELETE ON FOLIO_TRANSACTION FOR EACH ROW
BEGIN
    DECLARE v_FolioStatus VARCHAR(6);
    DECLARE v_VisitID INT;
    SELECT Status INTO v_FolioStatus FROM FOLIO WHERE FolioID = OLD.FolioID;
    IF OLD.Status <> 'PENDING' THEN
        CALL sp_Fail(CONCAT('Transaction ', OLD.TransactionID, ' is ', OLD.Status,
                            '; only PENDING lines can be deleted, posted ones must be voided.'));
    END IF;
    IF OLD.InvoiceID IS NOT NULL THEN
        CALL sp_Fail(CONCAT('Transaction ', OLD.TransactionID, ' is on an invoice and cannot be deleted.'));
    END IF;
    IF v_FolioStatus = 'CLOSED' THEN
        CALL sp_Fail(CONCAT('Folio ', OLD.FolioID, ' is CLOSED; its lines cannot be deleted.'));
    END IF;
    IF EXISTS (SELECT 1 FROM FOLIO_TRANSACTION WHERE ParentTransactionID = OLD.TransactionID) THEN
        CALL sp_Fail(CONCAT('Transaction ', OLD.TransactionID, ' has tax lines or adjustments; delete those first.'));
    END IF;
    SELECT VisitID INTO v_VisitID FROM FACILITY_VISIT WHERE EntryTransactionID = OLD.TransactionID LIMIT 1;
    IF v_VisitID IS NOT NULL THEN
        CALL sp_Fail(CONCAT('Transaction ', OLD.TransactionID, ' is the entry charge of facility visit ', v_VisitID, '.'));
    END IF;
END //

-- B12: posting a stock-tracked item takes it out of stock; voiding or deleting the line puts it back
CREATE TRIGGER trg_tx_ai_stock AFTER INSERT ON FOLIO_TRANSACTION FOR EACH ROW
BEGIN
    IF NEW.TransactionType = 'ITEM_CHARGE' THEN
        UPDATE PRODUCT_SERVICE SET StockQuantity = StockQuantity - NEW.Quantity
        WHERE OfferingID = NEW.ItemID AND TrackStock;
    END IF;
END //

CREATE TRIGGER trg_tx_au_stock AFTER UPDATE ON FOLIO_TRANSACTION FOR EACH ROW
BEGIN
    IF NEW.TransactionType = 'ITEM_CHARGE' THEN
        IF NEW.Status = 'VOIDED' AND OLD.Status <> 'VOIDED' THEN
            UPDATE PRODUCT_SERVICE SET StockQuantity = StockQuantity + OLD.Quantity
            WHERE OfferingID = OLD.ItemID AND TrackStock;
        ELSEIF NEW.Quantity <> OLD.Quantity THEN
            UPDATE PRODUCT_SERVICE SET StockQuantity = StockQuantity - (NEW.Quantity - OLD.Quantity)
            WHERE OfferingID = NEW.ItemID AND TrackStock;
        END IF;
    END IF;
END //

CREATE TRIGGER trg_tx_ad_stock AFTER DELETE ON FOLIO_TRANSACTION FOR EACH ROW
BEGIN
    IF OLD.TransactionType = 'ITEM_CHARGE' AND OLD.Status <> 'VOIDED' THEN
        UPDATE PRODUCT_SERVICE SET StockQuantity = StockQuantity + OLD.Quantity
        WHERE OfferingID = OLD.ItemID AND TrackStock;
    END IF;
END //

-- ------------------------------------------------------------------------------------
-- M7, B18, B25 on FEEDBACK: a stay review comes after the author checked in, never for a booking that
-- did not happen, under the stay's own organization and about an offering of that stay's property;
-- a staff report comes from someone employed by the organization on that date
-- ------------------------------------------------------------------------------------
CREATE TRIGGER trg_feedback_bi BEFORE INSERT ON FEEDBACK FOR EACH ROW
BEGIN
    DECLARE v_Status VARCHAR(20);
    DECLARE v_Code VARCHAR(12);
    DECLARE v_StayOrg, v_StayProperty INT;
    DECLARE v_CheckIn DATETIME;
    DECLARE v_OffProperty INT;
    DECLARE v_OffName VARCHAR(120);

    IF NEW.ReservationID IS NOT NULL THEN
        SELECT r.Status, r.ConfirmationCode, p.OrgID, r.PropertyID INTO v_Status, v_Code, v_StayOrg, v_StayProperty
        FROM RESERVATION r JOIN PROPERTY p ON p.PropertyID = r.PropertyID WHERE r.ReservationID = NEW.ReservationID;
        IF v_Status NOT IN ('IN_HOUSE', 'CHECKED_OUT') THEN
            CALL sp_Fail(CONCAT('Booking ', v_Code, ' is ', v_Status, '; only guests who stayed can review it.'));
        END IF;
        IF v_StayOrg <> NEW.OrgID THEN
            CALL sp_Fail(CONCAT('A review of booking ', v_Code, ' must be filed under organization ', v_StayOrg, '.'));
        END IF;
        SELECT MIN(rr.CheckedInAt) INTO v_CheckIn
        FROM RESERVATION_GUEST rg
        JOIN RESERVATION_ROOM rr ON rr.ReservationID = rg.ReservationID
                                AND (rg.RoomLineNo IS NULL OR rr.RoomLineNo = rg.RoomLineNo)
        WHERE rg.ReservationID = NEW.ReservationID AND rg.GuestPersonID = NEW.AuthorPersonID;
        IF v_CheckIn IS NULL OR v_CheckIn > NEW.SubmittedAt THEN
            CALL sp_Fail('A stay review can only be submitted after the guest has checked in.');
        END IF;
        IF NEW.OfferingID IS NOT NULL THEN
            SELECT PropertyID, OfferingName INTO v_OffProperty, v_OffName FROM OFFERING WHERE OfferingID = NEW.OfferingID;
            IF v_OffProperty IS NOT NULL AND v_OffProperty <> v_StayProperty THEN
                CALL sp_Fail(CONCAT(v_OffName, ' is at another property, not at the property of this stay.'));
            END IF;
        END IF;
    END IF;

    IF NEW.Channel = 'STAFF_REPORT' AND NOT EXISTS (
        SELECT 1 FROM EMPLOYMENT e
        WHERE e.PersonID = NEW.AuthorPersonID AND e.OrgID = NEW.OrgID
          AND e.StartDate <= DATE(NEW.SubmittedAt) AND (e.EndDate IS NULL OR e.EndDate >= DATE(NEW.SubmittedAt))) THEN
        CALL sp_Fail('Only a current employee of this organization can file a STAFF_REPORT.');
    END IF;
END //

DELIMITER ;
