-- =====================================================================================
-- Part 2.3 — Two query-only procedures whose input parameters drive the WHERE / HAVING clauses.
-- Both read FOLIO_TRANSACTION, the table of part 2.1.
--   sp_SearchFolioTransactions   multi-table search with WHERE and ORDER BY (the app's list screen)
--   sp_RevenueReport             aggregate with JOIN, WHERE, GROUP BY, HAVING and ORDER BY
-- =====================================================================================
USE hotel_pms;

DROP PROCEDURE IF EXISTS sp_SearchFolioTransactions;
DROP PROCEDURE IF EXISTS sp_RevenueReport;

DELIMITER //

-- -------------------------------------------------------------------------------------
-- Query 1: the transactions of one property, with the folio, booking, guest, item or tax and the
-- invoice they belong to. Every filter is optional except the property:
--   p_FromDate / p_ToDate   service-date range (inclusive)
--   p_TransactionType       one type, or NULL for all
--   p_Status                PENDING | POSTED | VOIDED, or NULL for all
--   p_Keyword               matched against folio name, confirmation code, guest name, item name,
--                           description and external payment reference
-- Ordered newest first (service date, then transaction number).
-- -------------------------------------------------------------------------------------
CREATE PROCEDURE sp_SearchFolioTransactions(
    IN p_PropertyID      INT,
    IN p_FromDate        DATE,
    IN p_ToDate          DATE,
    IN p_TransactionType VARCHAR(12),
    IN p_Status          VARCHAR(8),
    IN p_Keyword         VARCHAR(100))
BEGIN
    DECLARE v_Count INT;
    DECLARE v_Kw VARCHAR(102) DEFAULT CONCAT('%', TRIM(COALESCE(p_Keyword, '')), '%');

    IF p_PropertyID IS NULL THEN
        CALL sp_Fail('Choose a property.');
    END IF;
    SELECT COUNT(*) INTO v_Count FROM PROPERTY WHERE PropertyID = p_PropertyID;
    IF v_Count = 0 THEN
        CALL sp_Fail(CONCAT('Property ', p_PropertyID, ' does not exist.'));
    END IF;
    IF p_FromDate IS NOT NULL AND p_ToDate IS NOT NULL AND p_ToDate < p_FromDate THEN
        CALL sp_Fail('The "to" date is before the "from" date.');
    END IF;
    IF p_TransactionType IS NOT NULL AND p_TransactionType NOT IN ('ROOM_CHARGE', 'ITEM_CHARGE', 'TAX', 'PAYMENT', 'REFUND', 'ADJUSTMENT') THEN
        CALL sp_Fail(CONCAT('Unknown transaction type "', p_TransactionType, '".'));
    END IF;
    IF p_Status IS NOT NULL AND p_Status NOT IN ('PENDING', 'POSTED', 'VOIDED') THEN
        CALL sp_Fail(CONCAT('Unknown status "', p_Status, '".'));
    END IF;

    SELECT t.TransactionID,
           t.ServiceDate,
           t.PostedAt,
           t.TransactionType,
           t.Status,
           t.Amount,
           CASE WHEN t.TransactionType = 'PAYMENT' THEN -t.Amount ELSE t.Amount END     AS SignedAmount,
           f.FolioID,
           f.FolioName,
           f.FolioKind,
           r.ConfirmationCode,
           CONCAT_WS(' ', g.FirstName, g.MiddleName, g.LastName)                         AS GuestName,
           COALESCE(o.OfferingName, tf.TaxName,
                    CASE WHEN t.TransactionType = 'ROOM_CHARGE'
                         THEN CONCAT('Room ', t.RoomLineNo, ', night of ', DATE_FORMAT(t.ServiceDate, '%d %b')) END,
                    t.PaymentMethod)                                                    AS ItemOrMethod,
           t.Quantity,
           t.UnitPrice,
           t.Description,
           t.ParentTransactionID,
           t.ExternalPaymentRef,
           i.DocNo                                                                      AS InvoiceNo,
           t.IsLateEntry,
           t.LateEntryReason,
           ua.LoginEmail                                                                AS PostedBy
    FROM FOLIO_TRANSACTION t
    JOIN FOLIO f             ON f.FolioID = t.FolioID
    JOIN USER_ACCOUNT ua     ON ua.AccountID = t.PostedByAccountID
    LEFT JOIN RESERVATION r  ON r.ReservationID = t.ReservationID
    LEFT JOIN PERSON g       ON g.PersonID = COALESCE(f.PayerPersonID, r.BookerPersonID)
    LEFT JOIN OFFERING o     ON o.OfferingID = t.ItemID
    LEFT JOIN TAX_FEE tf     ON tf.TaxID = t.TaxID
    LEFT JOIN INVOICE i      ON i.InvoiceID = t.InvoiceID
    WHERE t.PropertyID = p_PropertyID
      AND (p_FromDate IS NULL OR t.ServiceDate >= p_FromDate)
      AND (p_ToDate IS NULL OR t.ServiceDate <= p_ToDate)
      AND (p_TransactionType IS NULL OR t.TransactionType = p_TransactionType)
      AND (p_Status IS NULL OR t.Status = p_Status)
      AND (TRIM(COALESCE(p_Keyword, '')) = ''
           OR f.FolioName LIKE v_Kw
           OR r.ConfirmationCode LIKE v_Kw
           OR CONCAT_WS(' ', g.FirstName, g.MiddleName, g.LastName) LIKE v_Kw
           OR o.OfferingName LIKE v_Kw
           OR t.Description LIKE v_Kw
           OR t.ExternalPaymentRef LIKE v_Kw)
    ORDER BY t.ServiceDate DESC, t.TransactionID DESC;
END //

-- -------------------------------------------------------------------------------------
-- Query 2: revenue of an organization's properties by revenue group, for a date range.
--   A revenue group is 'Rooms' for room charges and the item's category (FOOD, BEVERAGE, SPA ...)
--   for item charges. Only POSTED charges count; adjustments count toward the group of the charge
--   they correct, so a goodwill discount lowers room revenue. Taxes and payments are not revenue.
--   p_MinRevenue (HAVING) hides groups below that net revenue, e.g. 1,000,000 VND.
-- Columns: property, group, number of lines, units sold, gross, adjustments, net, average line.
-- -------------------------------------------------------------------------------------
CREATE PROCEDURE sp_RevenueReport(
    IN p_OrgID      INT,
    IN p_FromDate   DATE,
    IN p_ToDate     DATE,
    IN p_MinRevenue DECIMAL(14,2))
BEGIN
    DECLARE v_Count INT;

    IF p_OrgID IS NULL OR p_FromDate IS NULL OR p_ToDate IS NULL THEN
        CALL sp_Fail('Organization, from date and to date are required.');
    END IF;
    SELECT COUNT(*) INTO v_Count FROM ORGANIZATION WHERE OrgID = p_OrgID;
    IF v_Count = 0 THEN
        CALL sp_Fail(CONCAT('Organization ', p_OrgID, ' does not exist.'));
    END IF;
    IF p_ToDate < p_FromDate THEN
        CALL sp_Fail('The "to" date is before the "from" date.');
    END IF;
    IF DATEDIFF(p_ToDate, p_FromDate) > 366 THEN
        CALL sp_Fail('The report covers at most one year.');
    END IF;
    IF p_MinRevenue < 0 THEN
        CALL sp_Fail('The minimum revenue cannot be negative.');
    END IF;

    SELECT p.PropertyName,
           CASE WHEN c.TransactionType = 'ROOM_CHARGE' THEN 'Rooms' ELSE ps.Category END    AS RevenueGroup,
           COUNT(*)                                                                         AS ChargeLines,
           SUM(COALESCE(c.Quantity, 1))                                                     AS UnitsSold,
           SUM(c.Amount)                                                                    AS GrossRevenue,
           SUM(COALESCE(a.AdjAmount, 0))                                                    AS Adjustments,
           SUM(c.Amount + COALESCE(a.AdjAmount, 0))                                         AS NetRevenue,
           ROUND(AVG(c.Amount), 0)                                                          AS AvgLine
    FROM FOLIO_TRANSACTION c
    JOIN PROPERTY p              ON p.PropertyID = c.PropertyID
    LEFT JOIN PRODUCT_SERVICE ps ON ps.OfferingID = c.ItemID
    LEFT JOIN (SELECT ParentTransactionID, SUM(Amount) AS AdjAmount        -- adjustments per corrected charge
               FROM FOLIO_TRANSACTION
               WHERE TransactionType = 'ADJUSTMENT' AND Status = 'POSTED'
               GROUP BY ParentTransactionID) a ON a.ParentTransactionID = c.TransactionID
    WHERE p.OrgID = p_OrgID
      AND c.TransactionType IN ('ROOM_CHARGE', 'ITEM_CHARGE')
      AND c.Status = 'POSTED'
      AND c.ServiceDate BETWEEN p_FromDate AND p_ToDate
    GROUP BY p.PropertyID, p.PropertyName, RevenueGroup
    HAVING NetRevenue >= COALESCE(p_MinRevenue, 0)
    ORDER BY NetRevenue DESC, p.PropertyName;
END //

DELIMITER ;
