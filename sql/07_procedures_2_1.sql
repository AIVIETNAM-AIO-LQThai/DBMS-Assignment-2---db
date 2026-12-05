-- =====================================================================================
-- Part 2.1 — Insert, update and delete procedures for ONE table: FOLIO_TRANSACTION
--
-- A folio is a guest's bill; each FOLIO_TRANSACTION row is one line on it: a room night, an item,
-- a tax line, a payment, a refund or an adjustment. These procedures are the only way the app
-- writes to the table. Each one validates its input and stops with a message that names the exact
-- problem. Rules that compare several rows (stock, refund limits, the night of a room charge,
-- invoice locks, Night Audit) are enforced by the triggers in 03 and 04; their messages reach the
-- caller unchanged, so the procedures do not repeat those checks.
--
-- Every procedure runs in one transaction: if any step fails, nothing is kept.
-- =====================================================================================
USE hotel_pms;

DROP PROCEDURE IF EXISTS sp_InsertFolioTransaction;
DROP PROCEDURE IF EXISTS sp_UpdateFolioTransaction;
DROP PROCEDURE IF EXISTS sp_DeleteFolioTransaction;

DELIMITER //

-- -------------------------------------------------------------------------------------
-- INSERT: post a new line to a folio.
--   p_TransactionType   ROOM_CHARGE | ITEM_CHARGE | TAX | PAYMENT | REFUND | ADJUSTMENT
--   p_ServiceDate       the business date the line belongs to (for a room charge: the night)
--   p_Amount            required for PAYMENT, REFUND and ADJUSTMENT (signed); optional for ROOM_CHARGE
--                       (defaults to the rate plan's price for that night); must be empty for
--                       ITEM_CHARGE and TAX, whose amounts are computed
--   p_RoomLineNo/p_SegmentNo   ROOM_CHARGE: which booked room and which segment of its stay
--   p_ItemID/p_Quantity        ITEM_CHARGE
--   p_TaxID                    TAX (a manual tax line; charges posted here get their taxes automatically)
--   p_ParentTransactionID      TAX, REFUND (the payment returned), ADJUSTMENT (the charge corrected)
--   p_PaymentMethod/p_ExternalPaymentRef   PAYMENT and REFUND
--   p_AdjustmentReason         ADJUSTMENT
--   p_LateEntryReason          required when the date is before the property's business date
--   p_PostedByAccountID        who posts; needs the FOLIO_POST privilege at the folio's property
-- A ROOM_CHARGE or ITEM_CHARGE is followed automatically by one TAX line for every exclusive tax of
-- the property that is in force on that date and applies to that kind of charge.
-- -------------------------------------------------------------------------------------
CREATE PROCEDURE sp_InsertFolioTransaction(
    IN  p_FolioID             INT,
    IN  p_TransactionType     VARCHAR(12),
    IN  p_ServiceDate         DATE,
    IN  p_Amount              DECIMAL(14,2),
    IN  p_RoomLineNo          INT,
    IN  p_SegmentNo           INT,
    IN  p_ItemID              INT,
    IN  p_Quantity            INT,
    IN  p_TaxID               INT,
    IN  p_ParentTransactionID INT,
    IN  p_PaymentMethod       VARCHAR(16),
    IN  p_ExternalPaymentRef  VARCHAR(60),
    IN  p_AdjustmentReason    VARCHAR(255),
    IN  p_Description         VARCHAR(255),
    IN  p_LateEntryReason     VARCHAR(255),
    IN  p_PostedByAccountID   INT,
    OUT p_NewTransactionID    INT)
BEGIN
    DECLARE v_Type VARCHAR(12) DEFAULT UPPER(TRIM(p_TransactionType));
    DECLARE v_Method VARCHAR(16) DEFAULT UPPER(TRIM(p_PaymentMethod));
    DECLARE v_FolioKind VARCHAR(12);
    DECLARE v_FolioStatus VARCHAR(6);
    DECLARE v_FolioName VARCHAR(80);
    DECLARE v_PropertyID INT;
    DECLARE v_PropertyName VARCHAR(120);
    DECLARE v_BizDate DATE;
    DECLARE v_ResID INT;
    DECLARE v_ResCode VARCHAR(12);
    DECLARE v_ResStatus VARCHAR(20);
    DECLARE v_Arrival, v_Departure DATE;
    DECLARE v_AcctStatus VARCHAR(10);
    DECLARE v_AcctEmail VARCHAR(120);
    DECLARE v_Amount DECIMAL(14,2) DEFAULT p_Amount;
    DECLARE v_Plan, v_TypeID, v_Adults, v_Children INT;
    DECLARE v_ItemCount INT;
    DECLARE v_NewID INT;
    DECLARE v_PostedAmount DECIMAL(14,2);
    DECLARE v_Existing INT;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    -- ---- who and where
    IF p_FolioID IS NULL THEN
        CALL sp_Fail('Choose the folio to post to.');
    END IF;
    SELECT f.FolioKind, f.Status, f.FolioName, f.PropertyID, p.PropertyName, p.BusinessDate, f.ReservationID
    INTO v_FolioKind, v_FolioStatus, v_FolioName, v_PropertyID, v_PropertyName, v_BizDate, v_ResID
    FROM FOLIO f JOIN PROPERTY p ON p.PropertyID = f.PropertyID
    WHERE f.FolioID = p_FolioID;
    IF v_FolioKind IS NULL THEN
        CALL sp_Fail(CONCAT('Folio ', p_FolioID, ' does not exist.'));
    END IF;
    IF v_FolioStatus = 'CLOSED' THEN
        CALL sp_Fail(CONCAT('Folio "', v_FolioName, '" is CLOSED; reopen it before posting.'));
    END IF;

    IF p_PostedByAccountID IS NULL THEN
        CALL sp_Fail('The posting user is required.');
    END IF;
    SELECT AccountStatus, LoginEmail INTO v_AcctStatus, v_AcctEmail
    FROM USER_ACCOUNT WHERE AccountID = p_PostedByAccountID;
    IF v_AcctStatus IS NULL THEN
        CALL sp_Fail(CONCAT('User account ', p_PostedByAccountID, ' does not exist.'));
    END IF;
    IF v_AcctStatus <> 'ACTIVE' THEN
        CALL sp_Fail(CONCAT('Account ', v_AcctEmail, ' is ', v_AcctStatus, ' and cannot post transactions.'));
    END IF;
    IF NOT fn_HasPrivilege(p_PostedByAccountID, v_PropertyID, 'FOLIO_POST', NOW()) THEN
        CALL sp_Fail(CONCAT(v_AcctEmail, ' has no FOLIO_POST privilege at ', v_PropertyName, '.'));
    END IF;

    -- ---- type and date
    IF v_Type IS NULL OR v_Type NOT IN ('ROOM_CHARGE', 'ITEM_CHARGE', 'TAX', 'PAYMENT', 'REFUND', 'ADJUSTMENT') THEN
        CALL sp_Fail(CONCAT('Type "', COALESCE(p_TransactionType, ''),
                            '" is not valid; use ROOM_CHARGE, ITEM_CHARGE, TAX, PAYMENT, REFUND or ADJUSTMENT.'));
    END IF;
    IF p_ServiceDate IS NULL AND v_Type <> 'TAX' THEN
        CALL sp_Fail('The service date is required.');
    END IF;
    IF p_ServiceDate < v_BizDate AND (p_LateEntryReason IS NULL OR TRIM(p_LateEntryReason) = '') THEN
        CALL sp_Fail(CONCAT('Date ', p_ServiceDate, ' is before the business date ', v_BizDate,
                            '; a late-entry reason is required.'));
    END IF;
    IF p_ServiceDate > v_BizDate AND v_Type IN ('PAYMENT', 'REFUND', 'ADJUSTMENT') THEN
        CALL sp_Fail(CONCAT('A ', v_Type, ' cannot be dated after the business date ', v_BizDate, '.'));
    END IF;

    -- ---- the booking behind a reservation folio
    IF v_ResID IS NOT NULL THEN
        SELECT ConfirmationCode, Status, ArrivalDate, DepartureDate INTO v_ResCode, v_ResStatus, v_Arrival, v_Departure
        FROM RESERVATION WHERE ReservationID = v_ResID;
        IF v_ResStatus IN ('CANCELLED', 'NO_SHOW') AND v_Type IN ('ROOM_CHARGE', 'ITEM_CHARGE') THEN
            CALL sp_Fail(CONCAT('Booking ', v_ResCode, ' is ', v_ResStatus, '; no new charges can be posted to it.'));
        END IF;
        IF v_Type = 'ITEM_CHARGE' AND (p_ServiceDate < v_Arrival OR p_ServiceDate > v_Departure) THEN
            CALL sp_Fail(CONCAT('Date ', p_ServiceDate, ' is outside the stay of booking ', v_ResCode, ' (',
                                v_Arrival, ' to ', v_Departure, ').'));
        END IF;
    END IF;

    -- ---- amount format
    IF v_Amount IS NOT NULL AND v_Amount <> ROUND(v_Amount, 0) THEN
        CALL sp_Fail('Amounts are in VND and must be whole numbers.');
    END IF;
    IF v_Amount IS NOT NULL AND ABS(v_Amount) > 1000000000 THEN
        CALL sp_Fail('An amount above 1,000,000,000 VND needs to be split or checked with accounting.');
    END IF;

    -- ---- what each type needs
    IF v_Type = 'ROOM_CHARGE' THEN
        IF v_FolioKind <> 'RESERVATION' THEN
            CALL sp_Fail('Room charges can only be posted to a reservation folio, not to a house account.');
        END IF;
        IF p_RoomLineNo IS NULL OR p_SegmentNo IS NULL THEN
            CALL sp_Fail('A room charge needs the booked room line and the segment of its stay.');
        END IF;
        IF v_Amount IS NULL THEN          -- default: the plan's price for that one night
            SELECT s.RatePlanID, s.TypeID, rr.Adults, rr.Children INTO v_Plan, v_TypeID, v_Adults, v_Children
            FROM STAY_SEGMENT s JOIN RESERVATION_ROOM rr ON rr.ReservationID = s.ReservationID AND rr.RoomLineNo = s.RoomLineNo
            WHERE s.ReservationID = v_ResID AND s.RoomLineNo = p_RoomLineNo AND s.SegmentNo = p_SegmentNo;
            IF v_Plan IS NULL THEN
                CALL sp_Fail(CONCAT('Booking ', v_ResCode, ' has no room ', p_RoomLineNo, ' segment ', p_SegmentNo, '.'));
            END IF;
            SET v_Amount = fn_QuoteStay(v_Plan, v_TypeID, p_ServiceDate, DATE_ADD(p_ServiceDate, INTERVAL 1 DAY),
                                        v_Adults, v_Children, FALSE);
        END IF;
        IF v_Amount <= 0 THEN
            CALL sp_Fail('A room charge must be greater than 0.');
        END IF;
        SELECT MIN(TransactionID) INTO v_Existing FROM FOLIO_TRANSACTION
        WHERE ReservationID = v_ResID AND RoomLineNo = p_RoomLineNo AND TransactionType = 'ROOM_CHARGE'
          AND ServiceDate = p_ServiceDate AND Status <> 'VOIDED';
        IF v_Existing IS NOT NULL THEN
            CALL sp_Fail(CONCAT('Room ', p_RoomLineNo, ' of booking ', v_ResCode, ' is already charged for the night of ',
                                p_ServiceDate, ' (transaction ', v_Existing, ').'));
        END IF;

    ELSEIF v_Type = 'ITEM_CHARGE' THEN
        IF p_ItemID IS NULL THEN
            CALL sp_Fail('Choose the item or service being charged.');
        END IF;
        SELECT COUNT(*) INTO v_ItemCount FROM PRODUCT_SERVICE WHERE OfferingID = p_ItemID;
        IF v_ItemCount = 0 THEN
            CALL sp_Fail(CONCAT('Item ', p_ItemID, ' does not exist.'));
        END IF;
        IF p_Quantity IS NULL OR p_Quantity <= 0 THEN
            CALL sp_Fail('Quantity must be a whole number greater than 0.');
        END IF;
        IF p_Quantity > 100 THEN
            CALL sp_Fail('Quantity above 100 looks like a typing error; post it in smaller lines if it is real.');
        END IF;
        IF v_Amount IS NOT NULL THEN
            CALL sp_Fail('Leave the amount empty: an item charge is quantity x the item''s current price.');
        END IF;

    ELSEIF v_Type = 'TAX' THEN
        IF p_TaxID IS NULL OR p_ParentTransactionID IS NULL THEN
            CALL sp_Fail('A tax line needs the tax and the charge it applies to.');
        END IF;
        IF v_Amount IS NOT NULL THEN
            CALL sp_Fail('Leave the amount empty: a tax line is computed from its charge.');
        END IF;

    ELSEIF v_Type IN ('PAYMENT', 'REFUND') THEN
        IF v_Amount IS NULL OR v_Amount <= 0 THEN
            CALL sp_Fail(CONCAT('A ', v_Type, ' needs an amount greater than 0.'));
        END IF;
        IF v_Method IS NULL OR v_Method NOT IN ('CASH', 'CARD', 'BANK_TRANSFER', 'E_WALLET', 'OTA_VIRTUAL_CARD') THEN
            CALL sp_Fail('Payment method must be CASH, CARD, BANK_TRANSFER, E_WALLET or OTA_VIRTUAL_CARD.');
        END IF;
        IF v_Method <> 'CASH' AND (p_ExternalPaymentRef IS NULL OR TRIM(p_ExternalPaymentRef) = '') THEN
            CALL sp_Fail(CONCAT('A ', v_Method, ' ', LOWER(v_Type), ' needs the terminal, bank or wallet reference.'));
        END IF;
        IF v_Type = 'REFUND' AND p_ParentTransactionID IS NULL THEN
            CALL sp_Fail('A refund must name the payment it returns.');
        END IF;
        IF v_Type = 'PAYMENT' AND p_ParentTransactionID IS NOT NULL THEN
            CALL sp_Fail('A payment does not point at another transaction.');
        END IF;

    ELSEIF v_Type = 'ADJUSTMENT' THEN
        IF p_ParentTransactionID IS NULL THEN
            CALL sp_Fail('An adjustment must name the charge it corrects.');
        END IF;
        IF p_AdjustmentReason IS NULL OR CHAR_LENGTH(TRIM(p_AdjustmentReason)) < 5 THEN
            CALL sp_Fail('An adjustment needs a reason of at least 5 characters (it is audited).');
        END IF;
        IF v_Amount IS NULL OR v_Amount = 0 THEN
            CALL sp_Fail('An adjustment needs a non-zero amount: negative for a discount, positive for an extra.');
        END IF;
    END IF;

    -- ---- post it (the triggers add the property, reservation, derived amounts and cross-row checks)
    START TRANSACTION;
    INSERT INTO FOLIO_TRANSACTION (FolioID, TransactionType, ServiceDate, PostedAt, Amount, Status,
                                   Description, LateEntryReason, PostedByAccountID, ParentTransactionID,
                                   RoomLineNo, SegmentNo, ItemID, Quantity, TaxID,
                                   PaymentMethod, ExternalPaymentRef, AdjustmentReason)
    VALUES (p_FolioID, v_Type, p_ServiceDate, NOW(), v_Amount, 'POSTED',
            NULLIF(TRIM(p_Description), ''), NULLIF(TRIM(p_LateEntryReason), ''), p_PostedByAccountID,
            CASE WHEN v_Type IN ('TAX', 'REFUND', 'ADJUSTMENT') THEN p_ParentTransactionID END,
            CASE WHEN v_Type = 'ROOM_CHARGE' THEN p_RoomLineNo END,
            CASE WHEN v_Type = 'ROOM_CHARGE' THEN p_SegmentNo END,
            CASE WHEN v_Type = 'ITEM_CHARGE' THEN p_ItemID END,
            CASE WHEN v_Type = 'ITEM_CHARGE' THEN p_Quantity END,
            CASE WHEN v_Type = 'TAX' THEN p_TaxID END,
            CASE WHEN v_Type IN ('PAYMENT', 'REFUND') THEN v_Method END,
            CASE WHEN v_Type IN ('PAYMENT', 'REFUND') THEN NULLIF(TRIM(p_ExternalPaymentRef), '') END,
            CASE WHEN v_Type = 'ADJUSTMENT' THEN TRIM(p_AdjustmentReason) END);
    SET v_NewID = LAST_INSERT_ID();

    -- taxes that apply to this charge (exclusive taxes only; inclusive ones are already in the price)
    SELECT Amount INTO v_PostedAmount FROM FOLIO_TRANSACTION WHERE TransactionID = v_NewID;
    IF v_Type IN ('ROOM_CHARGE', 'ITEM_CHARGE') AND v_PostedAmount > 0 THEN
        INSERT INTO FOLIO_TRANSACTION (FolioID, TransactionType, ParentTransactionID, TaxID, PostedAt,
                                       Description, LateEntryReason, PostedByAccountID)
        SELECT p_FolioID, 'TAX', v_NewID, t.TaxID, NOW(),
               CONCAT(t.TaxName, ' ', TRIM(TRAILING '.' FROM TRIM(TRAILING '0' FROM t.Rate)), '%'),
               NULLIF(TRIM(p_LateEntryReason), ''), p_PostedByAccountID
        FROM TAX_FEE t
        WHERE t.PropertyID = v_PropertyID AND t.IsInclusive = FALSE
          AND t.ValidFrom <= p_ServiceDate AND (t.ValidTo IS NULL OR t.ValidTo >= p_ServiceDate)
          AND (t.AppliesTo = 'ALL'
               OR (t.AppliesTo = 'ACCOMMODATION' AND v_Type = 'ROOM_CHARGE')
               OR (t.AppliesTo = 'ITEMS' AND v_Type = 'ITEM_CHARGE'))
        ORDER BY t.TaxID DESC;
    END IF;
    COMMIT;
    SET p_NewTransactionID = v_NewID;
END //

-- -------------------------------------------------------------------------------------
-- UPDATE: change a line that is still open to change. Empty (NULL) parameters keep the current value.
--   p_ServiceDate   only for a PENDING line (moving a planned charge to another date)
--   p_Quantity      ITEM_CHARGE only; the amount and the tax lines follow automatically
--   p_Amount        ROOM_CHARGE, PAYMENT, REFUND, ADJUSTMENT (never for ITEM_CHARGE or TAX: computed)
--   p_Description   any line
--   p_NewStatus     'POSTED' posts a PENDING line once its date is reached;
--                   'VOIDED' voids the line (and its tax lines). Voiding needs FOLIO_VOID; every other
--                   change needs FOLIO_POST.
-- -------------------------------------------------------------------------------------
CREATE PROCEDURE sp_UpdateFolioTransaction(
    IN p_TransactionID    INT,
    IN p_ServiceDate      DATE,
    IN p_Quantity         INT,
    IN p_Amount           DECIMAL(14,2),
    IN p_Description      VARCHAR(255),
    IN p_NewStatus        VARCHAR(8),
    IN p_ActingAccountID  INT)
BEGIN
    DECLARE v_Type VARCHAR(12);
    DECLARE v_Status VARCHAR(8);
    DECLARE v_PropertyID INT;
    DECLARE v_PropertyName VARCHAR(120);
    DECLARE v_NewStatus VARCHAR(8) DEFAULT UPPER(TRIM(p_NewStatus));
    DECLARE v_AcctStatus VARCHAR(10);
    DECLARE v_AcctEmail VARCHAR(120);
    DECLARE v_Privilege VARCHAR(30);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF p_TransactionID IS NULL THEN
        CALL sp_Fail('Choose the transaction to change.');
    END IF;
    SELECT t.TransactionType, t.Status, t.PropertyID, p.PropertyName INTO v_Type, v_Status, v_PropertyID, v_PropertyName
    FROM FOLIO_TRANSACTION t JOIN PROPERTY p ON p.PropertyID = t.PropertyID
    WHERE t.TransactionID = p_TransactionID;
    IF v_Type IS NULL THEN
        CALL sp_Fail(CONCAT('Transaction ', p_TransactionID, ' does not exist.'));
    END IF;
    IF v_Status = 'VOIDED' THEN
        CALL sp_Fail(CONCAT('Transaction ', p_TransactionID, ' is already VOIDED; it can no longer be changed.'));
    END IF;
    IF p_ServiceDate IS NULL AND p_Quantity IS NULL AND p_Amount IS NULL AND p_Description IS NULL AND v_NewStatus IS NULL THEN
        CALL sp_Fail('Nothing to change: give a new date, quantity, amount, description or status.');
    END IF;

    -- ---- permission: voiding is a supervisor privilege
    SET v_Privilege = IF(v_NewStatus = 'VOIDED', 'FOLIO_VOID', 'FOLIO_POST');
    SELECT AccountStatus, LoginEmail INTO v_AcctStatus, v_AcctEmail FROM USER_ACCOUNT WHERE AccountID = p_ActingAccountID;
    IF v_AcctStatus IS NULL THEN
        CALL sp_Fail('The acting user account does not exist.');
    END IF;
    IF NOT fn_HasPrivilege(p_ActingAccountID, v_PropertyID, v_Privilege, NOW()) THEN
        CALL sp_Fail(CONCAT(v_AcctEmail, ' has no ', v_Privilege, ' privilege at ', v_PropertyName, '.'));
    END IF;

    -- ---- which fields this type allows
    IF v_NewStatus IS NOT NULL AND v_NewStatus NOT IN ('POSTED', 'VOIDED') THEN
        CALL sp_Fail('The status can only be changed to POSTED or VOIDED.');
    END IF;
    IF v_NewStatus = 'POSTED' AND v_Status <> 'PENDING' THEN
        CALL sp_Fail(CONCAT('Transaction ', p_TransactionID, ' is already ', v_Status, '.'));
    END IF;
    IF v_NewStatus = 'VOIDED' AND (p_ServiceDate IS NOT NULL OR p_Quantity IS NOT NULL OR p_Amount IS NOT NULL) THEN
        CALL sp_Fail('Void a line on its own; do not change its date, quantity or amount at the same time.');
    END IF;
    IF p_ServiceDate IS NOT NULL AND v_Status <> 'PENDING' THEN
        CALL sp_Fail('Only a PENDING line can move to another date; void a posted line and post it again.');
    END IF;
    IF p_Quantity IS NOT NULL AND v_Type <> 'ITEM_CHARGE' THEN
        CALL sp_Fail('Quantity can only be changed on an item charge.');
    END IF;
    IF p_Quantity IS NOT NULL AND (p_Quantity <= 0 OR p_Quantity > 100) THEN
        CALL sp_Fail('Quantity must be between 1 and 100.');
    END IF;
    IF p_Amount IS NOT NULL AND v_Type IN ('ITEM_CHARGE', 'TAX') THEN
        CALL sp_Fail(IF(v_Type = 'TAX', 'The amount of a tax line is computed from its charge; change the charge instead.',
                        'The amount of an item charge is quantity x unit price; change the quantity instead.'));
    END IF;
    IF p_Amount IS NOT NULL AND p_Amount <> ROUND(p_Amount, 0) THEN
        CALL sp_Fail('Amounts are in VND and must be whole numbers.');
    END IF;
    IF p_Amount IS NOT NULL AND v_Type <> 'ADJUSTMENT' AND p_Amount <= 0 THEN
        CALL sp_Fail(CONCAT('The amount of a ', v_Type, ' must be greater than 0.'));
    END IF;
    IF p_Amount IS NOT NULL AND v_Type = 'ADJUSTMENT' AND p_Amount = 0 THEN
        CALL sp_Fail('An adjustment cannot be 0; void it instead.');
    END IF;

    START TRANSACTION;
    IF v_NewStatus = 'VOIDED' THEN
        -- its tax lines go first, otherwise the trigger refuses to void a charge with live tax lines
        UPDATE FOLIO_TRANSACTION
        SET Status = 'VOIDED', VoidedAt = NOW(), VoidedByAccountID = p_ActingAccountID
        WHERE ParentTransactionID = p_TransactionID AND TransactionType = 'TAX' AND Status <> 'VOIDED';
        UPDATE FOLIO_TRANSACTION
        SET Status = 'VOIDED', VoidedAt = NOW(), VoidedByAccountID = p_ActingAccountID,
            Description = COALESCE(NULLIF(TRIM(p_Description), ''), Description)
        WHERE TransactionID = p_TransactionID;
    ELSE
        UPDATE FOLIO_TRANSACTION
        SET ServiceDate = COALESCE(p_ServiceDate, ServiceDate),
            Quantity    = COALESCE(p_Quantity, Quantity),
            Amount      = COALESCE(p_Amount, Amount),
            Description = COALESCE(NULLIF(TRIM(p_Description), ''), Description),
            Status      = COALESCE(v_NewStatus, Status)
        WHERE TransactionID = p_TransactionID;
        -- tax lines follow their charge: same date and status, amount recomputed by trg_tx_bu_derive
        UPDATE FOLIO_TRANSACTION
        SET ServiceDate = COALESCE(p_ServiceDate, ServiceDate),
            Status      = COALESCE(v_NewStatus, Status),
            Amount      = Amount
        WHERE ParentTransactionID = p_TransactionID AND TransactionType = 'TAX' AND Status <> 'VOIDED';
    END IF;
    COMMIT;
END //

-- -------------------------------------------------------------------------------------
-- DELETE: remove a line from a folio.
--
-- When deletion is ALLOWED: the line is PENDING, i.e. a planned charge dated after the business date
--   (a future room night, a pre-booked airport transfer) that has never been on the guest's statement,
--   is not on an invoice, belongs to an OPEN folio and is not the entry charge of a facility visit.
--   Its PENDING tax lines are removed with it.
-- When deletion is REFUSED, and why:
--   POSTED  - it is part of the accounting record: the guest has seen it, Night Audit reports and
--             tax returns have counted it. A mistake is corrected by voiding it (same business day)
--             or by an adjustment, so the history stays complete and auditable.
--   VOIDED  - the voided line IS the audit trail of the correction; deleting it would hide it.
--   on an invoice, on a closed folio, or with adjustments pointing at it - deleting would change a
--             document already issued or leave other lines pointing at nothing.
-- Purpose: when a guest shortens a stay or cancels a planned extra, the planned lines disappear
-- without leaving fake revenue or voids in the reports.
-- -------------------------------------------------------------------------------------
CREATE PROCEDURE sp_DeleteFolioTransaction(
    IN p_TransactionID   INT,
    IN p_ActingAccountID INT)
BEGIN
    DECLARE v_Type VARCHAR(12);
    DECLARE v_Status VARCHAR(8);
    DECLARE v_PropertyID INT;
    DECLARE v_PropertyName VARCHAR(120);
    DECLARE v_AcctStatus VARCHAR(10);
    DECLARE v_AcctEmail VARCHAR(120);
    DECLARE v_Others INT;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF p_TransactionID IS NULL THEN
        CALL sp_Fail('Choose the transaction to delete.');
    END IF;
    SELECT t.TransactionType, t.Status, t.PropertyID, p.PropertyName INTO v_Type, v_Status, v_PropertyID, v_PropertyName
    FROM FOLIO_TRANSACTION t JOIN PROPERTY p ON p.PropertyID = t.PropertyID
    WHERE t.TransactionID = p_TransactionID;
    IF v_Type IS NULL THEN
        CALL sp_Fail(CONCAT('Transaction ', p_TransactionID, ' does not exist.'));
    END IF;
    SELECT AccountStatus, LoginEmail INTO v_AcctStatus, v_AcctEmail FROM USER_ACCOUNT WHERE AccountID = p_ActingAccountID;
    IF v_AcctStatus IS NULL THEN
        CALL sp_Fail('The acting user account does not exist.');
    END IF;
    IF NOT fn_HasPrivilege(p_ActingAccountID, v_PropertyID, 'FOLIO_POST', NOW()) THEN
        CALL sp_Fail(CONCAT(v_AcctEmail, ' has no FOLIO_POST privilege at ', v_PropertyName, '.'));
    END IF;
    IF v_Status = 'POSTED' THEN
        CALL sp_Fail(CONCAT('Transaction ', p_TransactionID, ' is POSTED: posted lines are never deleted. Void it or post an adjustment.'));
    END IF;
    IF v_Status = 'VOIDED' THEN
        CALL sp_Fail(CONCAT('Transaction ', p_TransactionID, ' is VOIDED: it is the audit trail of a correction and stays.'));
    END IF;
    IF v_Type = 'TAX' THEN
        CALL sp_Fail('A tax line is deleted together with its charge; delete the charge instead.');
    END IF;
    SELECT COUNT(*) INTO v_Others FROM FOLIO_TRANSACTION
    WHERE ParentTransactionID = p_TransactionID AND TransactionType <> 'TAX';
    IF v_Others > 0 THEN
        CALL sp_Fail(CONCAT('Transaction ', p_TransactionID, ' has adjustments pointing at it; remove those first.'));
    END IF;

    START TRANSACTION;
    DELETE FROM FOLIO_TRANSACTION WHERE ParentTransactionID = p_TransactionID AND TransactionType = 'TAX';
    DELETE FROM FOLIO_TRANSACTION WHERE TransactionID = p_TransactionID;
    COMMIT;
END //

DELIMITER ;
