-- =====================================================================================
-- Helpers used by the triggers, procedures and functions
-- =====================================================================================
USE hotel_pms;

DROP PROCEDURE IF EXISTS sp_Fail;
DROP FUNCTION IF EXISTS fn_HasPrivilege;
DROP PROCEDURE IF EXISTS sp_RecalcFolioBalance;

DELIMITER //

-- Raises a business error with a specific message. MySQL limits MESSAGE_TEXT to 128 characters.
CREATE PROCEDURE sp_Fail(IN p_Message VARCHAR(500))
BEGIN
    DECLARE v_Text VARCHAR(128) DEFAULT LEFT(p_Message, 128);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_Text;
END //

-- B1: may this account use privilege p_Code at this property at time p_At?
-- True when the account is ACTIVE and either owns the property's organization or holds a grant that is
-- valid at p_At, covers the whole organization or this property, and whose role includes the privilege.
CREATE FUNCTION fn_HasPrivilege(p_AccountID INT, p_PropertyID INT, p_Code VARCHAR(30), p_At DATETIME)
RETURNS BOOLEAN
READS SQL DATA
BEGIN
    DECLARE v_Ok BOOLEAN DEFAULT FALSE;
    SELECT EXISTS (
        SELECT 1
        FROM USER_ACCOUNT a
        JOIN PROPERTY p      ON p.PropertyID = p_PropertyID
        JOIN ORGANIZATION o  ON o.OrgID = p.OrgID
        WHERE a.AccountID = p_AccountID
          AND a.AccountStatus = 'ACTIVE'
          AND ( o.OwnerAccountID = a.AccountID
             OR EXISTS (SELECT 1
                        FROM ACCESS_GRANT g
                        JOIN ROLE_PRIVILEGE rp ON rp.RoleID = g.RoleID
                        JOIN PRIVILEGE pr      ON pr.PrivilegeID = rp.PrivilegeID
                        WHERE g.AccountID = a.AccountID
                          AND g.OrgID = p.OrgID
                          AND (g.PropertyID IS NULL OR g.PropertyID = p.PropertyID)
                          AND g.ValidFrom <= p_At
                          AND (g.ValidTo IS NULL OR g.ValidTo > p_At)
                          AND pr.PrivilegeCode = p_Code))
    ) INTO v_Ok;
    RETURN v_Ok;
END //

-- 2.2.2 step 2: FOLIO.Balance = live charges + tax lines + refunds + signed adjustments - payments.
-- Called by the FOLIO_TRANSACTION triggers after every insert, update and delete.
CREATE PROCEDURE sp_RecalcFolioBalance(IN p_FolioID INT)
BEGIN
    UPDATE FOLIO f
    SET f.Balance = (
        SELECT COALESCE(SUM(CASE WHEN t.TransactionType = 'PAYMENT' THEN -t.Amount ELSE t.Amount END), 0)
        FROM FOLIO_TRANSACTION t
        WHERE t.FolioID = p_FolioID
          AND t.Status <> 'VOIDED')
    WHERE f.FolioID = p_FolioID;
END //

DELIMITER ;
