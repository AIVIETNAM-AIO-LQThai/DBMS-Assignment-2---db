-- =====================================================================================
-- Assignment 2 · Part 1.1 — Multi-property hotel platform (Cloudbeds-style), MySQL 8.0
-- All 51 tables of the Assignment 1 design: keys, foreign keys, data constraints and the
-- semantic constraints that a CREATE TABLE statement can enforce (CHECK, UNIQUE, composite
-- foreign keys, generated columns). Rules that need other rows live in 02_triggers.sql.
--
-- Conventions
--   * Every date/time is stored in the property's own local time.
--   * Booleans are BOOLEAN (TINYINT(1)); money is DECIMAL(14,2) in the property currency (VND).
--   * Tenant key rule: a table that references two property-scoped rows carries PropertyID and
--     uses composite foreign keys (ID, PropertyID), so one row can never mix two hotels.
--   * A subclass table carries its superclass's kind column fixed by a CHECK and a composite
--     foreign key (ID, Kind), which makes the specialization disjoint without a trigger.
--   * MySQL forbids a CHECK on a column used by an ON DELETE CASCADE foreign key, so the
--     CASCADE policy (P2) is only used where the CHECKs do not touch the key column.
-- =====================================================================================

DROP DATABASE IF EXISTS hotel_pms;
CREATE DATABASE hotel_pms CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE hotel_pms;

-- -------------------------------------------------------------------------------------
-- A. Platform and tenancy (+ PERSON and USER_ACCOUNT, which ORGANIZATION points at)
-- -------------------------------------------------------------------------------------

CREATE TABLE SUBSCRIPTION_PLAN (
    PlanID          INT AUTO_INCREMENT PRIMARY KEY,
    PlanName        VARCHAR(60)   NOT NULL,
    MaxProperties   INT           NOT NULL,
    MaxUnits        INT           NOT NULL,
    MonthlyFee      DECIMAL(14,2) NOT NULL,
    CurrencyCode    CHAR(3)       NOT NULL DEFAULT 'USD',
    IsActive        BOOLEAN       NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_plan_name UNIQUE (PlanName),
    CONSTRAINT chk_plan_limits CHECK (MaxProperties >= 1 AND MaxUnits >= 1),
    CONSTRAINT chk_plan_fee CHECK (MonthlyFee >= 0),
    CONSTRAINT chk_plan_currency CHECK (REGEXP_LIKE(CurrencyCode, '^[A-Z]{3}$', 'c'))
);

CREATE TABLE PERSON (
    PersonID        INT AUTO_INCREMENT PRIMARY KEY,
    FirstName       VARCHAR(50)  NOT NULL,
    MiddleName      VARCHAR(50)  NULL,
    LastName        VARCHAR(50)  NOT NULL,
    DateOfBirth     DATE         NULL,
    Gender          VARCHAR(10)  NULL,
    NationalityCode CHAR(2)      NULL,
    Street          VARCHAR(120) NULL,
    Ward            VARCHAR(60)  NULL,
    City            VARCHAR(60)  NULL,
    Province        VARCHAR(60)  NULL,
    Country         VARCHAR(60)  NULL,
    PostalCode      VARCHAR(12)  NULL,
    CreatedAt       DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_person_gender CHECK (Gender IN ('MALE', 'FEMALE', 'OTHER')),
    CONSTRAINT chk_person_nationality CHECK (REGEXP_LIKE(NationalityCode, '^[A-Z]{2}$', 'c')),
    CONSTRAINT chk_person_dob CHECK (DateOfBirth >= '1900-01-01' AND DateOfBirth < DATE(CreatedAt))
);

-- Multivalued composite attribute Contacts (MV, C) of PERSON
CREATE TABLE PERSON_CONTACT (
    PersonID     INT          NOT NULL,
    ContactType  VARCHAR(10)  NOT NULL,
    ContactValue VARCHAR(120) NOT NULL,
    IsPrimary    BOOLEAN      NOT NULL DEFAULT FALSE,
    PRIMARY KEY (PersonID, ContactType, ContactValue),
    CONSTRAINT fk_contact_person FOREIGN KEY (PersonID) REFERENCES PERSON (PersonID) ON DELETE CASCADE,
    CONSTRAINT chk_contact_type CHECK (ContactType IN ('EMAIL', 'PHONE', 'ZALO')),
    -- D6: e-mails match an e-mail pattern; phone-like contacts hold digits with an optional leading +
    CONSTRAINT chk_contact_value CHECK (
        (ContactType = 'EMAIL' AND REGEXP_LIKE(ContactValue, '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$'))
     OR (ContactType IN ('PHONE', 'ZALO') AND REGEXP_LIKE(ContactValue, '^\\+?[0-9]{8,15}$')))
);

CREATE TABLE IDENTITY_DOCUMENT (
    PersonID       INT         NOT NULL,
    DocType        VARCHAR(20) NOT NULL,
    DocNumber      VARCHAR(30) NOT NULL,
    IssuingCountry CHAR(2)     NOT NULL,
    IssueDate      DATE        NULL,
    ExpiryDate     DATE        NULL,
    PRIMARY KEY (PersonID, DocType, DocNumber),
    CONSTRAINT fk_iddoc_person FOREIGN KEY (PersonID) REFERENCES PERSON (PersonID),
    CONSTRAINT chk_iddoc_type CHECK (DocType IN ('PASSPORT', 'NATIONAL_ID', 'DRIVER_LICENSE', 'VISA')),
    CONSTRAINT chk_iddoc_country CHECK (REGEXP_LIKE(IssuingCountry, '^[A-Z]{2}$', 'c')),
    CONSTRAINT chk_iddoc_dates CHECK (ExpiryDate IS NULL OR IssueDate IS NULL OR ExpiryDate > IssueDate)
);

-- USER_ACCOUNT with its disjoint, total subclasses PERSON_ACCOUNT and SERVICE_ACCOUNT folded in (X6)
CREATE TABLE USER_ACCOUNT (
    AccountID       INT AUTO_INCREMENT PRIMARY KEY,
    AccountKind     VARCHAR(10)  NOT NULL,
    PersonID        INT          NULL,                 -- HAS_LOGIN (PERSON_ACCOUNT only)
    LoginEmail      VARCHAR(120) NOT NULL,
    PasswordHash    VARCHAR(255) NOT NULL,             -- an API-key hash for service accounts
    AccountStatus   VARCHAR(10)  NOT NULL DEFAULT 'INVITED',
    MfaEnabled      BOOLEAN      NOT NULL DEFAULT FALSE,
    IsPlatformAdmin BOOLEAN      NOT NULL DEFAULT FALSE,
    CreatedAt       DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    LastLoginAt     DATETIME     NULL,
    AgentName       VARCHAR(80)  NULL,                 -- SERVICE_ACCOUNT attributes
    AgentType       VARCHAR(20)  NULL,
    Vendor          VARCHAR(80)  NULL,
    CONSTRAINT uq_account_email UNIQUE (LoginEmail),
    CONSTRAINT uq_account_person UNIQUE (PersonID),                  -- HAS_LOGIN is 1:1
    CONSTRAINT uq_account_kind UNIQUE (AccountID, AccountKind),      -- target of "must be a person account" FKs
    CONSTRAINT fk_account_person FOREIGN KEY (PersonID) REFERENCES PERSON (PersonID),
    CONSTRAINT chk_account_kind CHECK (AccountKind IN ('PERSON', 'SERVICE')),
    CONSTRAINT chk_account_status CHECK (AccountStatus IN ('INVITED', 'ACTIVE', 'LOCKED', 'DISABLED')),
    CONSTRAINT chk_account_email CHECK (REGEXP_LIKE(LoginEmail, '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$')),
    CONSTRAINT chk_account_agent_type CHECK (AgentType IN ('CHANNEL_MANAGER', 'BOOKING_ENGINE', 'AUTO_ASSIGN',
                                                           'NIGHT_AUDIT', 'AI_GUEST_AGENT', 'REVENUE_AI', 'POS')),
    -- X6: a PERSON account has a person and no agent data; a SERVICE account has agent data and no person
    CONSTRAINT chk_account_subclass CHECK (
        (AccountKind = 'PERSON'  AND PersonID IS NOT NULL AND AgentName IS NULL AND AgentType IS NULL AND Vendor IS NULL)
     OR (AccountKind = 'SERVICE' AND PersonID IS NULL AND AgentName IS NOT NULL AND AgentType IS NOT NULL
                                 AND IsPlatformAdmin = FALSE)),
    CONSTRAINT chk_account_login CHECK (LastLoginAt IS NULL OR LastLoginAt >= CreatedAt)
);

CREATE TABLE ORGANIZATION (
    OrgID            INT AUTO_INCREMENT PRIMARY KEY,
    OrgName          VARCHAR(120) NOT NULL,
    LegalName        VARCHAR(200) NOT NULL,
    TaxCode          VARCHAR(20)  NOT NULL,
    Email            VARCHAR(120) NOT NULL,
    Phone            VARCHAR(20)  NOT NULL,
    HO_Street        VARCHAR(120) NULL,
    HO_Ward          VARCHAR(60)  NULL,
    HO_City          VARCHAR(60)  NULL,
    HO_Province      VARCHAR(60)  NULL,
    HO_Country       VARCHAR(60)  NULL,
    HO_PostalCode    VARCHAR(12)  NULL,
    Status           VARCHAR(10)  NOT NULL DEFAULT 'ACTIVE',
    CreatedAt        DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    OwnerAccountID   INT          NOT NULL,                        -- OWNER_OF
    OwnerAccountKind VARCHAR(10)  NOT NULL DEFAULT 'PERSON',       -- pins the owner to a PERSON_ACCOUNT
    CONSTRAINT uq_org_taxcode UNIQUE (TaxCode),
    CONSTRAINT fk_org_owner FOREIGN KEY (OwnerAccountID, OwnerAccountKind) REFERENCES USER_ACCOUNT (AccountID, AccountKind),
    CONSTRAINT chk_org_owner_kind CHECK (OwnerAccountKind = 'PERSON'),
    CONSTRAINT chk_org_status CHECK (Status IN ('ACTIVE', 'SUSPENDED', 'CLOSED')),
    CONSTRAINT chk_org_taxcode CHECK (REGEXP_LIKE(TaxCode, '^[0-9]{10}(-[0-9]{3})?$')),   -- Vietnamese MST
    CONSTRAINT chk_org_email CHECK (REGEXP_LIKE(Email, '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$')),
    CONSTRAINT chk_org_phone CHECK (REGEXP_LIKE(Phone, '^\\+?[0-9]{8,15}$'))
);

CREATE TABLE SUBSCRIPTION (
    OrgID            INT           NOT NULL,
    StartDate        DATE          NOT NULL,
    EndDate          DATE          NULL,
    PlanID           INT           NOT NULL,              -- ON_PLAN
    BillingCycle     VARCHAR(10)   NOT NULL,
    AgreedMonthlyFee DECIMAL(14,2) NOT NULL,              -- snapshot of the price agreed
    Status           VARCHAR(10)   NOT NULL,
    PRIMARY KEY (OrgID, StartDate),
    CONSTRAINT fk_sub_org FOREIGN KEY (OrgID) REFERENCES ORGANIZATION (OrgID),
    CONSTRAINT fk_sub_plan FOREIGN KEY (PlanID) REFERENCES SUBSCRIPTION_PLAN (PlanID),
    CONSTRAINT chk_sub_cycle CHECK (BillingCycle IN ('MONTHLY', 'YEARLY')),
    CONSTRAINT chk_sub_status CHECK (Status IN ('TRIAL', 'ACTIVE', 'PAST_DUE', 'CANCELLED')),
    CONSTRAINT chk_sub_fee CHECK (AgreedMonthlyFee >= 0),
    CONSTRAINT chk_sub_dates CHECK (EndDate IS NULL OR EndDate > StartDate)
);

CREATE TABLE PROPERTY (
    PropertyID   INT AUTO_INCREMENT PRIMARY KEY,
    OrgID        INT          NOT NULL,                   -- OWNS_PROPERTY
    PropertyCode VARCHAR(20)  NOT NULL,
    PropertyName VARCHAR(120) NOT NULL,
    PropertyType VARCHAR(12)  NOT NULL,
    Description  TEXT         NULL,
    Street       VARCHAR(120) NOT NULL,
    Ward         VARCHAR(60)  NULL,
    City         VARCHAR(60)  NOT NULL,
    Province     VARCHAR(60)  NOT NULL,
    Country      VARCHAR(60)  NOT NULL DEFAULT 'Viet Nam',
    PostalCode   VARCHAR(12)  NULL,
    Email        VARCHAR(120) NOT NULL,
    Phone        VARCHAR(20)  NOT NULL,
    TimeZone     VARCHAR(40)  NOT NULL DEFAULT 'Asia/Ho_Chi_Minh',
    CurrencyCode CHAR(3)      NOT NULL DEFAULT 'VND',
    CheckInTime  TIME         NOT NULL DEFAULT '14:00:00',
    CheckOutTime TIME         NOT NULL DEFAULT '12:00:00',
    BusinessDate DATE         NOT NULL,                   -- the hotel day not yet closed by Night Audit
    Status       VARCHAR(10)  NOT NULL DEFAULT 'ACTIVE',
    CONSTRAINT uq_property_code UNIQUE (OrgID, PropertyCode),
    CONSTRAINT uq_property_org UNIQUE (PropertyID, OrgID),            -- tenant key target
    CONSTRAINT fk_property_org FOREIGN KEY (OrgID) REFERENCES ORGANIZATION (OrgID),
    CONSTRAINT chk_property_type CHECK (PropertyType IN ('HOTEL', 'HOSTEL', 'RESORT', 'APARTMENT', 'HOMESTAY', 'VILLA')),
    CONSTRAINT chk_property_status CHECK (Status IN ('ACTIVE', 'INACTIVE')),
    CONSTRAINT chk_property_currency CHECK (REGEXP_LIKE(CurrencyCode, '^[A-Z]{3}$', 'c')),
    CONSTRAINT chk_property_email CHECK (REGEXP_LIKE(Email, '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$')),
    CONSTRAINT chk_property_phone CHECK (REGEXP_LIKE(Phone, '^\\+?[0-9]{8,15}$')),
    CONSTRAINT chk_property_times CHECK (CheckOutTime < CheckInTime)
);

-- -------------------------------------------------------------------------------------
-- B. People, accounts and access
-- -------------------------------------------------------------------------------------

CREATE TABLE GUEST (                                     -- subclass of PERSON (overlapping)
    PersonID               INT         PRIMARY KEY,
    GuestNo                VARCHAR(20) NOT NULL,
    PreferredLanguage      VARCHAR(10) NULL,
    AccessibilityNeeds     VARCHAR(255) NULL,
    AccessibilityConsentAt DATETIME    NULL,
    MarketingConsent       BOOLEAN     NOT NULL DEFAULT FALSE,
    CONSTRAINT uq_guest_no UNIQUE (GuestNo),
    CONSTRAINT fk_guest_person FOREIGN KEY (PersonID) REFERENCES PERSON (PersonID),
    -- P4: health details are kept only with recorded consent
    CONSTRAINT chk_guest_consent CHECK (AccessibilityNeeds IS NULL OR AccessibilityConsentAt IS NOT NULL)
);

CREATE TABLE EMPLOYEE (                                  -- subclass of PERSON (overlapping)
    PersonID              INT         PRIMARY KEY,
    PersonalTaxCode       VARCHAR(20) NOT NULL,
    SocialInsuranceNo     VARCHAR(20) NULL,
    EmergencyName         VARCHAR(100) NULL,
    EmergencyRelationship VARCHAR(30) NULL,
    EmergencyPhone        VARCHAR(20) NULL,
    CONSTRAINT uq_employee_taxcode UNIQUE (PersonalTaxCode),
    CONSTRAINT uq_employee_si UNIQUE (SocialInsuranceNo),
    CONSTRAINT fk_employee_person FOREIGN KEY (PersonID) REFERENCES PERSON (PersonID),
    CONSTRAINT chk_employee_taxcode CHECK (REGEXP_LIKE(PersonalTaxCode, '^[0-9]{10,12}$')),
    CONSTRAINT chk_employee_phone CHECK (EmergencyPhone IS NULL OR REGEXP_LIKE(EmergencyPhone, '^\\+?[0-9]{8,15}$')),
    CONSTRAINT chk_employee_emergency CHECK ((EmergencyName IS NULL) = (EmergencyPhone IS NULL))
);

-- Associative entity for WORKS_FOR (EMPLOYEE M:N ORGANIZATION)
CREATE TABLE EMPLOYMENT (
    EmploymentID   INT AUTO_INCREMENT PRIMARY KEY,
    PersonID       INT         NOT NULL,
    OrgID          INT         NOT NULL,
    StaffNo        VARCHAR(20) NOT NULL,
    JobTitle       VARCHAR(80) NOT NULL,
    Department     VARCHAR(15) NOT NULL,
    EmploymentType VARCHAR(12) NOT NULL,
    StartDate      DATE        NOT NULL,
    EndDate        DATE        NULL,
    CONSTRAINT uq_employment_staffno UNIQUE (OrgID, StaffNo),
    CONSTRAINT uq_employment_org UNIQUE (EmploymentID, OrgID),        -- tenant key target
    CONSTRAINT fk_employment_employee FOREIGN KEY (PersonID) REFERENCES EMPLOYEE (PersonID),
    CONSTRAINT fk_employment_org FOREIGN KEY (OrgID) REFERENCES ORGANIZATION (OrgID),
    CONSTRAINT chk_employment_dept CHECK (Department IN ('FRONT_OFFICE', 'HOUSEKEEPING', 'F_AND_B', 'MAINTENANCE',
                                                         'SALES', 'ACCOUNTING', 'MANAGEMENT')),
    CONSTRAINT chk_employment_type CHECK (EmploymentType IN ('FULL_TIME', 'PART_TIME', 'SEASONAL', 'CONTRACTOR')),
    CONSTRAINT chk_employment_dates CHECK (EndDate IS NULL OR EndDate >= StartDate)
);

-- KNOWN_TO (GUEST M:N ORGANIZATION) with its attributes
CREATE TABLE GUEST_PROFILE (
    GuestPersonID  INT           NOT NULL,
    OrgID          INT           NOT NULL,
    GuestStatus    VARCHAR(12)   NOT NULL DEFAULT 'REGULAR',
    InternalNotes  VARCHAR(500)  NULL,
    MarketingOptIn BOOLEAN       NOT NULL DEFAULT FALSE,
    FirstStayDate  DATE          NULL,                     -- stored derived values, refreshed at check-out
    LastStayDate   DATE          NULL,
    TotalStays     INT           NOT NULL DEFAULT 0,
    TotalNights    INT           NOT NULL DEFAULT 0,
    TotalRevenue   DECIMAL(14,2) NOT NULL DEFAULT 0,
    PRIMARY KEY (GuestPersonID, OrgID),
    CONSTRAINT fk_gprofile_guest FOREIGN KEY (GuestPersonID) REFERENCES GUEST (PersonID),
    CONSTRAINT fk_gprofile_org FOREIGN KEY (OrgID) REFERENCES ORGANIZATION (OrgID),
    CONSTRAINT chk_gprofile_status CHECK (GuestStatus IN ('REGULAR', 'VIP', 'DISALLOWED')),
    CONSTRAINT chk_gprofile_totals CHECK (TotalStays >= 0 AND TotalNights >= TotalStays AND TotalRevenue >= 0),
    CONSTRAINT chk_gprofile_dates CHECK ((TotalStays = 0 AND FirstStayDate IS NULL AND LastStayDate IS NULL)
                                      OR (TotalStays > 0 AND LastStayDate >= FirstStayDate))
);

CREATE TABLE ROLE (
    RoleID      INT AUTO_INCREMENT PRIMARY KEY,
    OrgID       INT          NULL,                         -- DEFINES_ROLE; NULL = built-in role
    RoleName    VARCHAR(60)  NOT NULL,
    Description VARCHAR(255) NULL,
    GrantScope  VARCHAR(12)  NOT NULL,
    CONSTRAINT uq_role_name UNIQUE (OrgID, RoleName),
    CONSTRAINT fk_role_org FOREIGN KEY (OrgID) REFERENCES ORGANIZATION (OrgID),
    CONSTRAINT chk_role_scope CHECK (GrantScope IN ('ORGANIZATION', 'PROPERTY'))
);

CREATE TABLE PRIVILEGE (
    PrivilegeID   INT AUTO_INCREMENT PRIMARY KEY,
    PrivilegeCode VARCHAR(30)  NOT NULL,
    PrivilegeName VARCHAR(80)  NOT NULL,
    Module        VARCHAR(15)  NOT NULL,
    Description   VARCHAR(255) NULL,
    CONSTRAINT uq_privilege_code UNIQUE (PrivilegeCode),
    CONSTRAINT chk_privilege_code CHECK (REGEXP_LIKE(PrivilegeCode, '^[A-Z_]+$', 'c')),
    CONSTRAINT chk_privilege_module CHECK (Module IN ('RESERVATIONS', 'FRONT_DESK', 'BILLING', 'HOUSEKEEPING',
                                                      'RATES', 'GUESTS', 'STAFF', 'ADMIN'))
);

CREATE TABLE ROLE_PRIVILEGE (                            -- INCLUDES_PRIVILEGE (M:N)
    RoleID      INT NOT NULL,
    PrivilegeID INT NOT NULL,
    PRIMARY KEY (RoleID, PrivilegeID),
    CONSTRAINT fk_rp_role FOREIGN KEY (RoleID) REFERENCES ROLE (RoleID) ON DELETE CASCADE,
    CONSTRAINT fk_rp_privilege FOREIGN KEY (PrivilegeID) REFERENCES PRIVILEGE (PrivilegeID)
);

-- Ternary associative entity USER_ACCOUNT x ROLE x ORGANIZATION, optionally NARROWED_TO a property
CREATE TABLE ACCESS_GRANT (
    GrantID            INT AUTO_INCREMENT PRIMARY KEY,
    AccountID          INT      NOT NULL,
    RoleID             INT      NOT NULL,
    OrgID              INT      NOT NULL,
    PropertyID         INT      NULL,
    ValidFrom          DATETIME NOT NULL,
    ValidTo            DATETIME NULL,
    GrantedAt          DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    GrantedByAccountID INT      NULL,                      -- GRANTED_BY (NULL = created at sign-up)
    CONSTRAINT fk_grant_account FOREIGN KEY (AccountID) REFERENCES USER_ACCOUNT (AccountID),
    CONSTRAINT fk_grant_role FOREIGN KEY (RoleID) REFERENCES ROLE (RoleID),
    CONSTRAINT fk_grant_org FOREIGN KEY (OrgID) REFERENCES ORGANIZATION (OrgID),
    CONSTRAINT fk_grant_property FOREIGN KEY (PropertyID, OrgID) REFERENCES PROPERTY (PropertyID, OrgID),
    CONSTRAINT fk_grant_by FOREIGN KEY (GrantedByAccountID) REFERENCES USER_ACCOUNT (AccountID),
    CONSTRAINT chk_grant_dates CHECK (ValidTo IS NULL OR ValidTo > ValidFrom),
    CONSTRAINT chk_grant_self CHECK (GrantedByAccountID IS NULL OR GrantedByAccountID <> AccountID)
);

-- -------------------------------------------------------------------------------------
-- C. Inventory and offerings
-- -------------------------------------------------------------------------------------

CREATE TABLE ACCOMMODATION_TYPE (
    TypeID           INT AUTO_INCREMENT PRIMARY KEY,
    PropertyID       INT          NOT NULL,                -- OFFERS_TYPE
    TypeCode         VARCHAR(12)  NOT NULL,
    TypeName         VARCHAR(80)  NOT NULL,
    Description      VARCHAR(500) NULL,
    Category         VARCHAR(12)  NOT NULL,
    BedConfiguration VARCHAR(60)  NULL,
    SizeSqm          DECIMAL(6,1) NULL,
    BaseOccupancy    INT          NOT NULL,
    MaxAdults        INT          NOT NULL,
    MaxChildren      INT          NOT NULL DEFAULT 0,
    MaxOccupancy     INT          NOT NULL,
    CONSTRAINT uq_type_code UNIQUE (PropertyID, TypeCode),
    CONSTRAINT uq_type_property UNIQUE (TypeID, PropertyID),
    CONSTRAINT fk_type_property FOREIGN KEY (PropertyID) REFERENCES PROPERTY (PropertyID),
    CONSTRAINT chk_type_category CHECK (Category IN ('PRIVATE_ROOM', 'DORM_BED', 'SUITE', 'APARTMENT', 'VILLA')),
    CONSTRAINT chk_type_size CHECK (SizeSqm IS NULL OR SizeSqm > 0),
    -- D3
    CONSTRAINT chk_type_occupancy CHECK (MaxAdults >= 1 AND MaxChildren >= 0 AND BaseOccupancy >= 1
                                         AND BaseOccupancy <= MaxOccupancy AND MaxOccupancy <= MaxAdults + MaxChildren)
);

CREATE TABLE ACCOMMODATION_UNIT (
    UnitID                INT AUTO_INCREMENT PRIMARY KEY,
    PropertyID            INT         NOT NULL,
    TypeID                INT         NOT NULL,             -- OF_TYPE (same property)
    UnitNo                VARCHAR(10) NOT NULL,
    FloorNo               INT         NULL,
    Wing                  VARCHAR(30) NULL,
    HousekeepingCondition VARCHAR(10) NOT NULL DEFAULT 'CLEAN',
    IsActive              BOOLEAN     NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_unit_no UNIQUE (PropertyID, UnitNo),
    CONSTRAINT uq_unit_property UNIQUE (UnitID, PropertyID),
    CONSTRAINT fk_unit_type FOREIGN KEY (TypeID, PropertyID) REFERENCES ACCOMMODATION_TYPE (TypeID, PropertyID),
    CONSTRAINT chk_unit_condition CHECK (HousekeepingCondition IN ('CLEAN', 'DIRTY', 'INSPECTED')),
    CONSTRAINT chk_unit_floor CHECK (FloorNo IS NULL OR FloorNo BETWEEN -5 AND 200)
);

CREATE TABLE UNIT_BLOCK (                                -- weak, owner ACCOMMODATION_UNIT
    UnitID             INT          NOT NULL,
    StartDate          DATE         NOT NULL,
    EndDate            DATE         NOT NULL,             -- exclusive: the first night the unit is back
    BlockType          VARCHAR(15)  NOT NULL,
    Reason             VARCHAR(255) NOT NULL,
    CreatedAt          DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CreatedByAccountID INT          NOT NULL,             -- BLOCK_CREATED_BY
    PRIMARY KEY (UnitID, StartDate),
    CONSTRAINT fk_block_unit FOREIGN KEY (UnitID) REFERENCES ACCOMMODATION_UNIT (UnitID) ON DELETE CASCADE,
    CONSTRAINT fk_block_by FOREIGN KEY (CreatedByAccountID) REFERENCES USER_ACCOUNT (AccountID),
    CONSTRAINT chk_block_type CHECK (BlockType IN ('OUT_OF_SERVICE', 'BLOCKED')),
    CONSTRAINT chk_block_dates CHECK (EndDate > StartDate)
);

CREATE TABLE AMENITY (
    AmenityID   INT AUTO_INCREMENT PRIMARY KEY,
    AmenityName VARCHAR(80)  NOT NULL,
    AmenityKind VARCHAR(12)  NOT NULL,
    Description VARCHAR(255) NULL,
    CONSTRAINT uq_amenity_name UNIQUE (AmenityName),
    CONSTRAINT chk_amenity_kind CHECK (AmenityKind IN ('ROOM_FEATURE', 'FACILITY'))
);

CREATE TABLE TYPE_AMENITY (                              -- FEATURES (M:N)
    TypeID    INT NOT NULL,
    AmenityID INT NOT NULL,
    PRIMARY KEY (TypeID, AmenityID),
    CONSTRAINT fk_ta_type FOREIGN KEY (TypeID) REFERENCES ACCOMMODATION_TYPE (TypeID) ON DELETE CASCADE,
    CONSTRAINT fk_ta_amenity FOREIGN KEY (AmenityID) REFERENCES AMENITY (AmenityID)
);

-- OFFERING superclass (disjoint, total: FACILITY / PRODUCT_SERVICE by OfferingKind)
CREATE TABLE OFFERING (
    OfferingID   INT AUTO_INCREMENT PRIMARY KEY,
    OrgID        INT          NOT NULL,                    -- PROVIDES
    PropertyID   INT          NULL,                        -- LOCATED_AT; NULL = shared by every property (X8)
    OfferingCode VARCHAR(20)  NOT NULL,
    OfferingName VARCHAR(120) NOT NULL,
    Description  VARCHAR(500) NULL,
    OfferingKind VARCHAR(10)  NOT NULL,
    IsActive     BOOLEAN      NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_offering_code UNIQUE (OrgID, OfferingCode),
    CONSTRAINT uq_offering_org UNIQUE (OfferingID, OrgID),
    CONSTRAINT uq_offering_org_kind UNIQUE (OfferingID, OrgID, OfferingKind),
    CONSTRAINT uq_offering_kind UNIQUE (OfferingID, OfferingKind),
    CONSTRAINT fk_offering_org FOREIGN KEY (OrgID) REFERENCES ORGANIZATION (OrgID),
    CONSTRAINT fk_offering_property FOREIGN KEY (PropertyID, OrgID) REFERENCES PROPERTY (PropertyID, OrgID),
    CONSTRAINT chk_offering_kind CHECK (OfferingKind IN ('FACILITY', 'ITEM'))
);

CREATE TABLE PRODUCT_SERVICE (                           -- subclass of OFFERING, kind 'ITEM'
    OfferingID       INT           PRIMARY KEY,
    OrgID            INT           NOT NULL,
    OfferingKind     VARCHAR(10)   NOT NULL DEFAULT 'ITEM',
    SKU              VARCHAR(30)   NOT NULL,
    ItemType         VARCHAR(10)   NOT NULL,
    Category         VARCHAR(12)   NOT NULL,
    UnitPrice        DECIMAL(14,2) NOT NULL,
    IsAddOn          BOOLEAN       NOT NULL DEFAULT FALSE,
    TrackStock       BOOLEAN       NOT NULL DEFAULT FALSE,
    StockQuantity    INT           NULL,
    ReorderThreshold INT           NULL,
    CONSTRAINT uq_item_sku UNIQUE (OrgID, SKU),
    CONSTRAINT fk_item_offering FOREIGN KEY (OfferingID, OrgID, OfferingKind)
        REFERENCES OFFERING (OfferingID, OrgID, OfferingKind),
    CONSTRAINT chk_item_kind CHECK (OfferingKind = 'ITEM'),
    CONSTRAINT chk_item_type CHECK (ItemType IN ('PRODUCT', 'SERVICE')),
    CONSTRAINT chk_item_category CHECK (Category IN ('FOOD', 'BEVERAGE', 'MINIBAR', 'SPA', 'TRANSPORT', 'LAUNDRY',
                                                     'TOUR', 'ENTRY_FEE', 'OTHER')),
    CONSTRAINT chk_item_price CHECK (UnitPrice >= 0),
    -- D7: stock columns are filled exactly when TrackStock is on; services are never stock-tracked
    CONSTRAINT chk_item_stock CHECK (
        (TrackStock = TRUE AND ItemType = 'PRODUCT' AND StockQuantity >= 0 AND ReorderThreshold >= 0)
     OR (TrackStock = FALSE AND StockQuantity IS NULL AND ReorderThreshold IS NULL))
);

CREATE TABLE FACILITY (                                  -- subclass of OFFERING, kind 'FACILITY'
    OfferingID   INT          PRIMARY KEY,
    OfferingKind VARCHAR(10)  NOT NULL DEFAULT 'FACILITY',
    AmenityID    INT          NOT NULL,                    -- INSTANCE_OF
    EntryItemID  INT          NULL,                        -- ENTRY_PRICED_BY; NULL = free for in-house guests
    Location     VARCHAR(120) NOT NULL,
    Capacity     INT          NOT NULL,
    OpenTime     TIME         NULL,                        -- both NULL = open around the clock
    CloseTime    TIME         NULL,
    CONSTRAINT fk_facility_offering FOREIGN KEY (OfferingID, OfferingKind) REFERENCES OFFERING (OfferingID, OfferingKind),
    CONSTRAINT fk_facility_amenity FOREIGN KEY (AmenityID) REFERENCES AMENITY (AmenityID),
    CONSTRAINT fk_facility_entry FOREIGN KEY (EntryItemID) REFERENCES PRODUCT_SERVICE (OfferingID),
    CONSTRAINT chk_facility_kind CHECK (OfferingKind = 'FACILITY'),
    CONSTRAINT chk_facility_capacity CHECK (Capacity > 0),
    CONSTRAINT chk_facility_hours CHECK ((OpenTime IS NULL) = (CloseTime IS NULL) AND (OpenTime IS NULL OR OpenTime <> CloseTime))
);

CREATE TABLE OUTLET_ITEM (                               -- SOLD_AT (FACILITY M:N PRODUCT_SERVICE)
    FacilityID INT NOT NULL,
    ItemID     INT NOT NULL,
    PRIMARY KEY (FacilityID, ItemID),
    CONSTRAINT fk_outlet_facility FOREIGN KEY (FacilityID) REFERENCES FACILITY (OfferingID) ON DELETE CASCADE,
    CONSTRAINT fk_outlet_item FOREIGN KEY (ItemID) REFERENCES PRODUCT_SERVICE (OfferingID)
);

-- -------------------------------------------------------------------------------------
-- D. Rates, policies and taxes
-- -------------------------------------------------------------------------------------

CREATE TABLE CANCELLATION_POLICY (
    PolicyID        INT AUTO_INCREMENT PRIMARY KEY,
    PropertyID      INT           NOT NULL,               -- SETS_POLICY
    PolicyName      VARCHAR(80)   NOT NULL,
    FreeCancelHours INT           NOT NULL,
    PenaltyType     VARCHAR(12)   NOT NULL,
    PenaltyValue    DECIMAL(14,2) NOT NULL DEFAULT 0,
    AppliesToNoShow BOOLEAN       NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_policy_name UNIQUE (PropertyID, PolicyName),
    CONSTRAINT uq_policy_property UNIQUE (PolicyID, PropertyID),
    CONSTRAINT fk_policy_property FOREIGN KEY (PropertyID) REFERENCES PROPERTY (PropertyID),
    CONSTRAINT chk_policy_hours CHECK (FreeCancelHours >= 0),
    CONSTRAINT chk_policy_type CHECK (PenaltyType IN ('NONE', 'FIRST_NIGHT', 'PERCENT', 'FIXED')),
    CONSTRAINT chk_policy_value CHECK (
        (PenaltyType IN ('NONE', 'FIRST_NIGHT') AND PenaltyValue = 0)
     OR (PenaltyType = 'PERCENT' AND PenaltyValue > 0 AND PenaltyValue <= 100)
     OR (PenaltyType = 'FIXED' AND PenaltyValue > 0))
);

CREATE TABLE RATE_PLAN (
    RatePlanID      INT AUTO_INCREMENT PRIMARY KEY,
    PropertyID      INT           NOT NULL,               -- SETS_RATE
    PlanCode        VARCHAR(20)   NOT NULL,
    PublicName      VARCHAR(80)   NOT NULL,
    InternalName    VARCHAR(80)   NULL,
    Description     VARCHAR(500)  NULL,
    IsPublic        BOOLEAN       NOT NULL DEFAULT TRUE,
    PolicyID        INT           NOT NULL,               -- GOVERNED_BY (same property)
    BaseRatePlanID  INT           NULL,                   -- DERIVES_FROM (same property)
    AdjustmentType  VARCHAR(8)    NULL,
    AdjustmentValue DECIMAL(14,2) NULL,                   -- negative = discount
    IsActive        BOOLEAN       NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_rateplan_code UNIQUE (PropertyID, PlanCode),
    CONSTRAINT uq_rateplan_property UNIQUE (RatePlanID, PropertyID),
    CONSTRAINT fk_rateplan_property FOREIGN KEY (PropertyID) REFERENCES PROPERTY (PropertyID),
    CONSTRAINT fk_rateplan_policy FOREIGN KEY (PolicyID, PropertyID) REFERENCES CANCELLATION_POLICY (PolicyID, PropertyID),
    CONSTRAINT fk_rateplan_base FOREIGN KEY (BaseRatePlanID, PropertyID) REFERENCES RATE_PLAN (RatePlanID, PropertyID),
    CONSTRAINT chk_rateplan_adjtype CHECK (AdjustmentType IN ('PERCENT', 'AMOUNT')),
    -- X4: a derived plan has base, type and value; a base plan has none of them
    CONSTRAINT chk_rateplan_derived CHECK (
        (BaseRatePlanID IS NULL AND AdjustmentType IS NULL AND AdjustmentValue IS NULL)
     OR (BaseRatePlanID IS NOT NULL AND AdjustmentType IS NOT NULL AND AdjustmentValue IS NOT NULL AND AdjustmentValue <> 0)),
    CONSTRAINT chk_rateplan_pct CHECK (AdjustmentType <> 'PERCENT' OR AdjustmentValue BETWEEN -100 AND 100)
);

CREATE TABLE RATE_INTERVAL (                             -- weak, owner RATE_PLAN
    RatePlanID        INT     NOT NULL,
    StartDate         DATE    NOT NULL,
    EndDate           DATE    NOT NULL,                   -- inclusive: the last night covered
    MinLOS            INT     NOT NULL DEFAULT 1,
    MaxLOS            INT     NULL,
    ClosedToArrival   BOOLEAN NOT NULL DEFAULT FALSE,
    ClosedToDeparture BOOLEAN NOT NULL DEFAULT FALSE,
    StopSell          BOOLEAN NOT NULL DEFAULT FALSE,
    PRIMARY KEY (RatePlanID, StartDate),
    CONSTRAINT fk_interval_plan FOREIGN KEY (RatePlanID) REFERENCES RATE_PLAN (RatePlanID) ON DELETE CASCADE,
    CONSTRAINT chk_interval_dates CHECK (EndDate >= StartDate),
    CONSTRAINT chk_interval_los CHECK (MinLOS >= 1 AND (MaxLOS IS NULL OR MaxLOS >= MinLOS))   -- D5
);

CREATE TABLE RATE_PRICE (                                -- PRICES (RATE_INTERVAL M:N ACCOMMODATION_TYPE)
    RatePlanID     INT           NOT NULL,
    StartDate      DATE          NOT NULL,
    TypeID         INT           NOT NULL,
    PropertyID     INT           NOT NULL,                -- tenant key copy: plan and type in one hotel
    NightlyRate    DECIMAL(14,2) NOT NULL,
    ExtraAdultRate DECIMAL(14,2) NOT NULL DEFAULT 0,
    ExtraChildRate DECIMAL(14,2) NOT NULL DEFAULT 0,
    PRIMARY KEY (RatePlanID, StartDate, TypeID),
    CONSTRAINT fk_price_interval FOREIGN KEY (RatePlanID, StartDate) REFERENCES RATE_INTERVAL (RatePlanID, StartDate)
        ON DELETE CASCADE,
    CONSTRAINT fk_price_plan FOREIGN KEY (RatePlanID, PropertyID) REFERENCES RATE_PLAN (RatePlanID, PropertyID),
    CONSTRAINT fk_price_type FOREIGN KEY (TypeID, PropertyID) REFERENCES ACCOMMODATION_TYPE (TypeID, PropertyID),
    CONSTRAINT chk_price_values CHECK (NightlyRate > 0 AND ExtraAdultRate >= 0 AND ExtraChildRate >= 0)
);

CREATE TABLE PACKAGE_INCLUSION (                         -- INCLUDES (RATE_PLAN M:N PRODUCT_SERVICE)
    RatePlanID     INT           NOT NULL,
    ItemID         INT           NOT NULL,
    PropertyID     INT           NOT NULL,
    Quantity       INT           NOT NULL DEFAULT 1,
    CalcBasis      VARCHAR(10)   NOT NULL,
    PostingRhythm  VARCHAR(15)   NOT NULL,
    AllocatedPrice DECIMAL(14,2) NOT NULL DEFAULT 0,
    PRIMARY KEY (RatePlanID, ItemID),
    CONSTRAINT fk_incl_plan FOREIGN KEY (RatePlanID, PropertyID) REFERENCES RATE_PLAN (RatePlanID, PropertyID),
    CONSTRAINT fk_incl_item FOREIGN KEY (ItemID) REFERENCES PRODUCT_SERVICE (OfferingID),
    CONSTRAINT chk_incl_qty CHECK (Quantity > 0),
    CONSTRAINT chk_incl_basis CHECK (CalcBasis IN ('PER_ROOM', 'PER_PERSON', 'PER_ADULT')),
    CONSTRAINT chk_incl_rhythm CHECK (PostingRhythm IN ('EVERY_NIGHT', 'ARRIVAL_NIGHT', 'ONCE_PER_STAY')),
    CONSTRAINT chk_incl_price CHECK (AllocatedPrice >= 0)
);

CREATE TABLE TAX_FEE (
    TaxID       INT AUTO_INCREMENT PRIMARY KEY,
    PropertyID  INT           NOT NULL,                   -- LEVIES
    TaxName     VARCHAR(60)   NOT NULL,
    Kind        VARCHAR(4)    NOT NULL,
    CalcRule    VARCHAR(16)   NOT NULL,
    Rate        DECIMAL(14,4) NOT NULL,                   -- a percentage, or a fixed amount
    IsInclusive BOOLEAN       NOT NULL DEFAULT FALSE,
    AppliesTo   VARCHAR(14)   NOT NULL,
    ValidFrom   DATE          NOT NULL,
    ValidTo     DATE          NULL,
    CONSTRAINT uq_tax_name UNIQUE (PropertyID, TaxName, ValidFrom),
    CONSTRAINT uq_tax_property UNIQUE (TaxID, PropertyID),
    CONSTRAINT fk_tax_property FOREIGN KEY (PropertyID) REFERENCES PROPERTY (PropertyID),
    CONSTRAINT chk_tax_kind CHECK (Kind IN ('TAX', 'FEE')),
    CONSTRAINT chk_tax_rule CHECK (CalcRule IN ('PERCENT', 'PER_NIGHT', 'PER_STAY', 'PER_GUEST_NIGHT', 'PER_ITEM')),
    CONSTRAINT chk_tax_applies CHECK (AppliesTo IN ('ACCOMMODATION', 'ITEMS', 'ALL')),
    CONSTRAINT chk_tax_rate CHECK (Rate >= 0 AND (CalcRule <> 'PERCENT' OR Rate <= 100)),
    CONSTRAINT chk_tax_dates CHECK (ValidTo IS NULL OR ValidTo >= ValidFrom)
);

-- -------------------------------------------------------------------------------------
-- E. Distribution and reservations
-- -------------------------------------------------------------------------------------

CREATE TABLE BOOKING_SOURCE (
    SourceID    INT AUTO_INCREMENT PRIMARY KEY,
    SourceName  VARCHAR(80) NOT NULL,
    SourceType  VARCHAR(15) NOT NULL,
    SourceClass VARCHAR(12) GENERATED ALWAYS AS (
        CASE WHEN SourceType IN ('DIRECT', 'WALK_IN', 'PHONE', 'EMAIL', 'WEBSITE') THEN 'PRIMARY' ELSE 'THIRD_PARTY' END) VIRTUAL,
    CONSTRAINT uq_source_name UNIQUE (SourceName),
    CONSTRAINT chk_source_type CHECK (SourceType IN ('DIRECT', 'WALK_IN', 'PHONE', 'EMAIL', 'WEBSITE', 'OTA',
                                                     'WHOLESALER', 'TRAVEL_AGENT', 'CORPORATE'))
);

CREATE TABLE PROPERTY_SOURCE (                           -- ACCEPTS (PROPERTY M:N BOOKING_SOURCE), an aggregation
    PropertyID    INT          NOT NULL,
    SourceID      INT          NOT NULL,
    CommissionPct DECIMAL(5,2) NOT NULL DEFAULT 0,
    CollectModel  VARCHAR(16)  NOT NULL DEFAULT 'HOTEL_COLLECT',
    ConnectedOn   DATE         NOT NULL,
    IsActive      BOOLEAN      NOT NULL DEFAULT TRUE,
    PRIMARY KEY (PropertyID, SourceID),
    CONSTRAINT fk_ps_property FOREIGN KEY (PropertyID) REFERENCES PROPERTY (PropertyID),
    CONSTRAINT fk_ps_source FOREIGN KEY (SourceID) REFERENCES BOOKING_SOURCE (SourceID),
    CONSTRAINT chk_ps_commission CHECK (CommissionPct BETWEEN 0 AND 100),
    CONSTRAINT chk_ps_collect CHECK (CollectModel IN ('HOTEL_COLLECT', 'CHANNEL_COLLECT'))
);

-- RESERVATION with its single subclass LATE_ENTRY_RESERVATION folded in
CREATE TABLE RESERVATION (
    ReservationID          INT AUTO_INCREMENT PRIMARY KEY,
    PropertyID             INT           NOT NULL,
    SourceID               INT           NOT NULL,         -- ARRIVES_VIA (PropertyID, SourceID) -> PROPERTY_SOURCE
    ConfirmationCode       VARCHAR(12)   NOT NULL,
    ExternalReservationRef VARCHAR(40)   NULL,
    BookedAt               DATETIME      NOT NULL,
    RecordedAt             DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
    EntryMode              VARCHAR(10)   NOT NULL DEFAULT 'LIVE',
    ArrivalDate            DATE          NOT NULL,
    DepartureDate          DATE          NOT NULL,
    NumberOfNights         INT GENERATED ALWAYS AS (DATEDIFF(DepartureDate, ArrivalDate)) VIRTUAL,
    Status                 VARCHAR(20)   NOT NULL DEFAULT 'CONFIRMED',  -- stored derived: latest status event
    EstimatedArrivalTime   TIME          NULL,
    SpecialRequest         VARCHAR(500)  NULL,
    BalanceDue             DECIMAL(14,2) NOT NULL DEFAULT 0,          -- stored derived: sum of folio balances
    BookerPersonID         INT           NOT NULL,          -- BOOKED_BY
    CreatedByAccountID     INT           NOT NULL,          -- RES_CREATED_BY
    LateEntryReason        VARCHAR(255)  NULL,              -- LATE_ENTRY_RESERVATION attributes
    Evidence               VARCHAR(15)   NULL,
    ApprovedByAccountID    INT           NULL,              -- LATE_APPROVED_BY (a person account)
    ApprovedByKind         VARCHAR(10)   NOT NULL DEFAULT 'PERSON',
    CONSTRAINT uq_res_code UNIQUE (ConfirmationCode),
    CONSTRAINT uq_res_external UNIQUE (SourceID, ExternalReservationRef),   -- K1 (NULLs never clash)
    CONSTRAINT uq_res_property UNIQUE (ReservationID, PropertyID),
    CONSTRAINT fk_res_source FOREIGN KEY (PropertyID, SourceID) REFERENCES PROPERTY_SOURCE (PropertyID, SourceID),   -- I1
    CONSTRAINT fk_res_booker FOREIGN KEY (BookerPersonID) REFERENCES PERSON (PersonID),
    CONSTRAINT fk_res_creator FOREIGN KEY (CreatedByAccountID) REFERENCES USER_ACCOUNT (AccountID),
    CONSTRAINT fk_res_approver FOREIGN KEY (ApprovedByAccountID, ApprovedByKind) REFERENCES USER_ACCOUNT (AccountID, AccountKind),
    CONSTRAINT chk_res_code CHECK (REGEXP_LIKE(ConfirmationCode, '^[A-Z0-9]{6,12}$', 'c')),
    CONSTRAINT chk_res_dates CHECK (DepartureDate > ArrivalDate),                                        -- T1
    CONSTRAINT chk_res_recorded CHECK (RecordedAt >= BookedAt),                                          -- T3
    CONSTRAINT chk_res_status CHECK (Status IN ('INQUIRY', 'CONFIRMATION_PENDING', 'CONFIRMED', 'IN_HOUSE',
                                                'CHECKED_OUT', 'CANCELLED', 'NO_SHOW')),
    CONSTRAINT chk_res_mode CHECK (EntryMode IN ('LIVE', 'LATE_ENTRY')),
    CONSTRAINT chk_res_evidence CHECK (Evidence IN ('MEMORY', 'PAPER_LOG', 'OTA_EXTRANET', 'PAYMENT_RECORD', 'EMAIL')),
    CONSTRAINT chk_res_approver_kind CHECK (ApprovedByKind = 'PERSON'),
    -- X7: a booking recorded after its arrival date is a LATE_ENTRY with reason, evidence and an approver
    --     who is not its creator; a LIVE booking has none of these
    CONSTRAINT chk_res_late_entry CHECK (
        (EntryMode = 'LIVE' AND DATE(RecordedAt) <= ArrivalDate
             AND LateEntryReason IS NULL AND Evidence IS NULL AND ApprovedByAccountID IS NULL)
     OR (EntryMode = 'LATE_ENTRY' AND DATE(RecordedAt) > ArrivalDate
             AND LateEntryReason IS NOT NULL AND Evidence IS NOT NULL AND ApprovedByAccountID IS NOT NULL
             AND ApprovedByAccountID <> CreatedByAccountID)),
    CONSTRAINT chk_res_balance CHECK (BalanceDue >= -1000000000)
);

CREATE TABLE RESERVATION_STATUS_EVENT (                  -- weak, owner RESERVATION
    ReservationID       INT          NOT NULL,
    EventNo             INT          NOT NULL,
    NewStatus           VARCHAR(20)  NOT NULL,
    EffectiveAt         DATETIME     NOT NULL,             -- when it really happened
    RecordedAt          DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    Reason              VARCHAR(255) NULL,
    RecordedByAccountID INT          NOT NULL,             -- EVENT_RECORDED_BY
    IsLateEntry         BOOLEAN GENERATED ALWAYS AS (TIMESTAMPDIFF(HOUR, EffectiveAt, RecordedAt) >= 24) VIRTUAL,
    PRIMARY KEY (ReservationID, EventNo),
    CONSTRAINT fk_event_res FOREIGN KEY (ReservationID) REFERENCES RESERVATION (ReservationID),
    CONSTRAINT fk_event_by FOREIGN KEY (RecordedByAccountID) REFERENCES USER_ACCOUNT (AccountID),
    CONSTRAINT chk_event_no CHECK (EventNo >= 1),
    CONSTRAINT chk_event_status CHECK (NewStatus IN ('INQUIRY', 'CONFIRMATION_PENDING', 'CONFIRMED', 'IN_HOUSE',
                                                     'CHECKED_OUT', 'CANCELLED', 'NO_SHOW')),
    CONSTRAINT chk_event_times CHECK (RecordedAt >= EffectiveAt),                                         -- T3/M14
    CONSTRAINT chk_event_late CHECK (TIMESTAMPDIFF(HOUR, EffectiveAt, RecordedAt) < 24 OR Reason IS NOT NULL)
);

CREATE TABLE RESERVATION_ROOM (                          -- weak, owner RESERVATION
    ReservationID INT      NOT NULL,
    RoomLineNo    INT      NOT NULL,
    Adults        INT      NOT NULL DEFAULT 1,
    Children      INT      NOT NULL DEFAULT 0,
    CheckedInAt   DATETIME NULL,
    CheckedOutAt  DATETIME NULL,
    PRIMARY KEY (ReservationID, RoomLineNo),
    CONSTRAINT fk_resroom_res FOREIGN KEY (ReservationID) REFERENCES RESERVATION (ReservationID),
    CONSTRAINT chk_resroom_line CHECK (RoomLineNo >= 1),
    CONSTRAINT chk_resroom_pax CHECK (Adults >= 1 AND Children >= 0),                                     -- D3
    CONSTRAINT chk_resroom_times CHECK (CheckedOutAt IS NULL OR (CheckedInAt IS NOT NULL AND CheckedOutAt > CheckedInAt))
);

CREATE TABLE STAY_SEGMENT (                              -- weak, owner RESERVATION_ROOM
    ReservationID INT  NOT NULL,
    RoomLineNo    INT  NOT NULL,
    SegmentNo     INT  NOT NULL,
    PropertyID    INT  NOT NULL,
    TypeID        INT  NOT NULL,                           -- BOOKS_TYPE
    RatePlanID    INT  NOT NULL,                           -- PRICED_UNDER
    StartDate     DATE NOT NULL,
    EndDate       DATE NOT NULL,                           -- exclusive (the morning the segment ends)
    Nights        INT GENERATED ALWAYS AS (DATEDIFF(EndDate, StartDate)) VIRTUAL,
    PRIMARY KEY (ReservationID, RoomLineNo, SegmentNo),
    CONSTRAINT fk_seg_room FOREIGN KEY (ReservationID, RoomLineNo) REFERENCES RESERVATION_ROOM (ReservationID, RoomLineNo),
    CONSTRAINT fk_seg_res FOREIGN KEY (ReservationID, PropertyID) REFERENCES RESERVATION (ReservationID, PropertyID),
    CONSTRAINT fk_seg_type FOREIGN KEY (TypeID, PropertyID) REFERENCES ACCOMMODATION_TYPE (TypeID, PropertyID),
    CONSTRAINT fk_seg_plan FOREIGN KEY (RatePlanID, PropertyID) REFERENCES RATE_PLAN (RatePlanID, PropertyID),
    CONSTRAINT chk_seg_no CHECK (SegmentNo >= 1),
    CONSTRAINT chk_seg_dates CHECK (EndDate > StartDate)
);

CREATE TABLE ROOM_ASSIGNMENT (                           -- weak, owner RESERVATION_ROOM
    ReservationID       INT         NOT NULL,
    RoomLineNo          INT         NOT NULL,
    FromDate            DATE        NOT NULL,
    ToDate              DATE        NOT NULL,              -- exclusive
    PropertyID          INT         NOT NULL,
    UnitID              INT         NOT NULL,              -- USES_UNIT (same property)
    AssignmentType      VARCHAR(10) NOT NULL DEFAULT 'INITIAL',
    MoveReason          VARCHAR(15) NULL,
    IsLocked            BOOLEAN     NOT NULL DEFAULT FALSE,
    AssignedAt          DATETIME    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    AssignedByAccountID INT         NOT NULL,              -- ASSIGNED_BY
    PRIMARY KEY (ReservationID, RoomLineNo, FromDate),
    CONSTRAINT fk_assign_room FOREIGN KEY (ReservationID, RoomLineNo) REFERENCES RESERVATION_ROOM (ReservationID, RoomLineNo),
    CONSTRAINT fk_assign_res FOREIGN KEY (ReservationID, PropertyID) REFERENCES RESERVATION (ReservationID, PropertyID),
    CONSTRAINT fk_assign_unit FOREIGN KEY (UnitID, PropertyID) REFERENCES ACCOMMODATION_UNIT (UnitID, PropertyID),
    CONSTRAINT fk_assign_by FOREIGN KEY (AssignedByAccountID) REFERENCES USER_ACCOUNT (AccountID),
    CONSTRAINT chk_assign_dates CHECK (ToDate > FromDate),
    CONSTRAINT chk_assign_type CHECK (AssignmentType IN ('INITIAL', 'MOVE', 'UPGRADE')),
    CONSTRAINT chk_assign_reason CHECK (MoveReason IN ('GUEST_REQUEST', 'MAINTENANCE', 'OVERBOOKING', 'SPLIT_STAY')),
    CONSTRAINT chk_assign_move CHECK (AssignmentType <> 'MOVE' OR MoveReason IS NOT NULL)
);

-- STAYS_ON (GUEST M:N RESERVATION), an aggregation; STAYS_IN and PRESENTED attach to it
CREATE TABLE RESERVATION_GUEST (
    ReservationID       INT         NOT NULL,
    GuestPersonID       INT         NOT NULL,
    RoomLineNo          INT         NULL,                  -- STAYS_IN
    DocType             VARCHAR(20) NULL,                  -- PRESENTED (the guest's own document)
    DocNumber           VARCHAR(30) NULL,
    IsPrimary           BOOLEAN     NOT NULL DEFAULT FALSE,
    AgeGroup            VARCHAR(5)  NOT NULL DEFAULT 'ADULT',
    ResidenceDeclaredAt DATETIME    NULL,
    PrimaryMark         TINYINT GENERATED ALWAYS AS (CASE WHEN IsPrimary THEN 1 END) VIRTUAL,
    PRIMARY KEY (ReservationID, GuestPersonID),
    CONSTRAINT uq_rg_one_primary UNIQUE (ReservationID, PrimaryMark),          -- at most one primary guest (I7)
    CONSTRAINT fk_rg_res FOREIGN KEY (ReservationID) REFERENCES RESERVATION (ReservationID),
    CONSTRAINT fk_rg_guest FOREIGN KEY (GuestPersonID) REFERENCES GUEST (PersonID),
    CONSTRAINT fk_rg_room FOREIGN KEY (ReservationID, RoomLineNo) REFERENCES RESERVATION_ROOM (ReservationID, RoomLineNo),
    CONSTRAINT fk_rg_doc FOREIGN KEY (GuestPersonID, DocType, DocNumber)
        REFERENCES IDENTITY_DOCUMENT (PersonID, DocType, DocNumber),                               -- I2
    CONSTRAINT chk_rg_doc CHECK ((DocType IS NULL) = (DocNumber IS NULL)),
    CONSTRAINT chk_rg_age CHECK (AgeGroup IN ('ADULT', 'CHILD')),
    CONSTRAINT chk_rg_primary_adult CHECK (IsPrimary = FALSE OR AgeGroup = 'ADULT')
);

-- -------------------------------------------------------------------------------------
-- G. Billing (before F, because a facility visit points at its entry charge)
-- -------------------------------------------------------------------------------------

-- FOLIO with its disjoint, total subclasses RESERVATION_FOLIO and HOUSE_ACCOUNT folded in
CREATE TABLE FOLIO (
    FolioID       INT AUTO_INCREMENT PRIMARY KEY,
    PropertyID    INT           NOT NULL,                  -- FOLIO_AT
    FolioKind     VARCHAR(12)   NOT NULL,
    FolioName     VARCHAR(80)   NOT NULL,
    Status        VARCHAR(6)    NOT NULL DEFAULT 'OPEN',
    OpenedAt      DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
    ClosedAt      DATETIME      NULL,
    Balance       DECIMAL(14,2) NOT NULL DEFAULT 0,        -- stored derived (trigger, 2.2.2)
    ReservationID INT           NULL,                      -- BILLS_STAY (RESERVATION_FOLIO)
    PayerPersonID INT           NULL,                      -- PAID_BY (RESERVATION_FOLIO); NULL = primary guest
    Purpose       VARCHAR(15)   NULL,                      -- HOUSE_ACCOUNT attribute
    CONSTRAINT uq_folio_property UNIQUE (FolioID, PropertyID),
    CONSTRAINT uq_folio_res UNIQUE (FolioID, ReservationID),
    CONSTRAINT fk_folio_res FOREIGN KEY (ReservationID, PropertyID) REFERENCES RESERVATION (ReservationID, PropertyID),
    CONSTRAINT fk_folio_property FOREIGN KEY (PropertyID) REFERENCES PROPERTY (PropertyID),
    CONSTRAINT fk_folio_payer FOREIGN KEY (PayerPersonID) REFERENCES PERSON (PersonID),
    CONSTRAINT chk_folio_kind CHECK (FolioKind IN ('RESERVATION', 'HOUSE')),
    CONSTRAINT chk_folio_status CHECK (Status IN ('OPEN', 'CLOSED')),
    CONSTRAINT chk_folio_purpose CHECK (Purpose IN ('WALK_IN_SALES', 'COMPLIMENTARY', 'STAFF_MEALS', 'EVENT')),
    -- X1
    CONSTRAINT chk_folio_subclass CHECK (
        (FolioKind = 'RESERVATION' AND ReservationID IS NOT NULL AND Purpose IS NULL)
     OR (FolioKind = 'HOUSE' AND ReservationID IS NULL AND PayerPersonID IS NULL AND Purpose IS NOT NULL)),
    CONSTRAINT chk_folio_closed CHECK ((Status = 'CLOSED') = (ClosedAt IS NOT NULL)),
    CONSTRAINT chk_folio_close_time CHECK (ClosedAt IS NULL OR ClosedAt >= OpenedAt),                    -- T2
    -- B9 (row part): a folio can be closed only when it is settled
    CONSTRAINT chk_folio_close_zero CHECK (Status = 'OPEN' OR Balance = 0)
);

CREATE TABLE INVOICE (
    InvoiceID         INT AUTO_INCREMENT PRIMARY KEY,
    PropertyID        INT           NOT NULL,
    FolioID           INT           NOT NULL,              -- ISSUED_FOR (same property)
    DocNo             VARCHAR(20)   NOT NULL,
    DocType           VARCHAR(12)   NOT NULL DEFAULT 'INVOICE',
    IssuedAt          DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
    BuyerName         VARCHAR(200)  NOT NULL,              -- Buyer (C): snapshot at issue
    BuyerTaxCode      VARCHAR(20)   NULL,
    BuyerAddress      VARCHAR(255)  NULL,
    TotalAmount       DECIMAL(14,2) NOT NULL,
    Status            VARCHAR(8)    NOT NULL DEFAULT 'ISSUED',
    CreditsInvoiceID  INT           NULL,                  -- CREDITS (1:1)
    IssuedByAccountID INT           NOT NULL,              -- ISSUED_BY
    CONSTRAINT uq_invoice_docno UNIQUE (PropertyID, DocNo),                                   -- K3
    CONSTRAINT uq_invoice_folio UNIQUE (InvoiceID, FolioID),
    CONSTRAINT uq_invoice_credits UNIQUE (CreditsInvoiceID),
    CONSTRAINT fk_invoice_folio FOREIGN KEY (FolioID, PropertyID) REFERENCES FOLIO (FolioID, PropertyID),
    CONSTRAINT fk_invoice_credits FOREIGN KEY (CreditsInvoiceID) REFERENCES INVOICE (InvoiceID),
    CONSTRAINT fk_invoice_by FOREIGN KEY (IssuedByAccountID) REFERENCES USER_ACCOUNT (AccountID),
    CONSTRAINT chk_invoice_type CHECK (DocType IN ('INVOICE', 'CREDIT_NOTE')),
    CONSTRAINT chk_invoice_status CHECK (Status IN ('ISSUED', 'VOIDED')),
    CONSTRAINT chk_invoice_total CHECK (TotalAmount >= 0),
    CONSTRAINT chk_invoice_credit CHECK ((DocType = 'CREDIT_NOTE') = (CreditsInvoiceID IS NOT NULL)),
    CONSTRAINT chk_invoice_buyer_tax CHECK (BuyerTaxCode IS NULL OR REGEXP_LIKE(BuyerTaxCode, '^[0-9]{10}(-[0-9]{3})?$'))
);

-- FOLIO_TRANSACTION with its six disjoint, total subclasses folded in (X2)
CREATE TABLE FOLIO_TRANSACTION (
    TransactionID       INT AUTO_INCREMENT PRIMARY KEY,
    FolioID             INT           NOT NULL,            -- POSTED_ON
    PropertyID          INT           NOT NULL,
    ReservationID       INT           NULL,                -- copy of the folio's reservation
    TransactionType     VARCHAR(12)   NOT NULL,
    ServiceDate         DATE          NOT NULL,            -- the business date (night) the line belongs to
    PostedAt            DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
    Amount              DECIMAL(14,2) NOT NULL,            -- derived for ITEM_CHARGE and TAX (trigger)
    Status              VARCHAR(8)    NOT NULL DEFAULT 'POSTED',
    VoidedAt            DATETIME      NULL,
    VoidedByAccountID   INT           NULL,                -- VOIDED_BY
    Description         VARCHAR(255)  NULL,
    LateEntryReason     VARCHAR(255)  NULL,
    IsLateEntry         BOOLEAN       NOT NULL DEFAULT FALSE,   -- stored derived (trigger, B24)
    PostedByAccountID   INT           NOT NULL,            -- POSTED_BY
    InvoiceID           INT           NULL,                -- INVOICED_ON (same folio)
    ParentTransactionID INT           NULL,                -- RELATES_TO (same folio)
    RoomLineNo          INT           NULL,                -- ROOM_CHARGE: FOR_NIGHT_OF segment
    SegmentNo           INT           NULL,
    ItemID              INT           NULL,                -- ITEM_CHARGE: FOR_ITEM
    Quantity            INT           NULL,
    UnitPrice           DECIMAL(14,2) NULL,                -- price at posting (snapshot)
    IsIncluded          BOOLEAN       NULL,                -- included in the rate plan's package
    TaxID               INT           NULL,                -- TAX: APPLIES_TAX
    AppliedRate         DECIMAL(14,4) NULL,
    PaymentMethod       VARCHAR(16)   NULL,                -- PAYMENT / REFUND
    ExternalPaymentRef  VARCHAR(60)   NULL,
    AdjustmentReason    VARCHAR(255)  NULL,                -- ADJUSTMENT
    LiveRoomNight       DATE GENERATED ALWAYS AS (
        CASE WHEN TransactionType = 'ROOM_CHARGE' AND Status <> 'VOIDED' THEN ServiceDate END) VIRTUAL,
    CONSTRAINT uq_tx_folio UNIQUE (TransactionID, FolioID),
    CONSTRAINT uq_tx_room_night UNIQUE (ReservationID, RoomLineNo, LiveRoomNight),             -- K2
    CONSTRAINT fk_tx_folio FOREIGN KEY (FolioID, PropertyID) REFERENCES FOLIO (FolioID, PropertyID),
    CONSTRAINT fk_tx_folio_res FOREIGN KEY (FolioID, ReservationID) REFERENCES FOLIO (FolioID, ReservationID),
    CONSTRAINT fk_tx_segment FOREIGN KEY (ReservationID, RoomLineNo, SegmentNo)
        REFERENCES STAY_SEGMENT (ReservationID, RoomLineNo, SegmentNo),                         -- I5
    CONSTRAINT fk_tx_item FOREIGN KEY (ItemID) REFERENCES PRODUCT_SERVICE (OfferingID),
    CONSTRAINT fk_tx_tax FOREIGN KEY (TaxID, PropertyID) REFERENCES TAX_FEE (TaxID, PropertyID),
    CONSTRAINT fk_tx_parent FOREIGN KEY (ParentTransactionID, FolioID) REFERENCES FOLIO_TRANSACTION (TransactionID, FolioID),
    CONSTRAINT fk_tx_invoice FOREIGN KEY (InvoiceID, FolioID) REFERENCES INVOICE (InvoiceID, FolioID),
    CONSTRAINT fk_tx_posted_by FOREIGN KEY (PostedByAccountID) REFERENCES USER_ACCOUNT (AccountID),
    CONSTRAINT fk_tx_voided_by FOREIGN KEY (VoidedByAccountID) REFERENCES USER_ACCOUNT (AccountID),
    CONSTRAINT chk_tx_type CHECK (TransactionType IN ('ROOM_CHARGE', 'ITEM_CHARGE', 'TAX', 'PAYMENT', 'REFUND', 'ADJUSTMENT')),
    CONSTRAINT chk_tx_status CHECK (Status IN ('PENDING', 'POSTED', 'VOIDED')),
    CONSTRAINT chk_tx_method CHECK (PaymentMethod IN ('CASH', 'CARD', 'BANK_TRANSFER', 'E_WALLET', 'OTA_VIRTUAL_CARD')),
    -- D2: amounts are positive, except an included item (0) and an adjustment (signed, never 0)
    CONSTRAINT chk_tx_amount CHECK (
        (TransactionType = 'ADJUSTMENT' AND Amount <> 0)
     OR (TransactionType = 'ITEM_CHARGE' AND Amount >= 0)
     OR (TransactionType NOT IN ('ADJUSTMENT', 'ITEM_CHARGE') AND Amount > 0)),
    -- X2: each transaction type fills only its own columns
    CONSTRAINT chk_tx_subclass CHECK (
        (TransactionType = 'ROOM_CHARGE' AND ReservationID IS NOT NULL AND RoomLineNo IS NOT NULL AND SegmentNo IS NOT NULL
            AND ItemID IS NULL AND TaxID IS NULL AND PaymentMethod IS NULL AND AdjustmentReason IS NULL AND ParentTransactionID IS NULL)
     OR (TransactionType = 'ITEM_CHARGE' AND ItemID IS NOT NULL AND Quantity > 0 AND UnitPrice >= 0 AND IsIncluded IS NOT NULL
            AND RoomLineNo IS NULL AND TaxID IS NULL AND PaymentMethod IS NULL AND AdjustmentReason IS NULL AND ParentTransactionID IS NULL)
     OR (TransactionType = 'TAX' AND TaxID IS NOT NULL AND AppliedRate IS NOT NULL AND ParentTransactionID IS NOT NULL
            AND RoomLineNo IS NULL AND ItemID IS NULL AND PaymentMethod IS NULL AND AdjustmentReason IS NULL)
     OR (TransactionType = 'PAYMENT' AND PaymentMethod IS NOT NULL AND ParentTransactionID IS NULL AND InvoiceID IS NULL
            AND RoomLineNo IS NULL AND ItemID IS NULL AND TaxID IS NULL AND AdjustmentReason IS NULL)
     OR (TransactionType = 'REFUND' AND PaymentMethod IS NOT NULL AND ParentTransactionID IS NOT NULL AND InvoiceID IS NULL
            AND RoomLineNo IS NULL AND ItemID IS NULL AND TaxID IS NULL AND AdjustmentReason IS NULL)
     OR (TransactionType = 'ADJUSTMENT' AND AdjustmentReason IS NOT NULL AND ParentTransactionID IS NOT NULL
            AND RoomLineNo IS NULL AND ItemID IS NULL AND TaxID IS NULL AND PaymentMethod IS NULL)),
    CONSTRAINT chk_tx_item_cols CHECK (TransactionType = 'ITEM_CHARGE' OR (Quantity IS NULL AND UnitPrice IS NULL AND IsIncluded IS NULL)),
    CONSTRAINT chk_tx_tax_cols CHECK (TransactionType = 'TAX' OR AppliedRate IS NULL),
    CONSTRAINT chk_tx_ref_cols CHECK (TransactionType IN ('PAYMENT', 'REFUND') OR ExternalPaymentRef IS NULL),
    CONSTRAINT chk_tx_void CHECK ((Status = 'VOIDED') = (VoidedAt IS NOT NULL AND VoidedByAccountID IS NOT NULL)),
    CONSTRAINT chk_tx_void_time CHECK (VoidedAt IS NULL OR VoidedAt >= PostedAt),
    CONSTRAINT chk_tx_pending CHECK (Status <> 'PENDING' OR TransactionType IN ('ROOM_CHARGE', 'ITEM_CHARGE', 'TAX')),
    CONSTRAINT chk_tx_late CHECK (IsLateEntry = FALSE OR LateEntryReason IS NOT NULL)                   -- B24
);

-- -------------------------------------------------------------------------------------
-- F. Stay activity
-- -------------------------------------------------------------------------------------

CREATE TABLE FACILITY_VISIT (
    VisitID            INT AUTO_INCREMENT PRIMARY KEY,
    PropertyID         INT          NOT NULL,
    ReservationID      INT          NOT NULL,              -- VISIT_BY (ReservationID, GuestPersonID) -> stay
    GuestPersonID      INT          NOT NULL,
    FacilityID         INT          NOT NULL,              -- VISIT_AT
    EntryTransactionID INT          NULL,                  -- ENTRY_BILLED_AS (1:1)
    EnteredAt          DATETIME     NOT NULL,
    ExitedAt           DATETIME     NULL,
    DurationMinutes    INT GENERATED ALWAYS AS (TIMESTAMPDIFF(MINUTE, EnteredAt, ExitedAt)) VIRTUAL,
    RecordedAt         DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    LateEntryReason    VARCHAR(255) NULL,
    PartySize          INT          NOT NULL DEFAULT 1,
    AccessMethod       VARCHAR(10)  NOT NULL,
    CONSTRAINT uq_visit_entry_tx UNIQUE (EntryTransactionID),
    CONSTRAINT fk_visit_stay FOREIGN KEY (ReservationID, GuestPersonID)
        REFERENCES RESERVATION_GUEST (ReservationID, GuestPersonID),                                  -- I3
    CONSTRAINT fk_visit_res FOREIGN KEY (ReservationID, PropertyID) REFERENCES RESERVATION (ReservationID, PropertyID),
    CONSTRAINT fk_visit_facility FOREIGN KEY (FacilityID) REFERENCES FACILITY (OfferingID),
    CONSTRAINT fk_visit_tx FOREIGN KEY (EntryTransactionID) REFERENCES FOLIO_TRANSACTION (TransactionID),
    CONSTRAINT chk_visit_times CHECK (ExitedAt IS NULL OR ExitedAt > EnteredAt),                          -- T2
    CONSTRAINT chk_visit_recorded CHECK (RecordedAt >= EnteredAt),
    CONSTRAINT chk_visit_late CHECK (TIMESTAMPDIFF(HOUR, EnteredAt, RecordedAt) < 24 OR LateEntryReason IS NOT NULL),   -- T3
    CONSTRAINT chk_visit_party CHECK (PartySize > 0),
    CONSTRAINT chk_visit_method CHECK (AccessMethod IN ('KEY_CARD', 'WRISTBAND', 'POS', 'STAFF_LOG'))
);

CREATE TABLE HOUSEKEEPING_TASK (
    TaskID             INT AUTO_INCREMENT PRIMARY KEY,
    UnitID             INT          NOT NULL,              -- TASK_FOR
    EmploymentID       INT          NULL,                  -- ASSIGNED_TO (may wait unassigned)
    CreatedByAccountID INT          NOT NULL,              -- TASK_CREATED_BY
    VerifiesTaskID     INT          NULL,                  -- VERIFIES (inspection -> cleaning, 1:1)
    TaskType           VARCHAR(16)  NOT NULL,
    ScheduledDate      DATE         NOT NULL,
    Priority           VARCHAR(6)   NOT NULL DEFAULT 'NORMAL',
    Status             VARCHAR(12)  NOT NULL DEFAULT 'OPEN',
    ConditionBefore    VARCHAR(10)  NULL,
    ConditionAfter     VARCHAR(10)  NULL,
    StartedAt          DATETIME     NULL,
    CompletedAt        DATETIME     NULL,
    RecordedAt         DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    LateEntryReason    VARCHAR(255) NULL,
    Notes              VARCHAR(500) NULL,
    CONSTRAINT uq_task_verifies UNIQUE (VerifiesTaskID),
    CONSTRAINT fk_task_unit FOREIGN KEY (UnitID) REFERENCES ACCOMMODATION_UNIT (UnitID),
    CONSTRAINT fk_task_employment FOREIGN KEY (EmploymentID) REFERENCES EMPLOYMENT (EmploymentID),
    CONSTRAINT fk_task_by FOREIGN KEY (CreatedByAccountID) REFERENCES USER_ACCOUNT (AccountID),
    CONSTRAINT fk_task_verifies FOREIGN KEY (VerifiesTaskID) REFERENCES HOUSEKEEPING_TASK (TaskID),
    CONSTRAINT chk_task_type CHECK (TaskType IN ('DEPARTURE_CLEAN', 'STAYOVER_CLEAN', 'TOUCH_UP', 'TURNDOWN',
                                                 'DEEP_CLEAN', 'INSPECTION')),
    CONSTRAINT chk_task_priority CHECK (Priority IN ('LOW', 'NORMAL', 'HIGH', 'URGENT')),
    CONSTRAINT chk_task_status CHECK (Status IN ('OPEN', 'IN_PROGRESS', 'DONE', 'CANCELLED')),
    CONSTRAINT chk_task_conditions CHECK (ConditionBefore IN ('CLEAN', 'DIRTY', 'INSPECTED')
                                      AND ConditionAfter IN ('CLEAN', 'DIRTY', 'INSPECTED')),
    CONSTRAINT chk_task_verifies CHECK (VerifiesTaskID IS NULL OR TaskType = 'INSPECTION'),
    CONSTRAINT chk_task_times CHECK (CompletedAt IS NULL OR (StartedAt IS NOT NULL AND CompletedAt >= StartedAt)),   -- T2
    CONSTRAINT chk_task_progress CHECK (
        (Status = 'OPEN' AND StartedAt IS NULL AND CompletedAt IS NULL)
     OR (Status = 'IN_PROGRESS' AND StartedAt IS NOT NULL AND CompletedAt IS NULL)
     OR (Status = 'DONE' AND CompletedAt IS NOT NULL AND ConditionAfter IS NOT NULL)
     OR (Status = 'CANCELLED' AND CompletedAt IS NULL)),
    CONSTRAINT chk_task_late CHECK (CompletedAt IS NULL OR RecordedAt < CompletedAt
                                    OR TIMESTAMPDIFF(HOUR, CompletedAt, RecordedAt) < 24 OR LateEntryReason IS NOT NULL)   -- T3
);

-- -------------------------------------------------------------------------------------
-- H. Feedback
-- -------------------------------------------------------------------------------------

CREATE TABLE FEEDBACK (
    FeedbackID           INT AUTO_INCREMENT PRIMARY KEY,
    OrgID                INT          NOT NULL,            -- tenant key
    AuthorPersonID       INT          NOT NULL,            -- WRITTEN_BY
    ReservationID        INT          NULL,                -- FROM_STAY (ReservationID, AuthorPersonID) -> stay
    OfferingID           INT          NULL,                -- ABOUT_OFFERING (same organization)
    SupersedesFeedbackID INT          NULL,                -- SUPERSEDES (1:1, same author)
    RespondedByAccountID INT          NULL,                -- RESPONDED_BY
    SubmittedAt          DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    Channel              VARCHAR(16)  NOT NULL,
    OverallRating        TINYINT      NOT NULL,
    Title                VARCHAR(120) NULL,
    Comment              TEXT         NULL,
    Visibility           VARCHAR(8)   NOT NULL DEFAULT 'PUBLIC',
    ResponseText         TEXT         NULL,
    RespondedAt          DATETIME     NULL,
    CONSTRAINT uq_feedback_author UNIQUE (FeedbackID, AuthorPersonID),
    CONSTRAINT uq_feedback_supersedes UNIQUE (SupersedesFeedbackID),
    CONSTRAINT fk_feedback_org FOREIGN KEY (OrgID) REFERENCES ORGANIZATION (OrgID),
    CONSTRAINT fk_feedback_author FOREIGN KEY (AuthorPersonID) REFERENCES PERSON (PersonID),
    CONSTRAINT fk_feedback_stay FOREIGN KEY (ReservationID, AuthorPersonID)
        REFERENCES RESERVATION_GUEST (ReservationID, GuestPersonID),                                  -- I3
    CONSTRAINT fk_feedback_offering FOREIGN KEY (OfferingID, OrgID) REFERENCES OFFERING (OfferingID, OrgID),
    CONSTRAINT fk_feedback_supersedes FOREIGN KEY (SupersedesFeedbackID, AuthorPersonID)
        REFERENCES FEEDBACK (FeedbackID, AuthorPersonID),                                             -- I6
    CONSTRAINT fk_feedback_responder FOREIGN KEY (RespondedByAccountID) REFERENCES USER_ACCOUNT (AccountID),
    CONSTRAINT chk_feedback_channel CHECK (Channel IN ('IN_STAY_APP', 'POST_STAY_SURVEY', 'STAFF_REPORT')),
    CONSTRAINT chk_feedback_rating CHECK (OverallRating BETWEEN 1 AND 5),                                -- D4
    CONSTRAINT chk_feedback_visibility CHECK (Visibility IN ('PUBLIC', 'INTERNAL')),
    -- X3: a staff report names an offering and no stay; every other feedback names a stay
    CONSTRAINT chk_feedback_target CHECK (
        (Channel = 'STAFF_REPORT' AND OfferingID IS NOT NULL AND ReservationID IS NULL)
     OR (Channel <> 'STAFF_REPORT' AND ReservationID IS NOT NULL)),
    CONSTRAINT chk_feedback_response CHECK ((ResponseText IS NULL) = (RespondedAt IS NULL)
                                        AND (ResponseText IS NULL) = (RespondedByAccountID IS NULL)),
    CONSTRAINT chk_feedback_resp_time CHECK (RespondedAt IS NULL OR RespondedAt >= SubmittedAt)
);

CREATE TABLE FEEDBACK_SCORE (                            -- multivalued composite attribute Scores
    FeedbackID INT         NOT NULL,
    Criterion  VARCHAR(15) NOT NULL,
    Score      TINYINT     NOT NULL,
    PRIMARY KEY (FeedbackID, Criterion),
    CONSTRAINT fk_score_feedback FOREIGN KEY (FeedbackID) REFERENCES FEEDBACK (FeedbackID) ON DELETE CASCADE,
    CONSTRAINT chk_score_criterion CHECK (Criterion IN ('CLEANLINESS', 'SERVICE', 'LOCATION', 'VALUE', 'COMFORT',
                                                        'FRIENDLINESS', 'AMBIENCE', 'FOOD_QUALITY')),
    CONSTRAINT chk_score_value CHECK (Score BETWEEN 1 AND 5)                                             -- D4
);

-- -------------------------------------------------------------------------------------
-- I. Staff time and pay
-- -------------------------------------------------------------------------------------

CREATE TABLE WORK_ALLOCATION (                           -- weak, owners EMPLOYMENT and PROPERTY
    EmploymentID       INT          NOT NULL,
    PropertyID         INT          NOT NULL,
    FromDate           DATE         NOT NULL,
    OrgID              INT          NOT NULL,
    ToDate             DATE         NULL,
    SharePct           DECIMAL(5,2) NOT NULL,
    PositionAtProperty VARCHAR(80)  NULL,
    PRIMARY KEY (EmploymentID, PropertyID, FromDate),
    CONSTRAINT fk_alloc_employment FOREIGN KEY (EmploymentID, OrgID) REFERENCES EMPLOYMENT (EmploymentID, OrgID),
    CONSTRAINT fk_alloc_property FOREIGN KEY (PropertyID, OrgID) REFERENCES PROPERTY (PropertyID, OrgID),   -- I4
    CONSTRAINT chk_alloc_share CHECK (SharePct > 0 AND SharePct <= 100),
    CONSTRAINT chk_alloc_dates CHECK (ToDate IS NULL OR ToDate >= FromDate)
);

CREATE TABLE PAY_RATE (                                  -- weak, owner EMPLOYMENT
    EmploymentID       INT           NOT NULL,
    EffectiveFrom      DATE          NOT NULL,
    EffectiveTo        DATE          NULL,
    PayBasis           VARCHAR(8)    NOT NULL,
    Rate               DECIMAL(14,2) NOT NULL,
    OvertimeMultiplier DECIMAL(4,2)  NOT NULL DEFAULT 1.50,
    CurrencyCode       CHAR(3)       NOT NULL DEFAULT 'VND',
    PRIMARY KEY (EmploymentID, EffectiveFrom),
    CONSTRAINT fk_payrate_employment FOREIGN KEY (EmploymentID) REFERENCES EMPLOYMENT (EmploymentID),
    CONSTRAINT chk_payrate_basis CHECK (PayBasis IN ('MONTHLY', 'HOURLY')),
    CONSTRAINT chk_payrate_rate CHECK (Rate > 0 AND OvertimeMultiplier >= 1),
    CONSTRAINT chk_payrate_currency CHECK (REGEXP_LIKE(CurrencyCode, '^[A-Z]{3}$', 'c')),
    CONSTRAINT chk_payrate_dates CHECK (EffectiveTo IS NULL OR EffectiveTo >= EffectiveFrom)
);

CREATE TABLE WORK_SHIFT (
    ShiftID             INT AUTO_INCREMENT PRIMARY KEY,
    EmploymentID        INT          NOT NULL,             -- WORKED_IN
    PropertyID          INT          NOT NULL,             -- SHIFT_AT
    OrgID               INT          NOT NULL,
    StartAt             DATETIME     NOT NULL,
    EndAt               DATETIME     NOT NULL,
    BreakMinutes        INT          NOT NULL DEFAULT 0,
    HoursWorked         DECIMAL(5,2) GENERATED ALWAYS AS ((TIMESTAMPDIFF(MINUTE, StartAt, EndAt) - BreakMinutes) / 60) VIRTUAL,
    RecordedAt          DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    LateEntryReason     VARCHAR(255) NULL,
    ApprovedByAccountID INT          NULL,                 -- SHIFT_APPROVED_BY (a person account)
    ApprovedByKind      VARCHAR(10)  NOT NULL DEFAULT 'PERSON',
    CONSTRAINT fk_shift_employment FOREIGN KEY (EmploymentID, OrgID) REFERENCES EMPLOYMENT (EmploymentID, OrgID),
    CONSTRAINT fk_shift_property FOREIGN KEY (PropertyID, OrgID) REFERENCES PROPERTY (PropertyID, OrgID),
    CONSTRAINT fk_shift_approver FOREIGN KEY (ApprovedByAccountID, ApprovedByKind) REFERENCES USER_ACCOUNT (AccountID, AccountKind),
    CONSTRAINT chk_shift_approver_kind CHECK (ApprovedByKind = 'PERSON'),
    CONSTRAINT chk_shift_times CHECK (EndAt > StartAt AND TIMESTAMPDIFF(HOUR, StartAt, EndAt) <= 16),
    CONSTRAINT chk_shift_break CHECK (BreakMinutes >= 0 AND BreakMinutes < TIMESTAMPDIFF(MINUTE, StartAt, EndAt)),
    CONSTRAINT chk_shift_recorded CHECK (RecordedAt >= StartAt),
    CONSTRAINT chk_shift_late CHECK (RecordedAt <= EndAt OR TIMESTAMPDIFF(HOUR, EndAt, RecordedAt) < 24
                                     OR LateEntryReason IS NOT NULL)                                       -- T3
);

CREATE TABLE PAYSLIP (                                   -- weak, owner EMPLOYMENT
    EmploymentID INT           NOT NULL,
    PeriodStart  DATE          NOT NULL,
    PeriodEnd    DATE          NOT NULL,
    GrossPay     DECIMAL(14,2) NOT NULL DEFAULT 0,          -- stored derived: sum of its lines (trigger)
    Deductions   DECIMAL(14,2) NOT NULL DEFAULT 0,
    NetPay       DECIMAL(14,2) GENERATED ALWAYS AS (GrossPay - Deductions) VIRTUAL,
    Status       VARCHAR(8)    NOT NULL DEFAULT 'DRAFT',
    PaidAt       DATETIME      NULL,
    PRIMARY KEY (EmploymentID, PeriodStart),
    CONSTRAINT fk_payslip_employment FOREIGN KEY (EmploymentID) REFERENCES EMPLOYMENT (EmploymentID),
    CONSTRAINT chk_payslip_period CHECK (PeriodEnd >= PeriodStart AND DATEDIFF(PeriodEnd, PeriodStart) < 31),
    CONSTRAINT chk_payslip_amounts CHECK (GrossPay >= 0 AND Deductions >= 0),
    CONSTRAINT chk_payslip_status CHECK (Status IN ('DRAFT', 'APPROVED', 'PAID')),
    CONSTRAINT chk_payslip_paid CHECK ((Status = 'PAID') = (PaidAt IS NOT NULL)),
    CONSTRAINT chk_payslip_net CHECK (Status = 'DRAFT' OR Deductions <= GrossPay)
);

CREATE TABLE PAYSLIP_LINE (                              -- CHARGED_TO (PAYSLIP M:N PROPERTY)
    EmploymentID    INT           NOT NULL,
    PeriodStart     DATE          NOT NULL,
    PropertyID      INT           NOT NULL,
    OrgID           INT           NOT NULL,
    Hours           DECIMAL(6,2)  NOT NULL DEFAULT 0,
    Amount          DECIMAL(14,2) NOT NULL,
    AllocationBasis VARCHAR(6)    NOT NULL,
    PRIMARY KEY (EmploymentID, PeriodStart, PropertyID),
    CONSTRAINT fk_pline_payslip FOREIGN KEY (EmploymentID, PeriodStart) REFERENCES PAYSLIP (EmploymentID, PeriodStart),
    CONSTRAINT fk_pline_employment FOREIGN KEY (EmploymentID, OrgID) REFERENCES EMPLOYMENT (EmploymentID, OrgID),
    CONSTRAINT fk_pline_property FOREIGN KEY (PropertyID, OrgID) REFERENCES PROPERTY (PropertyID, OrgID),   -- I4
    CONSTRAINT chk_pline_basis CHECK (AllocationBasis IN ('HOURS', 'SHARE')),
    CONSTRAINT chk_pline_values CHECK (Hours >= 0 AND Amount >= 0 AND (AllocationBasis = 'SHARE' OR Hours > 0))
);
