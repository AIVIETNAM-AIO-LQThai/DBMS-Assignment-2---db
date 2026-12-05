-- =====================================================================================
-- Part 2.4 — Two functions with a cursor, IF/LOOP logic over stored data, a query that fetches
-- the data, and validated input parameters.
--   fn_QuoteStay      price of a stay for a rate plan and room type (what the booking screen and
--                     Night Audit charge), honouring derived plans and stay restrictions
--   fn_OccupancyRate  share of sellable unit-nights that are occupied at a property over a period
-- =====================================================================================
USE hotel_pms;

DROP FUNCTION IF EXISTS fn_QuoteStay;
DROP FUNCTION IF EXISTS fn_OccupancyRate;

DELIMITER //

-- -------------------------------------------------------------------------------------
-- fn_QuoteStay(plan, type, arrival, departure, adults, children, applyRules)
--   Walks the base plan's price intervals that overlap the stay (cursor), and inside each interval
--   loops night by night:
--     night price = NightlyRate + ExtraAdultRate for each adult above BaseOccupancy
--                               + ExtraChildRate for each child who does not fit in BaseOccupancy
--     a derived plan then applies its adjustment (PERCENT or AMOUNT) to every night
--   With applyRules = TRUE the stay must also pass the plan's restrictions: StopSell on any night,
--   Closed to Arrival on the arrival night, Closed to Departure on the departure day, MinLOS and
--   MaxLOS of the arrival night's interval. Night Audit passes FALSE: it prices nights already sold.
--   Returns the total in VND, rounded to whole dong.
-- -------------------------------------------------------------------------------------
CREATE FUNCTION fn_QuoteStay(p_RatePlanID INT, p_TypeID INT, p_Arrival DATE, p_Departure DATE,
                             p_Adults INT, p_Children INT, p_ApplyRules BOOLEAN)
RETURNS DECIMAL(14,2)
READS SQL DATA
BEGIN
    DECLARE v_PlanCode VARCHAR(20);
    DECLARE v_PlanProperty, v_TypeProperty INT;
    DECLARE v_PlanActive BOOLEAN;
    DECLARE v_BaseID INT;
    DECLARE v_AdjType VARCHAR(8);
    DECLARE v_AdjValue DECIMAL(14,2);
    DECLARE v_TypeCode VARCHAR(12);
    DECLARE v_BaseOcc, v_MaxA, v_MaxC, v_MaxO INT;
    DECLARE v_Nights INT;
    DECLARE v_Total DECIMAL(16,2) DEFAULT 0;
    DECLARE v_Covered INT DEFAULT 0;
    DECLARE v_ExtraAdults, v_ExtraChildren INT;
    DECLARE v_Night DATE;
    DECLARE v_Last DATE;
    DECLARE v_Price DECIMAL(16,2);
    DECLARE v_MinLOS, v_MaxLOS INT;
    DECLARE v_CTA, v_CTD, v_Stop BOOLEAN;
    -- cursor row
    DECLARE c_Start, c_End DATE;
    DECLARE c_Rate, c_ExtraAdult, c_ExtraChild DECIMAL(14,2);
    DECLARE v_Done BOOLEAN DEFAULT FALSE;

    DECLARE cur_Prices CURSOR FOR
        SELECT ri.StartDate, ri.EndDate, rp.NightlyRate, rp.ExtraAdultRate, rp.ExtraChildRate
        FROM RATE_INTERVAL ri
        JOIN RATE_PRICE rp ON rp.RatePlanID = ri.RatePlanID AND rp.StartDate = ri.StartDate
        WHERE ri.RatePlanID = v_BaseID AND rp.TypeID = p_TypeID
          AND ri.StartDate < p_Departure AND ri.EndDate >= p_Arrival
        ORDER BY ri.StartDate;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_Done = TRUE;

    -- ---- validate the parameters
    IF p_RatePlanID IS NULL OR p_TypeID IS NULL OR p_Arrival IS NULL OR p_Departure IS NULL
       OR p_Adults IS NULL OR p_Children IS NULL THEN
        CALL sp_Fail('Rate plan, room type, arrival, departure, adults and children are all required.');
    END IF;
    SELECT PlanCode, PropertyID, IsActive, COALESCE(BaseRatePlanID, RatePlanID), AdjustmentType, AdjustmentValue
    INTO v_PlanCode, v_PlanProperty, v_PlanActive, v_BaseID, v_AdjType, v_AdjValue
    FROM RATE_PLAN WHERE RatePlanID = p_RatePlanID;
    IF v_PlanCode IS NULL THEN
        CALL sp_Fail(CONCAT('Rate plan ', p_RatePlanID, ' does not exist.'));
    END IF;
    IF NOT v_PlanActive THEN
        CALL sp_Fail(CONCAT('Rate plan ', v_PlanCode, ' is inactive.'));
    END IF;
    SELECT TypeCode, PropertyID, BaseOccupancy, MaxAdults, MaxChildren, MaxOccupancy
    INTO v_TypeCode, v_TypeProperty, v_BaseOcc, v_MaxA, v_MaxC, v_MaxO
    FROM ACCOMMODATION_TYPE WHERE TypeID = p_TypeID;
    IF v_TypeCode IS NULL THEN
        CALL sp_Fail(CONCAT('Room type ', p_TypeID, ' does not exist.'));
    END IF;
    IF v_TypeProperty <> v_PlanProperty THEN
        CALL sp_Fail(CONCAT('Room type ', v_TypeCode, ' is not sold at the property of rate plan ', v_PlanCode, '.'));
    END IF;
    IF p_Departure <= p_Arrival THEN
        CALL sp_Fail('Departure must be at least one day after arrival.');
    END IF;
    SET v_Nights = DATEDIFF(p_Departure, p_Arrival);
    IF v_Nights > 60 THEN
        CALL sp_Fail('A quote covers at most 60 nights.');
    END IF;
    IF p_Adults < 1 OR p_Children < 0 THEN
        CALL sp_Fail('A stay needs at least 1 adult, and children cannot be negative.');
    END IF;
    IF p_Adults > v_MaxA OR p_Children > v_MaxC OR p_Adults + p_Children > v_MaxO THEN
        CALL sp_Fail(CONCAT('Type ', v_TypeCode, ' takes at most ', v_MaxA, ' adult(s), ', v_MaxC, ' child(ren) and ',
                            v_MaxO, ' guest(s) in total.'));
    END IF;

    -- ---- stay restrictions (the plan's own interval wins over its base plan's)
    IF p_ApplyRules THEN
        SET v_Done = FALSE;
        SELECT MinLOS, MaxLOS, ClosedToArrival INTO v_MinLOS, v_MaxLOS, v_CTA
        FROM RATE_INTERVAL
        WHERE RatePlanID IN (p_RatePlanID, v_BaseID) AND StartDate <= p_Arrival AND EndDate >= p_Arrival
        ORDER BY (RatePlanID = p_RatePlanID) DESC LIMIT 1;
        IF v_CTA THEN
            CALL sp_Fail(CONCAT('Plan ', v_PlanCode, ' is closed to arrivals on ', p_Arrival, '.'));
        END IF;
        IF v_MinLOS IS NOT NULL AND v_Nights < v_MinLOS THEN
            CALL sp_Fail(CONCAT('Plan ', v_PlanCode, ' needs at least ', v_MinLOS, ' nights for arrival on ', p_Arrival,
                                '; this stay has ', v_Nights, '.'));
        END IF;
        IF v_MaxLOS IS NOT NULL AND v_Nights > v_MaxLOS THEN
            CALL sp_Fail(CONCAT('Plan ', v_PlanCode, ' allows at most ', v_MaxLOS, ' nights for arrival on ', p_Arrival, '.'));
        END IF;
        SELECT ClosedToDeparture INTO v_CTD
        FROM RATE_INTERVAL
        WHERE RatePlanID IN (p_RatePlanID, v_BaseID) AND StartDate <= p_Departure AND EndDate >= p_Departure
        ORDER BY (RatePlanID = p_RatePlanID) DESC LIMIT 1;
        IF v_CTD THEN
            CALL sp_Fail(CONCAT('Plan ', v_PlanCode, ' is closed to departures on ', p_Departure, '.'));
        END IF;
        SET v_Done = FALSE;
    END IF;

    -- ---- price every night (cursor over the base plan's intervals, loop over the nights inside each)
    SET v_ExtraAdults = GREATEST(0, p_Adults - v_BaseOcc);
    SET v_ExtraChildren = GREATEST(0, p_Children - GREATEST(0, v_BaseOcc - p_Adults));

    SET v_Done = FALSE;      -- earlier SELECT ... INTO lookups that found nothing may have set it
    OPEN cur_Prices;
    interval_loop: LOOP
        FETCH cur_Prices INTO c_Start, c_End, c_Rate, c_ExtraAdult, c_ExtraChild;
        IF v_Done THEN
            LEAVE interval_loop;
        END IF;
        SET v_Night = GREATEST(c_Start, p_Arrival);
        SET v_Last = LEAST(c_End, DATE_SUB(p_Departure, INTERVAL 1 DAY));
        WHILE v_Night <= v_Last DO
            IF p_ApplyRules THEN
                SET v_Stop = FALSE;
                SELECT StopSell INTO v_Stop
                FROM RATE_INTERVAL
                WHERE RatePlanID IN (p_RatePlanID, v_BaseID) AND StartDate <= v_Night AND EndDate >= v_Night
                ORDER BY (RatePlanID = p_RatePlanID) DESC LIMIT 1;
                SET v_Done = FALSE;          -- a SELECT ... INTO that finds nothing must not end the cursor loop
                IF v_Stop THEN
                    CALL sp_Fail(CONCAT('Plan ', v_PlanCode, ' is not for sale on the night of ', v_Night, '.'));
                END IF;
            END IF;
            SET v_Price = c_Rate + v_ExtraAdults * c_ExtraAdult + v_ExtraChildren * c_ExtraChild;
            IF v_AdjType = 'PERCENT' THEN
                SET v_Price = v_Price * (1 + v_AdjValue / 100);
            ELSEIF v_AdjType = 'AMOUNT' THEN
                SET v_Price = v_Price + v_AdjValue;
            END IF;
            SET v_Total = v_Total + ROUND(v_Price, 0);
            SET v_Covered = v_Covered + 1;
            SET v_Night = DATE_ADD(v_Night, INTERVAL 1 DAY);
        END WHILE;
    END LOOP;
    CLOSE cur_Prices;

    IF v_Covered < v_Nights THEN
        CALL sp_Fail(CONCAT('Plan ', v_PlanCode, ' has no price for type ', v_TypeCode, ' on ', v_Nights - v_Covered,
                            ' of the ', v_Nights, ' nights.'));
    END IF;
    RETURN v_Total;
END //

-- -------------------------------------------------------------------------------------
-- fn_OccupancyRate(property, fromDate, toDate)  -> percentage with 2 decimals
--   For each active unit (cursor) it counts, over the nights [fromDate, toDate):
--     occupied nights  = nights covered by assignments of bookings that are not CANCELLED / NO_SHOW
--     blocked nights   = nights covered by the unit's blocks (not sellable)
--   occupancy = occupied / (units x nights - blocked) x 100
-- -------------------------------------------------------------------------------------
CREATE FUNCTION fn_OccupancyRate(p_PropertyID INT, p_FromDate DATE, p_ToDate DATE)
RETURNS DECIMAL(5,2)
READS SQL DATA
BEGIN
    DECLARE v_Exists INT;
    DECLARE v_Nights INT;
    DECLARE v_UnitID INT;
    DECLARE v_Occupied INT DEFAULT 0;
    DECLARE v_Blocked INT DEFAULT 0;
    DECLARE v_UnitOccupied INT;
    DECLARE v_UnitBlocked INT;
    DECLARE v_Units INT DEFAULT 0;
    DECLARE v_Sellable INT;
    DECLARE v_Done BOOLEAN DEFAULT FALSE;

    DECLARE cur_Units CURSOR FOR
        SELECT UnitID FROM ACCOMMODATION_UNIT WHERE PropertyID = p_PropertyID AND IsActive ORDER BY UnitID;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_Done = TRUE;

    IF p_PropertyID IS NULL OR p_FromDate IS NULL OR p_ToDate IS NULL THEN
        CALL sp_Fail('Property, start date and end date are all required.');
    END IF;
    SELECT COUNT(*) INTO v_Exists FROM PROPERTY WHERE PropertyID = p_PropertyID;
    IF v_Exists = 0 THEN
        CALL sp_Fail(CONCAT('Property ', p_PropertyID, ' does not exist.'));
    END IF;
    IF p_ToDate <= p_FromDate THEN
        CALL sp_Fail('The end date must be after the start date (the end date itself is not counted).');
    END IF;
    SET v_Nights = DATEDIFF(p_ToDate, p_FromDate);
    IF v_Nights > 366 THEN
        CALL sp_Fail('Occupancy is calculated for at most 366 nights at a time.');
    END IF;

    OPEN cur_Units;
    unit_loop: LOOP
        FETCH cur_Units INTO v_UnitID;
        IF v_Done THEN
            LEAVE unit_loop;
        END IF;
        SET v_Units = v_Units + 1;

        SELECT COALESCE(SUM(GREATEST(0, DATEDIFF(LEAST(a.ToDate, p_ToDate), GREATEST(a.FromDate, p_FromDate)))), 0)
        INTO v_UnitOccupied
        FROM ROOM_ASSIGNMENT a JOIN RESERVATION r ON r.ReservationID = a.ReservationID
        WHERE a.UnitID = v_UnitID AND r.Status NOT IN ('CANCELLED', 'NO_SHOW')
          AND a.FromDate < p_ToDate AND a.ToDate > p_FromDate;

        SELECT COALESCE(SUM(GREATEST(0, DATEDIFF(LEAST(b.EndDate, p_ToDate), GREATEST(b.StartDate, p_FromDate)))), 0)
        INTO v_UnitBlocked
        FROM UNIT_BLOCK b
        WHERE b.UnitID = v_UnitID AND b.StartDate < p_ToDate AND b.EndDate > p_FromDate;

        IF v_UnitBlocked > 0 THEN
            SET v_Blocked = v_Blocked + v_UnitBlocked;
        END IF;
        SET v_Occupied = v_Occupied + v_UnitOccupied;
    END LOOP;
    CLOSE cur_Units;

    SET v_Sellable = v_Units * v_Nights - v_Blocked;
    IF v_Sellable <= 0 THEN
        RETURN 0;
    END IF;
    RETURN ROUND(100 * v_Occupied / v_Sellable, 2);
END //

DELIMITER ;
