-- =====================================================================================
-- hotel_pms_full.sql — builds the whole Assignment 2 database in one run (MySQL 8.0.16 or later).
-- Contents, in order: 01 schema, 02 helpers, 03 constraint triggers, 04 triggers 2.2, 05 sample data,
--                    06 functions 2.4, 07 procedures 2.1, 08 procedures 2.3.
-- It DROPS and recreates the database hotel_pms, so running it again resets all data.
-- =====================================================================================

-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> 01_schema.sql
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

-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> 02_helpers.sql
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

-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> 03_triggers_constraints.sql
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

-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> 04_triggers_2_2.sql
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

-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> 05_sample_data.sql
-- =====================================================================================
-- Part 1.2 — Sample data (at least 5 meaningful rows in every one of the 51 tables)
--
-- The data tells one consistent story. Saigon Riverside Hospitality runs two properties; four
-- smaller organizations run one each. The main hotel, Riverside Saigon Hotel, is on business
-- date 5 Dec 2026: the Smiths are in house, Mr Kim checked out yesterday, a family arrives today,
-- two future bookings are on the books and one Expedia booking was cancelled and refunded.
--
-- The script is written in time order and goes through every trigger: business dates are rolled
-- forward the way Night Audit would roll them, check-ins happen as updates, and balances,
-- tax amounts, statuses and stock levels are computed by the triggers, never typed in.
-- =====================================================================================
USE hotel_pms;
SET NAMES utf8mb4;

-- ---------------------------------------------------------------- A. Platform and tenancy
INSERT INTO SUBSCRIPTION_PLAN (PlanID, PlanName, MaxProperties, MaxUnits, MonthlyFee, CurrencyCode, IsActive) VALUES
(1, 'Starter',      1,   20,   49.00, 'USD', TRUE),
(2, 'Growth',       3,   80,  149.00, 'USD', TRUE),
(3, 'Pro',         10,  400,  399.00, 'USD', TRUE),
(4, 'Enterprise',  50, 3000, 1299.00, 'USD', TRUE),
(5, 'Legacy Basic', 1,   15,   29.00, 'USD', FALSE);

INSERT INTO PERSON (PersonID, FirstName, MiddleName, LastName, DateOfBirth, Gender, NationalityCode, Street, Ward, City, Province, Country) VALUES
( 1, 'Khoa',    'Minh',  'Trần',   '1979-04-12', 'MALE',   'VN', '18 Tôn Đức Thắng', 'Bến Nghé', 'Hồ Chí Minh', 'Hồ Chí Minh', 'Viet Nam'),
( 2, 'Lan',     'Thị',   'Nguyễn', '1985-08-30', 'FEMALE', 'VN', '45 Trần Phú', 'Minh An', 'Hội An', 'Quảng Nam', 'Viet Nam'),
( 3, 'Nam',     'Hoàng', 'Lê',     '1990-01-05', 'MALE',   'VN', '12 Trần Hưng Đạo', 'Phường 10', 'Đà Lạt', 'Lâm Đồng', 'Viet Nam'),
( 4, 'Bảo',     'Quốc',  'Phạm',   '1975-11-21', 'MALE',   'VN', '3 Hạ Long', 'Bãi Cháy', 'Hạ Long', 'Quảng Ninh', 'Viet Nam'),
( 5, 'Hà',      'Thanh', 'Võ',     '1988-06-17', 'FEMALE', 'VN', '9 Hai Bà Trưng', 'Tân An', 'Cần Thơ', 'Cần Thơ', 'Viet Nam'),
( 6, 'Trang',   'Thu',   'Đặng',   '1992-03-08', 'FEMALE', 'VN', '210 Nguyễn Trãi', 'Phường 3', 'Hồ Chí Minh', 'Hồ Chí Minh', 'Viet Nam'),
( 7, 'Long',    'Văn',   'Bùi',    '1998-12-02', 'MALE',   'VN', '77 Lê Văn Sỹ', 'Phường 13', 'Hồ Chí Minh', 'Hồ Chí Minh', 'Viet Nam'),
( 8, 'Linh',    'Mỹ',    'Hoàng',  '1987-09-14', 'FEMALE', 'VN', '5 Cách Mạng Tháng 8', 'Phường 5', 'Hồ Chí Minh', 'Hồ Chí Minh', 'Viet Nam'),
( 9, 'Anh',     'Đức',   'Vũ',     '1995-05-25', 'MALE',   'VN', '1 Võ Văn Ngân', 'Linh Chiểu', 'Thủ Đức', 'Hồ Chí Minh', 'Viet Nam'),
(10, 'Huy',     'Quang', 'Đinh',   '1996-07-19', 'MALE',   'VN', '33 Phan Xích Long', 'Phường 2', 'Hồ Chí Minh', 'Hồ Chí Minh', 'Viet Nam'),
(11, 'Hoa',     'Thị',   'Ngô',    '1983-02-27', 'FEMALE', 'VN', '120 Âu Cơ', 'Phường 9', 'Hồ Chí Minh', 'Hồ Chí Minh', 'Viet Nam'),
(12, 'Tuấn',    'Minh',  'Đỗ',     '1999-10-03', 'MALE',   'VN', '58 Bùi Viện', 'Phạm Ngũ Lão', 'Hồ Chí Minh', 'Hồ Chí Minh', 'Viet Nam'),
(13, 'Đức',     'Văn',   'Phan',   '2000-04-11', 'MALE',   'VN', '22 Lê Lợi', 'Minh An', 'Hội An', 'Quảng Nam', 'Viet Nam'),
(14, 'John',    NULL,    'Smith',  '1980-02-14', 'MALE',   'GB', '14 Baker Street', NULL, 'London', 'Greater London', 'United Kingdom'),
(15, 'Emma',    NULL,    'Smith',  '1982-07-09', 'FEMALE', 'GB', '14 Baker Street', NULL, 'London', 'Greater London', 'United Kingdom'),
(16, 'Min-jun', NULL,    'Kim',    '1991-03-30', 'MALE',   'KR', '25 Teheran-ro', 'Gangnam-gu', 'Seoul', 'Seoul', 'South Korea'),
(17, 'Yuki',    NULL,    'Sato',   '1994-12-12', 'FEMALE', 'JP', '3-1 Marunouchi', 'Chiyoda', 'Tokyo', 'Tokyo', 'Japan'),
(18, 'An',      'Văn',   'Nguyễn', '1984-09-01', 'MALE',   'VN', '88 Đồng Khởi', 'Bến Nghé', 'Hồ Chí Minh', 'Hồ Chí Minh', 'Viet Nam'),
(19, 'Bích',    'Thị',   'Trần',   '1986-05-20', 'FEMALE', 'VN', '88 Đồng Khởi', 'Bến Nghé', 'Hồ Chí Minh', 'Hồ Chí Minh', 'Viet Nam'),
(20, 'Maria',   NULL,    'Garcia', '1990-08-08', 'FEMALE', 'ES', 'Calle Mayor 10', NULL, 'Madrid', 'Madrid', 'Spain'),
(21, 'Hùng',    'Văn',   'Lê',     '1978-01-23', 'MALE',   'VN', '17 Duy Tân', 'Dịch Vọng Hậu', 'Hà Nội', 'Hà Nội', 'Viet Nam'),
(22, 'Pierre',  NULL,    'Dubois', '1987-04-04', 'MALE',   'FR', '8 Rue de Rivoli', NULL, 'Paris', 'Île-de-France', 'France'),
(23, 'Gia Bảo', NULL,    'Nguyễn', '2018-06-15', 'MALE',   'VN', '88 Đồng Khởi', 'Bến Nghé', 'Hồ Chí Minh', 'Hồ Chí Minh', 'Viet Nam'),
(24, 'Tâm',     'Thanh', 'Lý',     '1993-11-30', 'FEMALE', 'VN', '40 Võ Thị Sáu', 'Phường 7', 'Vũng Tàu', 'Bà Rịa - Vũng Tàu', 'Viet Nam'),
(25, 'Thư',     'Minh',  'Hà',     '2001-02-18', 'FEMALE', 'VN', '6 Phan Đình Phùng', 'Phường 1', 'Đà Lạt', 'Lâm Đồng', 'Viet Nam');

INSERT INTO PERSON_CONTACT (PersonID, ContactType, ContactValue, IsPrimary) VALUES
( 1, 'EMAIL', 'khoa.tran@riversidehospitality.vn', TRUE), ( 1, 'PHONE', '+84903112233', FALSE),
( 6, 'EMAIL', 'trang.dang@riversidehospitality.vn', TRUE), ( 7, 'ZALO', '0938456789', TRUE),
(14, 'EMAIL', 'john.smith@outlook.com', TRUE), (14, 'PHONE', '+447700900123', FALSE),
(15, 'PHONE', '+447700900456', TRUE), (16, 'EMAIL', 'minjun.kim@gmail.com', TRUE),
(17, 'EMAIL', 'yuki.sato@docomo.ne.jp', TRUE), (18, 'PHONE', '0909123456', TRUE),
(18, 'ZALO', '0909123456', FALSE), (20, 'EMAIL', 'maria.garcia@gmail.com', TRUE),
(21, 'EMAIL', 'hunglv@fpt.com', TRUE), (22, 'EMAIL', 'pierre.dubois@orange.fr', TRUE),
(24, 'PHONE', '0912345678', TRUE), (25, 'PHONE', '0987654321', TRUE);

INSERT INTO IDENTITY_DOCUMENT (PersonID, DocType, DocNumber, IssuingCountry, IssueDate, ExpiryDate) VALUES
( 7, 'NATIONAL_ID', '079098001234', 'VN', '2021-04-10', '2038-12-02'),
(14, 'PASSPORT',    '533812476',    'GB', '2019-05-01', '2029-05-01'),
(15, 'PASSPORT',    '533812477',    'GB', '2019-05-01', '2029-05-01'),
(16, 'PASSPORT',    'M48213957',    'KR', '2022-01-17', '2032-01-17'),
(17, 'PASSPORT',    'TK7720431',    'JP', '2020-09-09', '2030-09-09'),
(18, 'NATIONAL_ID', '079084005678', 'VN', '2021-06-01', '2044-09-01'),
(19, 'NATIONAL_ID', '079186009012', 'VN', '2021-06-01', '2046-05-20'),
(20, 'PASSPORT',    'PAF551203',    'ES', '2021-03-15', '2031-03-15'),
(21, 'NATIONAL_ID', '001078003456', 'VN', '2022-02-20', '2038-01-23'),
(22, 'PASSPORT',    '19FR88231',    'FR', '2019-11-02', '2029-11-02'),
(24, 'NATIONAL_ID', '077193004321', 'VN', '2021-08-08', '2033-11-30');

INSERT INTO USER_ACCOUNT (AccountID, AccountKind, PersonID, LoginEmail, PasswordHash, AccountStatus, MfaEnabled, IsPlatformAdmin,
                          CreatedAt, LastLoginAt, AgentName, AgentType, Vendor) VALUES
( 1, 'PERSON',  1,    'khoa.tran@riversidehospitality.vn',  '$2b$12$K1x9Qm2Lr8Tz0Vb6Hn4cUe', 'ACTIVE', TRUE,  FALSE, '2023-01-02 09:00', '2026-12-05 08:12', NULL, NULL, NULL),
( 2, 'PERSON',  2,    'lan.nguyen@lanternhouse.vn',         '$2b$12$P7d2Zr6Yq1Wm3Ks8Lx5vAb', 'ACTIVE', TRUE,  FALSE, '2024-03-15 10:00', '2026-12-04 21:40', NULL, NULL, NULL),
( 3, 'PERSON',  3,    'nam.le@pinehill.vn',                 '$2b$12$C3v8Bn1Xq7Lp2Rs5Td9eFg', 'ACTIVE', FALSE, FALSE, '2024-07-01 08:30', '2026-11-30 19:02', NULL, NULL, NULL),
( 4, 'PERSON',  4,    'bao.pham@baybreeze.vn',              '$2b$12$H6j4Kl9Mn2Bv7Cx1Zq8wEr', 'ACTIVE', TRUE,  FALSE, '2025-02-10 14:00', '2026-12-01 07:55', NULL, NULL, NULL),
( 5, 'PERSON',  5,    'ha.vo@mekongstays.vn',               '$2b$12$T5y1Ui7Op3As9Df2Gh6jKl', 'ACTIVE', FALSE, FALSE, '2026-11-20 16:20', '2026-12-03 11:11', NULL, NULL, NULL),
( 6, 'PERSON',  6,    'trang.dang@riversidehospitality.vn', '$2b$12$Q9w8Er7Ty6Ui5Op4As3dFg', 'ACTIVE', TRUE,  FALSE, '2023-03-01 08:00', '2026-12-05 07:30', NULL, NULL, NULL),
( 7, 'PERSON',  7,    'long.bui@riversidehospitality.vn',   '$2b$12$Z1x2Cv3Bn4Mm5Lk6Jh7gFd', 'ACTIVE', FALSE, FALSE, '2024-06-01 08:00', '2026-12-05 06:55', NULL, NULL, NULL),
( 8, 'PERSON',  8,    'linh.hoang@riversidehospitality.vn', '$2b$12$A1s2Dd3Ff4Gg5Hh6Jj7kLl', 'ACTIVE', FALSE, FALSE, '2023-01-05 08:00', '2026-12-05 07:02', NULL, NULL, NULL),
( 9, 'PERSON',  9,    'anh.vu@hotelplatform.vn',            '$2b$12$M9n8Bb7Vv6Cc5Xx4Zz3aSd', 'ACTIVE', TRUE,  TRUE,  '2022-10-01 09:00', '2026-12-05 09:30', NULL, NULL, NULL),
(10, 'PERSON', 10,    'huy.dinh@riversidehospitality.vn',   '$2b$12$R4t5Yy6Uu7Ii8Oo9Pp0qWe', 'LOCKED', FALSE, FALSE, '2023-05-01 08:00', '2025-08-31 17:45', NULL, NULL, NULL),
(11, 'SERVICE', NULL, 'channel.manager@integrations.hotelplatform.vn', '$2b$12$apikeyhashCM0001xxxxxx', 'ACTIVE', FALSE, FALSE, '2024-01-15 10:00', '2026-12-05 09:41', 'SiteMinder Channel Manager', 'CHANNEL_MANAGER', 'SiteMinder'),
(12, 'SERVICE', NULL, 'night.audit@system.hotelplatform.vn',  '$2b$12$apikeyhashNA0001xxxxxx', 'ACTIVE', FALSE, FALSE, '2023-01-02 09:00', '2026-12-04 23:55', 'Night Audit', 'NIGHT_AUDIT', 'Hotel Platform'),
(13, 'SERVICE', NULL, 'auto.assign@system.hotelplatform.vn',  '$2b$12$apikeyhashAA0001xxxxxx', 'ACTIVE', FALSE, FALSE, '2025-06-01 09:00', '2026-12-05 02:00', 'Auto Room Assign', 'AUTO_ASSIGN', 'Hotel Platform'),
(14, 'SERVICE', NULL, 'booking.engine@system.hotelplatform.vn', '$2b$12$apikeyhashBE0001xxxxxx', 'ACTIVE', FALSE, FALSE, '2023-01-02 09:00', '2026-12-05 10:15', 'Direct Booking Engine', 'BOOKING_ENGINE', 'Hotel Platform'),
(15, 'SERVICE', NULL, 'skybar.pos@integrations.hotelplatform.vn', '$2b$12$apikeyhashPOS001xxxxxx', 'ACTIVE', FALSE, FALSE, '2024-11-01 09:00', '2026-12-04 22:01', 'Sky Bar POS', 'POS', 'iPOS.vn'),
(16, 'PERSON', 13,    'duc.phan@lanternhouse.vn',           '$2b$12$W2e3Rr4Tt5Yy6Uu7Ii8oPp', 'ACTIVE', FALSE, FALSE, '2025-01-10 08:00', '2026-12-05 07:45', NULL, NULL, NULL),
(17, 'PERSON', 11,    'hoa.ngo@riversidehospitality.vn',    '$2b$12$E3r4Tt5Yy6Uu7Ii8Oo9pAa', 'ACTIVE', FALSE, FALSE, '2025-04-01 08:00', '2026-12-05 07:01', NULL, NULL, NULL),
(18, 'PERSON', 16,    'minjun.kim@gmail.com',               '$2b$12$G4h5Jj6Kk7Ll8Zz9Xx0cVv', 'ACTIVE', FALSE, FALSE, '2026-11-18 20:35', '2026-12-05 09:58', NULL, NULL, NULL),
(19, 'PERSON', 14,    'john.smith@outlook.com',             '$2b$12$B5n6Mm7Qq8Ww9Ee0Rr1tYy', 'ACTIVE', FALSE, FALSE, '2026-12-03 17:00', '2026-12-04 08:55', NULL, NULL, NULL),
(20, 'PERSON', 15,    'emma.smith@outlook.com',             '$2b$12$N6m7Qq8Ww9Ee0Rr1Tt2yUu', 'ACTIVE', FALSE, FALSE, '2026-12-03 17:05', '2026-12-05 11:58', NULL, NULL, NULL),
(21, 'PERSON', 12,    'tuan.do@riversidehospitality.vn',    '$2b$12$L7k8Jj9Hh0Gg1Ff2Dd3sAa', 'ACTIVE', FALSE, FALSE, '2024-11-01 08:00', '2026-12-05 12:40', NULL, NULL, NULL);
INSERT INTO USER_ACCOUNT (AccountID, AccountKind, PersonID, LoginEmail, PasswordHash, AccountStatus, CreatedAt, LastLoginAt) VALUES
(22, 'PERSON', 24, 'tam.ly@yahoo.com', '$2b$12$S8d9Ff0Gg1Hh2Jj3Kk4lZz', 'ACTIVE', '2026-11-23 10:00', '2026-11-23 10:05');

INSERT INTO ORGANIZATION (OrgID, OrgName, LegalName, TaxCode, Email, Phone, HO_Street, HO_Ward, HO_City, HO_Province, HO_Country, Status, OwnerAccountID) VALUES
(1, 'Saigon Riverside Hospitality', 'Công ty TNHH Khách sạn Saigon Riverside', '0312345678', 'contact@riversidehospitality.vn', '+842838221188', '18 Tôn Đức Thắng', 'Bến Nghé', 'Hồ Chí Minh', 'Hồ Chí Minh', 'Viet Nam', 'ACTIVE', 1),
(2, 'Hoi An Heritage Homestays',    'Hộ kinh doanh Lantern House Hội An',       '4001234567', 'hello@lanternhouse.vn',          '+842353861234', '45 Trần Phú', 'Minh An', 'Hội An', 'Quảng Nam', 'Viet Nam', 'ACTIVE', 2),
(3, 'Da Lat Pine Hostels',          'Công ty TNHH Pine Hill Đà Lạt',            '5801234567', 'stay@pinehill.vn',               '+842633822345', '12 Trần Hưng Đạo', 'Phường 10', 'Đà Lạt', 'Lâm Đồng', 'Viet Nam', 'ACTIVE', 3),
(4, 'Ha Long Bay Villas',           'Công ty Cổ phần Biệt thự Vịnh Hạ Long',    '5701234567', 'reservations@baybreeze.vn',      '+842033846789', '3 Hạ Long', 'Bãi Cháy', 'Hạ Long', 'Quảng Ninh', 'Viet Nam', 'ACTIVE', 4),
(5, 'Mekong Stays',                 'Công ty Cổ phần Mekong Stays',             '1801234567', 'hi@mekongstays.vn',              '+842923812345', '9 Hai Bà Trưng', 'Tân An', 'Cần Thơ', 'Cần Thơ', 'Viet Nam', 'ACTIVE', 5);

INSERT INTO SUBSCRIPTION (OrgID, StartDate, EndDate, PlanID, BillingCycle, AgreedMonthlyFee, Status) VALUES
(1, '2023-01-02', '2024-01-01', 1, 'MONTHLY',  49.00, 'CANCELLED'),   -- upgraded when the resort opened
(1, '2024-01-01', NULL,         2, 'YEARLY',  129.00, 'ACTIVE'),      -- yearly discount on Growth
(2, '2024-03-15', NULL,         1, 'MONTHLY',  49.00, 'ACTIVE'),
(3, '2024-07-01', NULL,         1, 'MONTHLY',  49.00, 'PAST_DUE'),
(4, '2025-02-10', NULL,         3, 'YEARLY',  349.00, 'ACTIVE'),
(5, '2026-11-20', NULL,         2, 'MONTHLY',   0.00, 'TRIAL');

INSERT INTO PROPERTY (PropertyID, OrgID, PropertyCode, PropertyName, PropertyType, Description, Street, Ward, City, Province, Email, Phone, BusinessDate) VALUES
(1, 1, 'RSG', 'Riverside Saigon Hotel', 'HOTEL', '4-star riverside hotel with a rooftop pool and Sky Bar', '18 Tôn Đức Thắng', 'Bến Nghé', 'Hồ Chí Minh', 'Hồ Chí Minh', 'frontdesk@riversidesaigon.vn', '+842838221199', '2026-11-01'),
(2, 1, 'RVT', 'Riverside Vung Tau Resort', 'RESORT', 'Beachfront pool villas with a private beach club', '2 Thùy Vân', 'Thắng Tam', 'Vũng Tàu', 'Bà Rịa - Vũng Tàu', 'resort@riversidevungtau.vn', '+842543852211', '2026-11-01'),
(3, 2, 'LHA', 'Lantern House Hoi An', 'HOMESTAY', 'Family-run homestay in the old town', '45 Trần Phú', 'Minh An', 'Hội An', 'Quảng Nam', 'hello@lanternhouse.vn', '+842353861234', '2026-10-10'),
(4, 3, 'PHD', 'Pine Hill Hostel Da Lat', 'HOSTEL', 'Backpacker hostel among the pines', '12 Trần Hưng Đạo', 'Phường 10', 'Đà Lạt', 'Lâm Đồng', 'stay@pinehill.vn', '+842633822345', '2026-12-05'),
(5, 4, 'BBH', 'Bay Breeze Villa Ha Long', 'VILLA', 'Hillside villa overlooking Ha Long Bay', '3 Hạ Long', 'Bãi Cháy', 'Hạ Long', 'Quảng Ninh', 'reservations@baybreeze.vn', '+842033846789', '2026-12-05'),
(6, 5, 'MCT', 'Can Tho Riverside Apartments', 'APARTMENT', 'Serviced apartments by Ninh Kieu wharf', '9 Hai Bà Trưng', 'Tân An', 'Cần Thơ', 'Cần Thơ', 'hi@mekongstays.vn', '+842923812345', '2026-12-05');

-- ---------------------------------------------------------------- B. People, accounts and access
INSERT INTO GUEST (PersonID, GuestNo, PreferredLanguage, AccessibilityNeeds, AccessibilityConsentAt, MarketingConsent) VALUES
( 7, 'G2026-0007', 'vi', NULL, NULL, FALSE),
(14, 'G2026-0014', 'en', NULL, NULL, TRUE),
(15, 'G2026-0015', 'en', NULL, NULL, FALSE),
(16, 'G2026-0016', 'ko', NULL, NULL, TRUE),
(17, 'G2026-0017', 'ja', 'Mild mobility impairment: low floor or lift access, no bathtub', '2026-11-29 14:25', FALSE),
(18, 'G2026-0018', 'vi', NULL, NULL, TRUE),
(19, 'G2026-0019', 'vi', NULL, NULL, FALSE),
(20, 'G2026-0020', 'es', NULL, NULL, FALSE),
(21, 'G2026-0021', 'vi', NULL, NULL, FALSE),
(22, 'G2026-0022', 'fr', NULL, NULL, TRUE),
(23, 'G2026-0023', 'vi', NULL, NULL, FALSE),
(24, 'G2026-0024', 'vi', NULL, NULL, TRUE),
(25, 'G2026-0025', 'vi', NULL, NULL, FALSE);

INSERT INTO EMPLOYEE (PersonID, PersonalTaxCode, SocialInsuranceNo, EmergencyName, EmergencyRelationship, EmergencyPhone) VALUES
( 6, '8012345671', '7912345601', 'Đặng Văn Hải', 'Father',  '0903456781'),
( 7, '8012345672', '7912345602', 'Bùi Thị Mai',  'Mother',  '0903456782'),
( 8, '8012345673', '7912345603', 'Trần Quốc Việt', 'Husband', '0903456783'),
(10, '8012345674', '7912345604', NULL, NULL, NULL),
(11, '8012345675', '7912345605', 'Lê Văn Phúc', 'Husband', '0903456785'),
(12, '8012345676', '7912345606', 'Đỗ Thị Thảo', 'Sister',  '0903456786'),
(13, '8012345677', '4912345607', 'Phan Thị Hiền', 'Mother', '0905456787');

INSERT INTO EMPLOYMENT (EmploymentID, PersonID, OrgID, StaffNo, JobTitle, Department, EmploymentType, StartDate, EndDate) VALUES
(1,  6, 1, 'SRH-001', 'Front Office Manager',    'FRONT_OFFICE', 'FULL_TIME', '2023-03-01', NULL),
(2,  7, 1, 'SRH-014', 'Receptionist',            'FRONT_OFFICE', 'FULL_TIME', '2024-06-01', NULL),
(3,  8, 1, 'SRH-007', 'Housekeeping Supervisor', 'HOUSEKEEPING', 'FULL_TIME', '2022-09-15', NULL),
(4, 11, 1, 'SRH-021', 'Room Attendant',          'HOUSEKEEPING', 'PART_TIME', '2025-04-01', NULL),
(5, 12, 1, 'SRH-025', 'Bartender',               'F_AND_B',      'PART_TIME', '2024-11-01', NULL),
(6, 13, 2, 'HAH-002', 'Receptionist',            'FRONT_OFFICE', 'FULL_TIME', '2025-01-10', NULL),
(7, 10, 1, 'SRH-011', 'Receptionist',            'FRONT_OFFICE', 'FULL_TIME', '2023-05-01', '2025-08-31');

INSERT INTO PRIVILEGE (PrivilegeID, PrivilegeCode, PrivilegeName, Module, Description) VALUES
( 1, 'FOLIO_POST',          'Post folio transactions',       'BILLING',      'Post charges, payments, refunds and adjustments'),
( 2, 'FOLIO_VOID',          'Void folio transactions',       'BILLING',      'Void a line before Night Audit closes its day'),
( 3, 'FOLIO_REOPEN',        'Reopen a closed folio',         'BILLING',      NULL),
( 4, 'RESERVATION_EDIT',    'Create and edit reservations',  'RESERVATIONS', NULL),
( 5, 'LATE_ENTRY',          'Record a late-entry booking',   'RESERVATIONS', 'Record a booking after its arrival date'),
( 6, 'LATE_ENTRY_APPROVE',  'Approve a late entry',          'RESERVATIONS', NULL),
( 7, 'STATUS_REVERT',       'Revert a reservation status',   'RESERVATIONS', 'Undo check-in, check-out, cancellation or no-show'),
( 8, 'ACCESS_MANAGE',       'Manage user access',            'ADMIN',        NULL),
( 9, 'GUEST_PII_VIEW',      'View guest personal data',      'GUESTS',       'Identity documents and accessibility needs'),
(10, 'ROOM_ASSIGN',         'Assign rooms',                  'FRONT_DESK',   NULL),
(11, 'HOUSEKEEPING_MANAGE', 'Manage housekeeping tasks',     'HOUSEKEEPING', NULL),
(12, 'HOUSEKEEPING_UPDATE', 'Update own housekeeping tasks', 'HOUSEKEEPING', NULL),
(13, 'SHIFT_APPROVE',       'Approve work shifts',           'STAFF',        NULL),
(14, 'RATE_MANAGE',         'Manage rates and restrictions', 'RATES',        NULL),
(15, 'NIGHT_AUDIT_RUN',     'Run Night Audit',               'FRONT_DESK',   NULL),
(16, 'REPORT_VIEW',         'View reports',                  'ADMIN',        NULL);

INSERT INTO ROLE (RoleID, OrgID, RoleName, Description, GrantScope) VALUES
(1, NULL, 'Front Desk Agent',        'Check-in, check-out, posting',                 'PROPERTY'),
(2, NULL, 'Front Office Manager',    'Front desk plus voids, approvals and access',  'PROPERTY'),
(3, NULL, 'Housekeeping Supervisor', 'Plans and checks housekeeping',                'PROPERTY'),
(4, NULL, 'Revenue Manager',         'Rates and reports for every property',         'ORGANIZATION'),
(5, NULL, 'Channel Integration',     'For channel managers and booking engines',     'PROPERTY'),
(6, NULL, 'Night Audit Agent',       'Posts room charges and rolls the business date', 'PROPERTY'),
(7, NULL, 'Room Attendant',          'Updates own cleaning tasks',                   'PROPERTY'),
(8, 1,    'POS Terminal',            'Sky Bar point of sale',                        'PROPERTY');

INSERT INTO ROLE_PRIVILEGE (RoleID, PrivilegeID) VALUES
(1, 1), (1, 4), (1, 5), (1, 9), (1, 10),
(2, 1), (2, 2), (2, 3), (2, 4), (2, 5), (2, 6), (2, 7), (2, 8), (2, 9), (2, 10), (2, 13), (2, 16),
(3, 11), (3, 12), (3, 13),
(4, 14), (4, 16),
(5, 1), (5, 4), (5, 10),
(6, 1), (6, 15),
(7, 12),
(8, 1);

INSERT INTO ACCESS_GRANT (GrantID, AccountID, RoleID, OrgID, PropertyID, ValidFrom, ValidTo, GrantedAt, GrantedByAccountID) VALUES
( 1,  6, 2, 1, 1,    '2023-03-01 00:00', NULL,                 '2023-03-01 08:05', 1),
( 2,  6, 4, 1, NULL, '2025-01-01 00:00', NULL,                 '2024-12-20 10:00', 1),
( 3,  7, 1, 1, 1,    '2024-06-01 00:00', NULL,                 '2024-06-01 08:10', 6),
( 4,  8, 3, 1, 1,    '2023-01-05 00:00', NULL,                 '2023-01-05 08:10', 1),
( 5,  8, 3, 1, 2,    '2025-01-01 00:00', NULL,                 '2024-12-28 09:00', 1),
( 6, 10, 1, 1, 1,    '2023-05-01 00:00', '2025-08-31 23:59',   '2023-05-01 08:10', 6),
( 7, 11, 5, 1, 1,    '2024-01-15 00:00', NULL,                 '2024-01-15 10:05', 1),
( 8, 12, 6, 1, 1,    '2023-01-02 00:00', NULL,                 '2023-01-02 09:05', 1),
( 9, 13, 5, 1, 1,    '2025-06-01 00:00', NULL,                 '2025-06-01 09:05', 1),
(10, 14, 5, 1, 1,    '2023-01-02 00:00', NULL,                 '2023-01-02 09:06', 1),
(11, 15, 8, 1, 1,    '2024-11-01 00:00', NULL,                 '2024-11-01 09:05', 6),
(12, 17, 7, 1, 1,    '2025-04-01 00:00', NULL,                 '2025-04-01 08:05', 8),
(13, 16, 1, 2, 3,    '2025-01-10 00:00', NULL,                 '2025-01-10 08:05', 2),
(14, 12, 6, 1, 2,    '2023-01-02 00:00', NULL,                 '2023-01-02 09:07', 1);

-- ---------------------------------------------------------------- C. Inventory and offerings
INSERT INTO ACCOMMODATION_TYPE (TypeID, PropertyID, TypeCode, TypeName, Description, Category, BedConfiguration, SizeSqm,
                                BaseOccupancy, MaxAdults, MaxChildren, MaxOccupancy) VALUES
(1, 1, 'SUP', 'Superior Twin',            'City view, two single beds',            'PRIVATE_ROOM', '2 single',         25.0, 2, 2, 1, 3),
(2, 1, 'DLX', 'Deluxe Double River View', 'Saigon River view, rain shower',        'PRIVATE_ROOM', '1 king',           32.0, 2, 2, 1, 3),
(3, 1, 'FAM', 'Family Suite',             'Two rooms, bathtub, sofa bed',          'SUITE',        '1 king + 1 sofa bed', 55.0, 3, 4, 2, 5),
(4, 2, 'VIL', 'Ocean Pool Villa',         'Private pool, steps from the beach',    'VILLA',        '2 king + 1 twin',  120.0, 4, 6, 3, 8),
(5, 3, 'GDN', 'Garden Double',            'Opens onto the lantern garden',         'PRIVATE_ROOM', '1 queen',          22.0, 2, 2, 1, 3),
(6, 4, 'DRM', 'Mixed Dorm Bed',           'Bed in an 8-bed dorm with locker',      'DORM_BED',     '1 bunk bed',        NULL, 1, 1, 0, 1),
(7, 5, 'BVL', 'Bay View Villa',           'Three bedrooms over the bay',           'VILLA',        '3 king',           180.0, 6, 6, 2, 8),
(8, 6, 'APT', 'One-bedroom Apartment',    'Kitchenette, river view',               'APARTMENT',    '1 queen',           45.0, 2, 2, 1, 3);

INSERT INTO ACCOMMODATION_UNIT (UnitID, PropertyID, TypeID, UnitNo, FloorNo, Wing, HousekeepingCondition, IsActive) VALUES
( 1, 1, 1, '205', 2, 'City',  'CLEAN', TRUE),
( 2, 1, 1, '206', 2, 'City',  'CLEAN', TRUE),
( 3, 1, 2, '301', 3, 'River', 'CLEAN', TRUE),
( 4, 1, 2, '302', 3, 'River', 'CLEAN', TRUE),
( 5, 1, 2, '303', 3, 'River', 'CLEAN', TRUE),
( 6, 1, 2, '304', 3, 'River', 'CLEAN', TRUE),
( 7, 1, 3, '501', 5, 'River', 'CLEAN', TRUE),
( 8, 2, 4, 'V01', 0, 'Beach', 'CLEAN', TRUE),
( 9, 2, 4, 'V02', 0, 'Beach', 'CLEAN', TRUE),
(10, 3, 5, 'L1',  1, NULL,    'CLEAN', TRUE),
(11, 3, 5, 'L2',  1, NULL,    'CLEAN', TRUE),
(12, 4, 6, 'D1-B1', 1, 'Dorm 1', 'CLEAN', TRUE),
(13, 4, 6, 'D1-B2', 1, 'Dorm 1', 'CLEAN', TRUE),
(14, 5, 7, 'BV1', 0, NULL,    'CLEAN', TRUE),
(15, 6, 8, 'A101', 1, NULL,   'CLEAN', TRUE);

INSERT INTO UNIT_BLOCK (UnitID, StartDate, EndDate, BlockType, Reason, CreatedAt, CreatedByAccountID) VALUES
( 7, '2026-11-01', '2026-11-03', 'OUT_OF_SERVICE', 'Bathroom re-grouting',          '2026-10-25 10:00', 8),
( 9, '2026-12-01', '2026-12-11', 'OUT_OF_SERVICE', 'Private pool pump replacement', '2026-11-28 15:30', 1),
( 4, '2026-12-15', '2026-12-16', 'BLOCKED',        'Travel magazine photo shoot',   '2026-12-01 11:00', 6),
( 2, '2026-12-20', '2026-12-22', 'OUT_OF_SERVICE', 'Air conditioner replacement',   '2026-12-04 16:00', 8),
(11, '2026-12-24', '2026-12-27', 'BLOCKED',        'Owner''s family visit',         '2026-11-15 09:00', 2);

INSERT INTO AMENITY (AmenityID, AmenityName, AmenityKind, Description) VALUES
( 1, 'Air conditioning', 'ROOM_FEATURE', NULL),
( 2, 'River view',       'ROOM_FEATURE', 'Faces the Saigon River'),
( 3, 'Bathtub',          'ROOM_FEATURE', NULL),
( 4, 'Private pool',     'ROOM_FEATURE', NULL),
( 5, 'Free Wi-Fi',       'ROOM_FEATURE', NULL),
( 6, 'Swimming pool',    'FACILITY',     NULL),
( 7, 'Bar',              'FACILITY',     NULL),
( 8, 'Spa',              'FACILITY',     NULL),
( 9, 'Gym',              'FACILITY',     NULL),
(10, 'Beach access',     'FACILITY',     NULL);

INSERT INTO TYPE_AMENITY (TypeID, AmenityID) VALUES
(1, 1), (1, 5), (2, 1), (2, 2), (2, 5), (3, 1), (3, 2), (3, 3), (3, 5), (4, 1), (4, 4), (4, 5), (5, 1), (6, 5), (7, 4), (8, 1);

INSERT INTO OFFERING (OfferingID, OrgID, PropertyID, OfferingCode, OfferingName, Description, OfferingKind, IsActive) VALUES
( 1, 1, 1,    'POOL-RT',     'Rooftop Pool',                 'Infinity pool on the 12th floor',      'FACILITY', TRUE),
( 2, 1, 1,    'BAR-SKY',     'Sky Bar',                      'Rooftop cocktail bar',                 'FACILITY', TRUE),
( 3, 1, 1,    'SPA-LOTUS',   'Lotus Spa',                    'Four treatment rooms and a steam room', 'FACILITY', TRUE),
( 4, 1, 1,    'GYM',         'Fitness Center',               NULL,                                   'FACILITY', TRUE),
( 5, 1, 2,    'BEACH-CLUB',  'Beach Club',                   'Private beach with loungers',          'FACILITY', TRUE),
( 6, 1, 1,    'MB-TIGER',    'Tiger Beer 330ml',             'Minibar',                              'ITEM', TRUE),
( 7, 1, NULL, 'BF-VN',       'Vietnamese Breakfast Buffet',  'Served at every property',             'ITEM', TRUE),
( 8, 1, 1,    'TR-AIRPORT',  'Airport Transfer (Tan Son Nhat)', 'Private car, up to 3 guests',       'ITEM', TRUE),
( 9, 1, 1,    'LAUNDRY-KG',  'Laundry (per kg)',             NULL,                                   'ITEM', TRUE),
(10, 1, 1,    'SPA-AROMA60', 'Aroma Massage 60 min',         NULL,                                   'ITEM', TRUE),
(11, 1, 1,    'CK-SUNSET',   'Saigon Sunset Cocktail',       'Signature Sky Bar cocktail',           'ITEM', TRUE),
(12, 1, NULL, 'WATER-500',   'Bottled Water 500ml',          NULL,                                   'ITEM', TRUE),
(13, 1, 2,    'BEACH-PASS',  'Beach Club Day Pass',          'Lounger, towel and one drink',         'ITEM', TRUE),
(14, 2, 3,    'LANTERN-CLASS', 'Lantern-making Class',       'Two hours with a local artisan',       'ITEM', TRUE),
(15, 1, 1,    'MB-COKE',     'Coca-Cola 330ml',              'Minibar (discontinued)',               'ITEM', FALSE);

INSERT INTO PRODUCT_SERVICE (OfferingID, OrgID, SKU, ItemType, Category, UnitPrice, IsAddOn, TrackStock, StockQuantity, ReorderThreshold) VALUES
( 6, 1, 'SKU-MB-001',  'PRODUCT', 'MINIBAR',   45000, FALSE, TRUE,  48, 12),
( 7, 1, 'SKU-FB-010',  'SERVICE', 'FOOD',     150000, TRUE,  FALSE, NULL, NULL),
( 8, 1, 'SKU-TR-001',  'SERVICE', 'TRANSPORT', 350000, TRUE, FALSE, NULL, NULL),
( 9, 1, 'SKU-LD-001',  'SERVICE', 'LAUNDRY',   60000, FALSE, FALSE, NULL, NULL),
(10, 1, 'SKU-SPA-060', 'SERVICE', 'SPA',      650000, TRUE,  FALSE, NULL, NULL),
(11, 1, 'SKU-BAR-101', 'PRODUCT', 'BEVERAGE', 160000, FALSE, FALSE, NULL, NULL),
(12, 1, 'SKU-MB-002',  'PRODUCT', 'BEVERAGE',  20000, FALSE, TRUE, 200, 40),
(13, 1, 'SKU-BC-001',  'SERVICE', 'ENTRY_FEE', 300000, TRUE, FALSE, NULL, NULL),
(14, 2, 'LH-TOUR-01',  'SERVICE', 'TOUR',     250000, TRUE,  FALSE, NULL, NULL),
(15, 1, 'SKU-MB-003',  'PRODUCT', 'MINIBAR',   35000, FALSE, TRUE,   0, 12);

INSERT INTO FACILITY (OfferingID, AmenityID, EntryItemID, Location, Capacity, OpenTime, CloseTime) VALUES
(1,  6, NULL, 'Rooftop, 12th floor',   30, '06:00', '21:00'),
(2,  7, NULL, 'Rooftop, 12th floor',   60, '16:00', '01:00'),
(3,  8, NULL, '3rd floor',              8, '09:00', '22:00'),
(4,  9, NULL, 'Basement B1',           15, NULL,    NULL),
(5, 10,   13, 'Front beach, Thùy Vân', 120, '07:00', '18:00');

INSERT INTO OUTLET_ITEM (FacilityID, ItemID) VALUES
(2, 11), (2, 6), (2, 12), (3, 10), (5, 12), (5, 6);

-- ---------------------------------------------------------------- D. Rates, policies and taxes
INSERT INTO CANCELLATION_POLICY (PolicyID, PropertyID, PolicyName, FreeCancelHours, PenaltyType, PenaltyValue, AppliesToNoShow) VALUES
(1, 1, 'Flexible - 24 hours',     24, 'FIRST_NIGHT',      0, TRUE),
(2, 1, 'Non-refundable',           0, 'PERCENT',        100, TRUE),
(3, 1, 'Corporate - 12 hours',    12, 'NONE',             0, FALSE),
(4, 2, 'Resort - 7 days',        168, 'FIRST_NIGHT',      0, TRUE),
(5, 3, 'Homestay - 48 hours',     48, 'FIXED',       300000, TRUE),
(6, 4, 'Hostel - 24 hours',       24, 'FIRST_NIGHT',      0, TRUE);

INSERT INTO RATE_PLAN (RatePlanID, PropertyID, PlanCode, PublicName, InternalName, Description, IsPublic, PolicyID,
                       BaseRatePlanID, AdjustmentType, AdjustmentValue, IsActive) VALUES
(1, 1, 'BAR',   'Best Available Rate',  'BAR',            'Room only, flexible',                 TRUE,  1, NULL, NULL, NULL, TRUE),
(2, 1, 'NRF',   'Non-refundable Saver', 'NRF -10%',       'Pay now, save 10%',                   TRUE,  2, 1, 'PERCENT', -10, TRUE),
(3, 1, 'BB',    'Bed & Breakfast',      'BAR + 200k',     'Breakfast for every guest included',  TRUE,  1, 1, 'AMOUNT', 200000, TRUE),
(4, 1, 'CORP',  'Corporate Rate',       'CORP -15%',      'Contracted companies only',           FALSE, 3, 1, 'PERCENT', -15, TRUE),
(5, 2, 'RBAR',  'Villa Escape',         'Resort BAR',     'Villa with beach club passes',        TRUE,  4, NULL, NULL, NULL, TRUE),
(6, 3, 'HSTD',  'Homestay Standard',    'Standard',       'Breakfast made by the family',        TRUE,  5, NULL, NULL, NULL, TRUE),
(7, 4, 'HBAR',  'Dorm Bed',             'Hostel BAR',     NULL,                                  TRUE,  6, NULL, NULL, NULL, TRUE);

INSERT INTO RATE_INTERVAL (RatePlanID, StartDate, EndDate, MinLOS, MaxLOS, ClosedToArrival, ClosedToDeparture, StopSell) VALUES
(1, '2026-11-01', '2026-12-19', 1, NULL, FALSE, FALSE, FALSE),
(1, '2026-12-20', '2027-01-05', 2, 14,   FALSE, FALSE, FALSE),   -- holiday peak: at least 2 nights
(2, '2026-12-24', '2026-12-31', 1, NULL, FALSE, FALSE, TRUE),    -- no discounted sales over Christmas
(4, '2026-12-31', '2026-12-31', 1, NULL, TRUE,  FALSE, FALSE),   -- no corporate arrivals on New Year's Eve
(5, '2026-10-01', '2027-03-31', 2, NULL, FALSE, FALSE, FALSE),
(6, '2026-09-01', '2027-02-28', 1, NULL, FALSE, FALSE, FALSE),
(7, '2026-09-01', '2027-02-28', 1, 30,   FALSE, FALSE, FALSE);

INSERT INTO RATE_PRICE (RatePlanID, StartDate, TypeID, PropertyID, NightlyRate, ExtraAdultRate, ExtraChildRate) VALUES
(1, '2026-11-01', 1, 1, 1200000, 400000, 200000),
(1, '2026-11-01', 2, 1, 1600000, 400000, 200000),
(1, '2026-11-01', 3, 1, 2800000, 450000, 250000),
(1, '2026-12-20', 1, 1, 1500000, 450000, 250000),
(1, '2026-12-20', 2, 1, 2000000, 450000, 250000),
(1, '2026-12-20', 3, 1, 3500000, 500000, 300000),
(5, '2026-10-01', 4, 2, 4500000, 600000, 300000),
(6, '2026-09-01', 5, 3,  650000, 200000, 100000),
(7, '2026-09-01', 6, 4,  180000,      0,      0);

INSERT INTO PACKAGE_INCLUSION (RatePlanID, ItemID, PropertyID, Quantity, CalcBasis, PostingRhythm, AllocatedPrice) VALUES
(3,  7, 1, 1, 'PER_PERSON', 'EVERY_NIGHT',   150000),
(3, 12, 1, 2, 'PER_ROOM',   'EVERY_NIGHT',        0),
(4,  9, 1, 2, 'PER_ROOM',   'ONCE_PER_STAY',  120000),
(5, 13, 2, 1, 'PER_PERSON', 'ONCE_PER_STAY',  300000),
(5,  7, 2, 1, 'PER_PERSON', 'EVERY_NIGHT',   150000),
(6, 14, 3, 1, 'PER_ROOM',   'ONCE_PER_STAY',  250000);

INSERT INTO TAX_FEE (TaxID, PropertyID, TaxName, Kind, CalcRule, Rate, IsInclusive, AppliesTo, ValidFrom, ValidTo) VALUES
(1, 1, 'VAT',            'TAX', 'PERCENT',   8, FALSE, 'ALL',   '2025-01-01', NULL),
(2, 1, 'Service charge', 'FEE', 'PERCENT',   5, FALSE, 'ITEMS', '2025-01-01', NULL),
(3, 2, 'VAT',            'TAX', 'PERCENT',   8, FALSE, 'ALL',   '2025-01-01', NULL),
(4, 3, 'VAT',            'TAX', 'PERCENT',   8, TRUE,  'ALL',   '2025-01-01', NULL),
(5, 4, 'VAT',            'TAX', 'PERCENT',   8, TRUE,  'ALL',   '2025-01-01', NULL),
(6, 1, 'VAT',            'TAX', 'PERCENT',  10, FALSE, 'ALL',   '2024-01-01', '2024-12-31');   -- before the 2025 VAT cut

-- ---------------------------------------------------------------- E. Distribution
INSERT INTO BOOKING_SOURCE (SourceID, SourceName, SourceType) VALUES
(1, 'Walk-in', 'WALK_IN'), (2, 'Phone', 'PHONE'), (3, 'Hotel Website', 'WEBSITE'), (4, 'Booking.com', 'OTA'),
(5, 'Agoda', 'OTA'), (6, 'Expedia', 'OTA'), (7, 'Vietravel', 'TRAVEL_AGENT'), (8, 'FPT Software (corporate)', 'CORPORATE');

INSERT INTO PROPERTY_SOURCE (PropertyID, SourceID, CommissionPct, CollectModel, ConnectedOn, IsActive) VALUES
(1, 1,  0.00, 'HOTEL_COLLECT',   '2023-01-02', TRUE),
(1, 2,  0.00, 'HOTEL_COLLECT',   '2023-01-02', TRUE),
(1, 3,  0.00, 'HOTEL_COLLECT',   '2023-01-02', TRUE),
(1, 4, 15.00, 'HOTEL_COLLECT',   '2024-01-15', TRUE),
(1, 5, 18.00, 'HOTEL_COLLECT',   '2024-01-15', TRUE),
(1, 6, 17.00, 'CHANNEL_COLLECT', '2024-03-01', TRUE),
(1, 8,  0.00, 'HOTEL_COLLECT',   '2025-02-01', TRUE),
(1, 7, 10.00, 'HOTEL_COLLECT',   '2024-05-01', FALSE),
(2, 1,  0.00, 'HOTEL_COLLECT',   '2024-01-01', TRUE),
(2, 3,  0.00, 'HOTEL_COLLECT',   '2024-01-01', TRUE),
(2, 4, 15.00, 'HOTEL_COLLECT',   '2024-01-15', TRUE),
(3, 3,  0.00, 'HOTEL_COLLECT',   '2024-03-15', TRUE),
(3, 5, 18.00, 'CHANNEL_COLLECT', '2024-04-01', TRUE),
(4, 1,  0.00, 'HOTEL_COLLECT',   '2024-07-01', TRUE),
(4, 4, 15.00, 'HOTEL_COLLECT',   '2024-07-01', TRUE),
(5, 3,  0.00, 'HOTEL_COLLECT',   '2025-02-10', TRUE),
(6, 3,  0.00, 'HOTEL_COLLECT',   '2026-11-20', TRUE);

-- ---------------------------------------------------------------- E. Reservations (as booked)
INSERT INTO RESERVATION (ReservationID, PropertyID, SourceID, ConfirmationCode, ExternalReservationRef, BookedAt, RecordedAt, EntryMode,
                         ArrivalDate, DepartureDate, EstimatedArrivalTime, SpecialRequest, BookerPersonID, CreatedByAccountID,
                         LateEntryReason, Evidence, ApprovedByAccountID) VALUES
( 1, 1, 4, 'RSG4K7Q2', 'BDC-4410298357', '2026-11-02 09:15', '2026-11-02 09:15', 'LIVE', '2026-12-03', '2026-12-07', '16:00', 'High floor, late check-in around 4 pm', 14, 11, NULL, NULL, NULL),
( 2, 1, 3, 'RSG7M2P9', NULL,             '2026-11-18 20:40', '2026-11-18 20:40', 'LIVE', '2026-12-01', '2026-12-04', '14:00', NULL, 16, 14, NULL, NULL, NULL),
( 3, 1, 2, 'RSG2B8X5', NULL,             '2026-11-25 10:05', '2026-11-25 10:05', 'LIVE', '2026-12-05', '2026-12-08', '15:00', 'Extra bed for a child (8)', 18, 7, NULL, NULL, NULL),
( 4, 1, 5, 'RSG9C3L1', 'AGD-883120045',  '2026-11-29 14:22', '2026-11-29 14:22', 'LIVE', '2026-12-10', '2026-12-13', NULL, 'Lift access please', 17, 11, NULL, NULL, NULL),
( 5, 1, 6, 'RSG5H6T4', 'EXP-72331908',   '2026-11-10 08:00', '2026-11-10 08:00', 'LIVE', '2026-12-08', '2026-12-10', NULL, NULL, 20, 11, NULL, NULL, NULL),
( 6, 1, 3, 'RSG6P2D7', NULL,             '2026-11-27 19:30', '2026-11-27 19:30', 'LIVE', '2026-12-09', '2026-12-11', '20:00', NULL, 22, 14, NULL, NULL, NULL),
( 7, 1, 8, 'RSG3N1W8', 'FPT-PO-2026-1187', '2026-11-30 11:00', '2026-11-30 11:00', 'LIVE', '2026-12-04', '2026-12-06', '12:00', 'River view on the second night if possible', 21, 6, NULL, NULL, NULL),
( 8, 2, 1, 'RVT8L4E6', NULL,             '2026-11-20 13:30', '2026-11-23 09:10', 'LATE_ENTRY', '2026-11-20', '2026-11-22', NULL, NULL, 24, 8,
     'Front desk system was down on 20 Nov; booking recorded from the paper log', 'PAPER_LOG', 1),
( 9, 3, 5, 'LHA1Q9Z3', 'AGD-882004117',  '2026-09-20 21:10', '2026-09-20 21:10', 'LIVE', '2026-10-10', '2026-10-12', '14:00', NULL, 7, 16, NULL, NULL, NULL),
(10, 4, 4, 'PHD5T2M8', 'BDC-4409912230', '2026-11-01 17:45', '2026-11-01 17:45', 'LIVE', '2026-11-15', '2026-11-17', NULL, NULL, 25, 3, NULL, NULL, NULL);

-- every booking starts with a CONFIRMED event (EventNo is numbered by the trigger)
INSERT INTO RESERVATION_STATUS_EVENT (ReservationID, EventNo, NewStatus, EffectiveAt, RecordedAt, Reason, RecordedByAccountID) VALUES
( 1, 0, 'CONFIRMED', '2026-11-02 09:15', '2026-11-02 09:15', 'Imported from Booking.com', 11),
( 2, 0, 'CONFIRMED', '2026-11-18 20:40', '2026-11-18 20:40', NULL, 14),
( 3, 0, 'CONFIRMED', '2026-11-25 10:05', '2026-11-25 10:05', 'Phone booking, deposit by card', 7),
( 4, 0, 'CONFIRMED', '2026-11-29 14:22', '2026-11-29 14:22', 'Imported from Agoda', 11),
( 5, 0, 'CONFIRMED', '2026-11-10 08:00', '2026-11-10 08:00', 'Imported from Expedia', 11),
( 6, 0, 'CONFIRMED', '2026-11-27 19:30', '2026-11-27 19:30', NULL, 14),
( 7, 0, 'CONFIRMED', '2026-11-30 11:00', '2026-11-30 11:00', 'Corporate PO FPT-PO-2026-1187', 6),
( 8, 0, 'CONFIRMED', '2026-11-20 13:30', '2026-11-23 09:10', 'Late entry from the paper log', 8),
( 9, 0, 'CONFIRMED', '2026-09-20 21:10', '2026-09-20 21:10', NULL, 16),
(10, 0, 'CONFIRMED', '2026-11-01 17:45', '2026-11-01 17:45', NULL, 3);

INSERT INTO RESERVATION_ROOM (ReservationID, RoomLineNo, Adults, Children) VALUES
(1, 1, 2, 0), (2, 1, 1, 0), (3, 1, 2, 1), (4, 1, 1, 0), (5, 1, 2, 0), (6, 1, 1, 0), (7, 1, 1, 0), (8, 1, 2, 0), (9, 1, 1, 0), (10, 1, 1, 0);

INSERT INTO STAY_SEGMENT (ReservationID, RoomLineNo, SegmentNo, PropertyID, TypeID, RatePlanID, StartDate, EndDate) VALUES
( 1, 1, 1, 1, 2, 3, '2026-12-03', '2026-12-07'),
( 2, 1, 1, 1, 1, 1, '2026-12-01', '2026-12-04'),
( 3, 1, 1, 1, 3, 1, '2026-12-05', '2026-12-08'),
( 4, 1, 1, 1, 2, 2, '2026-12-10', '2026-12-13'),
( 5, 1, 1, 1, 2, 1, '2026-12-08', '2026-12-10'),
( 6, 1, 1, 1, 2, 1, '2026-12-09', '2026-12-11'),
( 7, 1, 1, 1, 1, 4, '2026-12-04', '2026-12-05'),   -- split stay: Superior first night ...
( 7, 1, 2, 1, 2, 4, '2026-12-05', '2026-12-06'),   -- ... then Deluxe River View
( 8, 1, 1, 2, 4, 5, '2026-11-20', '2026-11-22'),
( 9, 1, 1, 3, 5, 6, '2026-10-10', '2026-10-12'),
(10, 1, 1, 4, 6, 7, '2026-11-15', '2026-11-17');

-- Room assignments (each one passes trigger 2.2.1). Booking 5 held unit 303 until it was cancelled on
-- 25 Nov; only after that could unit 303 go to booking 6.
INSERT INTO ROOM_ASSIGNMENT (ReservationID, RoomLineNo, FromDate, ToDate, PropertyID, UnitID, AssignmentType, MoveReason, IsLocked, AssignedAt, AssignedByAccountID) VALUES
( 9, 1, '2026-10-10', '2026-10-12', 3, 10, 'INITIAL', NULL, FALSE, '2026-10-09 18:00', 16),
(10, 1, '2026-11-15', '2026-11-17', 4, 12, 'INITIAL', NULL, FALSE, '2026-11-14 20:00', 3),
( 8, 1, '2026-11-20', '2026-11-22', 2,  8, 'INITIAL', NULL, FALSE, '2026-11-23 09:11', 8),
( 5, 1, '2026-12-08', '2026-12-10', 1,  5, 'INITIAL', NULL, FALSE, '2026-11-10 08:01', 13);

INSERT INTO RESERVATION_STATUS_EVENT (ReservationID, EventNo, NewStatus, EffectiveAt, RecordedAt, Reason, RecordedByAccountID) VALUES
(5, 0, 'CANCELLED', '2026-11-25 16:45', '2026-11-25 16:45', 'Guest cancelled on Expedia inside the free period', 11);

INSERT INTO ROOM_ASSIGNMENT (ReservationID, RoomLineNo, FromDate, ToDate, PropertyID, UnitID, AssignmentType, MoveReason, IsLocked, AssignedAt, AssignedByAccountID) VALUES
( 2, 1, '2026-12-01', '2026-12-04', 1, 1, 'INITIAL', NULL,         FALSE, '2026-11-30 02:00', 13),
( 1, 1, '2026-12-03', '2026-12-07', 1, 3, 'INITIAL', NULL,         FALSE, '2026-12-02 02:00', 13),
( 7, 1, '2026-12-04', '2026-12-05', 1, 2, 'INITIAL', NULL,         FALSE, '2026-12-03 02:00', 13),
( 7, 1, '2026-12-05', '2026-12-06', 1, 6, 'MOVE',    'SPLIT_STAY', FALSE, '2026-12-03 02:00', 13),
( 3, 1, '2026-12-05', '2026-12-08', 1, 7, 'INITIAL', NULL,         TRUE,  '2026-11-25 10:10', 7),
( 6, 1, '2026-12-09', '2026-12-11', 1, 5, 'INITIAL', NULL,         FALSE, '2026-11-28 02:00', 13),
( 4, 1, '2026-12-10', '2026-12-13', 1, 4, 'INITIAL', NULL,         FALSE, '2026-11-30 02:00', 13);

INSERT INTO RESERVATION_GUEST (ReservationID, GuestPersonID, RoomLineNo, DocType, DocNumber, IsPrimary, AgeGroup, ResidenceDeclaredAt) VALUES
( 1, 14, 1, 'PASSPORT',    '533812476',    TRUE,  'ADULT', '2026-12-03 17:10'),
( 1, 15, 1, 'PASSPORT',    '533812477',    FALSE, 'ADULT', '2026-12-03 17:10'),
( 2, 16, 1, 'PASSPORT',    'M48213957',    TRUE,  'ADULT', '2026-12-01 15:00'),
( 3, 18, 1, 'NATIONAL_ID', '079084005678', TRUE,  'ADULT', NULL),
( 3, 19, 1, 'NATIONAL_ID', '079186009012', FALSE, 'ADULT', NULL),
( 3, 23, 1, NULL,          NULL,           FALSE, 'CHILD', NULL),
( 4, 17, 1, NULL,          NULL,           TRUE,  'ADULT', NULL),
( 5, 20, 1, NULL,          NULL,           TRUE,  'ADULT', NULL),
( 6, 22, 1, NULL,          NULL,           TRUE,  'ADULT', NULL),
( 7, 21, 1, 'NATIONAL_ID', '001078003456', TRUE,  'ADULT', NULL),
( 8, 24, 1, 'NATIONAL_ID', '077193004321', TRUE,  'ADULT', NULL),
( 9,  7, 1, 'NATIONAL_ID', '079098001234', TRUE,  'ADULT', NULL),
(10, 25, 1, NULL,          NULL,           TRUE,  'ADULT', NULL);

INSERT INTO FOLIO (FolioID, PropertyID, FolioKind, FolioName, Status, OpenedAt, ReservationID, PayerPersonID, Purpose) VALUES
(1, 1, 'RESERVATION', 'John Smith - room 301',          'OPEN', '2026-12-03 16:20', 1, NULL, NULL),
(2, 1, 'RESERVATION', 'Kim Min-jun',                    'OPEN', '2026-11-18 20:40', 2, NULL, NULL),
(3, 1, 'RESERVATION', 'Nguyen Van An - family suite',   'OPEN', '2026-11-25 10:10', 3, NULL, NULL),
(4, 1, 'RESERVATION', 'Maria Garcia',                   'OPEN', '2026-11-10 08:00', 5, NULL, NULL),
(5, 1, 'RESERVATION', 'Le Van Hung - FPT Software',     'OPEN', '2026-12-04 13:00', 7, NULL, NULL),
(6, 1, 'HOUSE',       'Sky Bar walk-in sales',          'OPEN', '2026-12-01 16:00', NULL, NULL, 'WALK_IN_SALES'),
(7, 2, 'RESERVATION', 'Ly Thanh Tam - villa V01',       'OPEN', '2026-11-23 09:15', 8, NULL, NULL),
(8, 3, 'RESERVATION', 'Bui Van Long',                   'OPEN', '2026-10-10 14:30', 9, NULL, NULL),
(9, 1, 'RESERVATION', 'Emma Smith - spa and bar extras', 'OPEN', '2026-12-03 16:25', 1, 15, NULL);

-- Every FOLIO_TRANSACTION below goes through trg_tx_bi_derive (amounts, PENDING, late flag) and
-- trg_tx_bi_rules; FOLIO.Balance and RESERVATION.BalanceDue are then maintained by trigger 2.2.2.

-- ======================== Lantern House Hoi An (property 3): Mr Long's stay, 10-12 Oct
UPDATE RESERVATION_ROOM SET CheckedInAt = '2026-10-10 14:30' WHERE ReservationID = 9 AND RoomLineNo = 1;
INSERT INTO RESERVATION_STATUS_EVENT (ReservationID, EventNo, NewStatus, EffectiveAt, RecordedAt, RecordedByAccountID) VALUES
(9, 0, 'IN_HOUSE', '2026-10-10 14:30', '2026-10-10 14:30', 16);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, Amount, RoomLineNo, SegmentNo, Description, PostedByAccountID) VALUES
(1, 8, 'ROOM_CHARGE', '2026-10-10', '2026-10-10 23:50', 650000, 1, 1, 'Garden Double - night of 10 Oct (VAT included)', 16);
UPDATE PROPERTY SET BusinessDate = '2026-10-11' WHERE PropertyID = 3;
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, Amount, RoomLineNo, SegmentNo, Description, PostedByAccountID) VALUES
(2, 8, 'ROOM_CHARGE', '2026-10-11', '2026-10-11 23:50', 650000, 1, 1, 'Garden Double - night of 11 Oct (VAT included)', 16);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, ItemID, Quantity, Description, PostedByAccountID) VALUES
(3, 8, 'ITEM_CHARGE', '2026-10-11', '2026-10-11 16:00', 14, 1, 'Lantern-making class', 16);
UPDATE PROPERTY SET BusinessDate = '2026-10-12' WHERE PropertyID = 3;
SET @b = (SELECT Balance FROM FOLIO WHERE FolioID = 8);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, Amount, PaymentMethod, ExternalPaymentRef, Description, PostedByAccountID) VALUES
(4, 8, 'PAYMENT', '2026-10-12', '2026-10-12 10:50', @b, 'CARD', 'POS-ACB-2210457', 'Settled at check-out', 16);
INSERT INTO INVOICE (InvoiceID, PropertyID, FolioID, DocNo, DocType, IssuedAt, BuyerName, BuyerTaxCode, BuyerAddress, TotalAmount, Status, IssuedByAccountID) VALUES
(1, 3, 8, 'LHA-INV-000031', 'INVOICE', '2026-10-12 10:55', 'Bùi Văn Long', NULL, '77 Lê Văn Sỹ, Phường 13, Hồ Chí Minh', 1550000, 'ISSUED', 16);
UPDATE FOLIO_TRANSACTION SET InvoiceID = 1 WHERE FolioID = 8 AND TransactionType IN ('ROOM_CHARGE', 'ITEM_CHARGE');
UPDATE FOLIO SET Status = 'CLOSED', ClosedAt = '2026-10-12 10:58' WHERE FolioID = 8;
UPDATE RESERVATION_ROOM SET CheckedOutAt = '2026-10-12 11:00' WHERE ReservationID = 9 AND RoomLineNo = 1;
INSERT INTO RESERVATION_STATUS_EVENT (ReservationID, EventNo, NewStatus, EffectiveAt, RecordedAt, RecordedByAccountID) VALUES
(9, 0, 'CHECKED_OUT', '2026-10-12 11:00', '2026-10-12 11:00', 16);
UPDATE ACCOMMODATION_UNIT SET HousekeepingCondition = 'CLEAN' WHERE UnitID = 10;
UPDATE PROPERTY SET BusinessDate = '2026-12-05' WHERE PropertyID = 3;

-- ======================== Riverside Saigon Hotel (property 1): November
UPDATE PROPERTY SET BusinessDate = '2026-11-10' WHERE PropertyID = 1;
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, Amount, PaymentMethod, ExternalPaymentRef, Description, PostedByAccountID) VALUES
(5, 4, 'PAYMENT', '2026-11-10', '2026-11-10 08:05', 1600000, 'BANK_TRANSFER', 'VCB-FT26314000781', 'Prepayment of the first night', 11);

-- Pine Hill Hostel (property 4): Ms Thu never arrived (business dates of property 4 are already 5 Dec)
INSERT INTO RESERVATION_STATUS_EVENT (ReservationID, EventNo, NewStatus, EffectiveAt, RecordedAt, Reason, RecordedByAccountID) VALUES
(10, 0, 'NO_SHOW', '2026-11-16 00:30', '2026-11-16 00:30', 'Guest did not arrive; Booking.com informed', 3);

-- ======================== Riverside Vung Tau Resort (property 2): late entry recorded on 23 Nov
UPDATE PROPERTY SET BusinessDate = '2026-11-23' WHERE PropertyID = 2;
UPDATE RESERVATION_ROOM SET CheckedInAt = '2026-11-20 14:00' WHERE ReservationID = 8 AND RoomLineNo = 1;
INSERT INTO RESERVATION_STATUS_EVENT (ReservationID, EventNo, NewStatus, EffectiveAt, RecordedAt, Reason, RecordedByAccountID) VALUES
(8, 0, 'IN_HOUSE', '2026-11-20 14:00', '2026-11-23 09:12', 'Late entry from the paper log', 8);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, Amount, RoomLineNo, SegmentNo, Description, LateEntryReason, PostedByAccountID) VALUES
( 6, 7, 'ROOM_CHARGE', '2026-11-20', '2026-11-23 09:20', 4500000, 1, 1, 'Ocean Pool Villa - night of 20 Nov', 'System outage 20-22 Nov, posted from the paper log', 8),
( 8, 7, 'ROOM_CHARGE', '2026-11-21', '2026-11-23 09:21', 4500000, 1, 1, 'Ocean Pool Villa - night of 21 Nov', 'System outage 20-22 Nov, posted from the paper log', 8);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ParentTransactionID, TaxID, PostedAt, Description, LateEntryReason, PostedByAccountID) VALUES
( 7, 7, 'TAX', 6, 3, '2026-11-23 09:20', 'VAT 8%', 'System outage 20-22 Nov, posted from the paper log', 8),
( 9, 7, 'TAX', 8, 3, '2026-11-23 09:21', 'VAT 8%', 'System outage 20-22 Nov, posted from the paper log', 8);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, ItemID, Quantity, IsIncluded, Description, LateEntryReason, PostedByAccountID) VALUES
(10, 7, 'ITEM_CHARGE', '2026-11-21', '2026-11-23 09:22', 13, 2, TRUE, 'Beach Club day passes (included in Villa Escape)', 'System outage 20-22 Nov, posted from the paper log', 8);
SET @b = (SELECT Balance FROM FOLIO WHERE FolioID = 7);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, Amount, PaymentMethod, Description, LateEntryReason, PostedByAccountID) VALUES
(11, 7, 'PAYMENT', '2026-11-22', '2026-11-23 09:25', @b, 'CASH', 'Cash receipt no. 0451', 'Cash receipt no. 0451 from the paper log', 8);
INSERT INTO INVOICE (InvoiceID, PropertyID, FolioID, DocNo, DocType, IssuedAt, BuyerName, BuyerAddress, TotalAmount, Status, IssuedByAccountID) VALUES
(2, 2, 7, 'RVT-INV-000001', 'INVOICE', '2026-11-23 09:35', 'Lý Thanh Tâm', '40 Võ Thị Sáu, Phường 7, Vũng Tàu', 9720000, 'ISSUED', 8);
UPDATE FOLIO_TRANSACTION SET InvoiceID = 2 WHERE FolioID = 7 AND TransactionType IN ('ROOM_CHARGE', 'ITEM_CHARGE', 'TAX');
UPDATE FOLIO SET Status = 'CLOSED', ClosedAt = '2026-11-23 09:40' WHERE FolioID = 7;
UPDATE RESERVATION_ROOM SET CheckedOutAt = '2026-11-22 11:00' WHERE ReservationID = 8 AND RoomLineNo = 1;
INSERT INTO RESERVATION_STATUS_EVENT (ReservationID, EventNo, NewStatus, EffectiveAt, RecordedAt, Reason, RecordedByAccountID) VALUES
(8, 0, 'CHECKED_OUT', '2026-11-22 11:00', '2026-11-23 09:15', 'Late entry from the paper log', 8);
UPDATE ACCOMMODATION_UNIT SET HousekeepingCondition = 'INSPECTED' WHERE UnitID = 8;
UPDATE PROPERTY SET BusinessDate = '2026-12-05' WHERE PropertyID = 2;

-- ======================== Riverside Saigon Hotel: Ms Garcia's cancellation, Mr An's deposit (25 Nov)
UPDATE PROPERTY SET BusinessDate = '2026-11-25' WHERE PropertyID = 1;
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, Amount, PaymentMethod, ExternalPaymentRef, Description, PostedByAccountID) VALUES
(12, 3, 'PAYMENT', '2026-11-25', '2026-11-25 10:12', 2800000, 'CARD', 'POS-VCB-7731205', 'Deposit: first night', 7);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, Amount, ParentTransactionID, PaymentMethod, ExternalPaymentRef, Description, PostedByAccountID) VALUES
(13, 4, 'REFUND', '2026-11-25', '2026-11-25 17:00', 1600000, 5, 'BANK_TRANSFER', 'VCB-FT26329001544', 'Free cancellation - prepayment returned', 6);
UPDATE FOLIO SET Status = 'CLOSED', ClosedAt = '2026-11-25 17:05' WHERE FolioID = 4;

-- ======================== 1 December: Mr Kim checks in; Sky Bar walk-in sales
UPDATE PROPERTY SET BusinessDate = '2026-12-01' WHERE PropertyID = 1;
UPDATE RESERVATION_ROOM SET CheckedInAt = '2026-12-01 14:10' WHERE ReservationID = 2 AND RoomLineNo = 1;
INSERT INTO RESERVATION_STATUS_EVENT (ReservationID, EventNo, NewStatus, EffectiveAt, RecordedAt, RecordedByAccountID) VALUES
(2, 0, 'IN_HOUSE', '2026-12-01 14:10', '2026-12-01 14:10', 7);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, ItemID, Quantity, Description, PostedByAccountID) VALUES
(14, 6, 'ITEM_CHARGE', '2026-12-01', '2026-12-01 21:10', 11, 4, 'Table 7 - 4 cocktails', 15);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ParentTransactionID, TaxID, PostedAt, Description, PostedByAccountID) VALUES
(15, 6, 'TAX', 14, 2, '2026-12-01 21:10', 'Service charge 5%', 15),
(16, 6, 'TAX', 14, 1, '2026-12-01 21:10', 'VAT 8%', 15);
SET @b = (SELECT Balance FROM FOLIO WHERE FolioID = 6);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, Amount, PaymentMethod, Description, PostedByAccountID) VALUES
(17, 6, 'PAYMENT', '2026-12-01', '2026-12-01 21:12', @b, 'CASH', 'Table 7 paid cash', 15);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, Amount, RoomLineNo, SegmentNo, Description, PostedByAccountID) VALUES
(18, 2, 'ROOM_CHARGE', '2026-12-01', '2026-12-01 23:55', 1200000, 1, 1, 'Superior Twin - night of 1 Dec', 12);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ParentTransactionID, TaxID, PostedAt, Description, PostedByAccountID) VALUES
(19, 2, 'TAX', 18, 1, '2026-12-01 23:55', 'VAT 8%', 12);

-- ======================== 2 December
UPDATE PROPERTY SET BusinessDate = '2026-12-02' WHERE PropertyID = 1;
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, ItemID, Quantity, Description, PostedByAccountID) VALUES
(20, 2, 'ITEM_CHARGE', '2026-12-02', '2026-12-02 10:00', 6, 2, 'Minibar', 7);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ParentTransactionID, TaxID, PostedAt, Description, PostedByAccountID) VALUES
(21, 2, 'TAX', 20, 2, '2026-12-02 10:00', 'Service charge 5%', 7),
(22, 2, 'TAX', 20, 1, '2026-12-02 10:00', 'VAT 8%', 7);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, Amount, RoomLineNo, SegmentNo, Description, PostedByAccountID) VALUES
(23, 2, 'ROOM_CHARGE', '2026-12-02', '2026-12-02 23:55', 1200000, 1, 1, 'Superior Twin - night of 2 Dec', 12);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ParentTransactionID, TaxID, PostedAt, Description, PostedByAccountID) VALUES
(24, 2, 'TAX', 23, 1, '2026-12-02 23:55', 'VAT 8%', 12);

-- ======================== 3 December: goodwill discount for Mr Kim; the Smiths check in
UPDATE PROPERTY SET BusinessDate = '2026-12-03' WHERE PropertyID = 1;
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, Amount, ParentTransactionID, AdjustmentReason, Description, PostedByAccountID) VALUES
(25, 2, 'ADJUSTMENT', '2026-12-03', '2026-12-03 09:30', -120000, 23, 'Noisy air conditioner on 2 Dec: 10% goodwill', 'Goodwill discount', 6);
UPDATE RESERVATION_ROOM SET CheckedInAt = '2026-12-03 16:20' WHERE ReservationID = 1 AND RoomLineNo = 1;
INSERT INTO RESERVATION_STATUS_EVENT (ReservationID, EventNo, NewStatus, EffectiveAt, RecordedAt, RecordedByAccountID) VALUES
(1, 0, 'IN_HOUSE', '2026-12-03 16:20', '2026-12-03 16:20', 7);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, Amount, PaymentMethod, ExternalPaymentRef, Description, PostedByAccountID) VALUES
(26, 1, 'PAYMENT', '2026-12-03', '2026-12-03 16:30', 3000000, 'CARD', 'POS-TCB-5510843', 'Deposit taken at check-in', 7);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, Amount, RoomLineNo, SegmentNo, Description, PostedByAccountID) VALUES
(27, 1, 'ROOM_CHARGE', '2026-12-03', '2026-12-03 23:55', 1800000, 1, 1, 'Deluxe River View, Bed & Breakfast - night of 3 Dec', 12),
(30, 2, 'ROOM_CHARGE', '2026-12-03', '2026-12-03 23:55', 1200000, 1, 1, 'Superior Twin - night of 3 Dec', 12);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ParentTransactionID, TaxID, PostedAt, Description, PostedByAccountID) VALUES
(28, 1, 'TAX', 27, 1, '2026-12-03 23:55', 'VAT 8%', 12),
(31, 2, 'TAX', 30, 1, '2026-12-03 23:55', 'VAT 8%', 12);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, ItemID, Quantity, IsIncluded, Description, PostedByAccountID) VALUES
(29, 1, 'ITEM_CHARGE', '2026-12-03', '2026-12-03 23:55', 7, 2, TRUE, 'Breakfast for 2 (included in Bed & Breakfast)', 12);

-- ======================== 4 December: Mr Kim pays, is invoiced (and re-invoiced) and checks out
UPDATE PROPERTY SET BusinessDate = '2026-12-04' WHERE PropertyID = 1;
SET @b = (SELECT Balance FROM FOLIO WHERE FolioID = 2);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, Amount, PaymentMethod, ExternalPaymentRef, Description, PostedByAccountID) VALUES
(32, 2, 'PAYMENT', '2026-12-04', '2026-12-04 11:20', @b, 'CARD', 'POS-SHB-8820417', 'Settled at check-out', 6);
SET @total = (SELECT SUM(Amount) FROM FOLIO_TRANSACTION WHERE FolioID = 2 AND TransactionType <> 'PAYMENT' AND Status <> 'VOIDED');
INSERT INTO INVOICE (InvoiceID, PropertyID, FolioID, DocNo, DocType, IssuedAt, BuyerName, BuyerTaxCode, BuyerAddress, TotalAmount, Status, CreditsInvoiceID, IssuedByAccountID) VALUES
(3, 1, 2, 'RSG-INV-000101', 'INVOICE', '2026-12-04 11:22', 'Kim Min-jun', NULL, '25 Teheran-ro, Gangnam-gu, Seoul', @total, 'ISSUED', NULL, 6);
UPDATE FOLIO_TRANSACTION SET InvoiceID = 3 WHERE FolioID = 2 AND TransactionType <> 'PAYMENT' AND Status = 'POSTED';
-- the guest needs the invoice in his employer's name: cancel it with a credit note and issue a new one
INSERT INTO INVOICE (InvoiceID, PropertyID, FolioID, DocNo, DocType, IssuedAt, BuyerName, BuyerTaxCode, BuyerAddress, TotalAmount, Status, CreditsInvoiceID, IssuedByAccountID) VALUES
(4, 1, 2, 'RSG-CN-000001', 'CREDIT_NOTE', '2026-12-04 11:26', 'Kim Min-jun', NULL, '25 Teheran-ro, Gangnam-gu, Seoul', @total, 'ISSUED', 3, 6);
UPDATE INVOICE SET Status = 'VOIDED' WHERE InvoiceID = 3;
UPDATE FOLIO_TRANSACTION SET InvoiceID = NULL WHERE InvoiceID = 3;
INSERT INTO INVOICE (InvoiceID, PropertyID, FolioID, DocNo, DocType, IssuedAt, BuyerName, BuyerTaxCode, BuyerAddress, TotalAmount, Status, CreditsInvoiceID, IssuedByAccountID) VALUES
(5, 1, 2, 'RSG-INV-000102', 'INVOICE', '2026-12-04 11:28', 'Samsung Electronics Vietnam Co., Ltd', '2300325764', 'Yen Phong Industrial Park, Bac Ninh', @total, 'ISSUED', NULL, 6);
UPDATE FOLIO_TRANSACTION SET InvoiceID = 5 WHERE FolioID = 2 AND TransactionType <> 'PAYMENT' AND Status = 'POSTED';
UPDATE FOLIO SET Status = 'CLOSED', ClosedAt = '2026-12-04 11:29' WHERE FolioID = 2;
UPDATE RESERVATION_ROOM SET CheckedOutAt = '2026-12-04 11:30' WHERE ReservationID = 2 AND RoomLineNo = 1;
INSERT INTO RESERVATION_STATUS_EVENT (ReservationID, EventNo, NewStatus, EffectiveAt, RecordedAt, RecordedByAccountID) VALUES
(2, 0, 'CHECKED_OUT', '2026-12-04 11:30', '2026-12-04 11:30', 6);

-- Mr Hung checks in (split stay); the Smiths order laundry and minibar
UPDATE RESERVATION_ROOM SET CheckedInAt = '2026-12-04 13:00' WHERE ReservationID = 7 AND RoomLineNo = 1;
INSERT INTO RESERVATION_STATUS_EVENT (ReservationID, EventNo, NewStatus, EffectiveAt, RecordedAt, RecordedByAccountID) VALUES
(7, 0, 'IN_HOUSE', '2026-12-04 13:00', '2026-12-04 13:00', 7);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, ItemID, Quantity, Description, PostedByAccountID) VALUES
(33, 1, 'ITEM_CHARGE', '2026-12-04', '2026-12-04 18:00', 9, 3, 'Laundry 3 kg', 7);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ParentTransactionID, TaxID, PostedAt, Description, PostedByAccountID) VALUES
(34, 1, 'TAX', 33, 2, '2026-12-04 18:00', 'Service charge 5%', 7),
(35, 1, 'TAX', 33, 1, '2026-12-04 18:00', 'VAT 8%', 7);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, ItemID, Quantity, Description, PostedByAccountID) VALUES
(36, 1, 'ITEM_CHARGE', '2026-12-04', '2026-12-04 20:15', 6, 3, 'Minibar', 7);
-- wrong quantity: the manager voids it the same evening and the right line is posted
UPDATE FOLIO_TRANSACTION SET Status = 'VOIDED', VoidedAt = '2026-12-04 20:20', VoidedByAccountID = 6,
       Description = 'Minibar - voided, wrong quantity' WHERE TransactionID = 36;
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, ItemID, Quantity, Description, PostedByAccountID) VALUES
(37, 1, 'ITEM_CHARGE', '2026-12-04', '2026-12-04 20:21', 6, 2, 'Minibar', 7);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ParentTransactionID, TaxID, PostedAt, Description, PostedByAccountID) VALUES
(38, 1, 'TAX', 37, 2, '2026-12-04 20:21', 'Service charge 5%', 7),
(39, 1, 'TAX', 37, 1, '2026-12-04 20:21', 'VAT 8%', 7);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, ItemID, Quantity, Description, PostedByAccountID) VALUES
(40, 6, 'ITEM_CHARGE', '2026-12-04', '2026-12-04 22:00', 11, 2, 'Bar counter - 2 cocktails', 15);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ParentTransactionID, TaxID, PostedAt, Description, PostedByAccountID) VALUES
(41, 6, 'TAX', 40, 2, '2026-12-04 22:00', 'Service charge 5%', 15),
(42, 6, 'TAX', 40, 1, '2026-12-04 22:00', 'VAT 8%', 15);
SET @b = (SELECT Balance FROM FOLIO WHERE FolioID = 6);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, Amount, PaymentMethod, ExternalPaymentRef, Description, PostedByAccountID) VALUES
(43, 6, 'PAYMENT', '2026-12-04', '2026-12-04 22:01', @b, 'E_WALLET', 'MOMO-8812345567', 'Paid with MoMo', 15);
-- Night Audit of 4 Dec
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, Amount, RoomLineNo, SegmentNo, Description, PostedByAccountID) VALUES
(44, 1, 'ROOM_CHARGE', '2026-12-04', '2026-12-04 23:55', 1800000, 1, 1, 'Deluxe River View, Bed & Breakfast - night of 4 Dec', 12),
(46, 5, 'ROOM_CHARGE', '2026-12-04', '2026-12-04 23:55', 1020000, 1, 1, 'Superior Twin, Corporate - night of 4 Dec', 12);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ParentTransactionID, TaxID, PostedAt, Description, PostedByAccountID) VALUES
(45, 1, 'TAX', 44, 1, '2026-12-04 23:55', 'VAT 8%', 12),
(47, 5, 'TAX', 46, 1, '2026-12-04 23:55', 'VAT 8%', 12);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, ItemID, Quantity, IsIncluded, Description, PostedByAccountID) VALUES
(48, 1, 'ITEM_CHARGE', '2026-12-04', '2026-12-04 23:55', 7, 2, TRUE, 'Breakfast for 2 (included in Bed & Breakfast)', 12);

-- ======================== 5 December (today's business date, not yet closed by Night Audit)
UPDATE PROPERTY SET BusinessDate = '2026-12-05' WHERE PropertyID = 1;
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, ItemID, Quantity, Description, PostedByAccountID) VALUES
(49, 9, 'ITEM_CHARGE', '2026-12-05', '2026-12-05 10:30', 10, 1, 'Aroma massage - Mrs Smith', 7);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ParentTransactionID, TaxID, PostedAt, Description, PostedByAccountID) VALUES
(50, 9, 'TAX', 49, 2, '2026-12-05 10:30', 'Service charge 5%', 7),
(51, 9, 'TAX', 49, 1, '2026-12-05 10:30', 'VAT 8%', 7);
-- planned lines dated after the business date are stored as PENDING by the trigger
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, Amount, RoomLineNo, SegmentNo, Description, PostedByAccountID) VALUES
(52, 1, 'ROOM_CHARGE', '2026-12-06', '2026-12-05 09:00', 1800000, 1, 1, 'Deluxe River View, Bed & Breakfast - night of 6 Dec (planned)', 7);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ParentTransactionID, TaxID, PostedAt, Description, PostedByAccountID) VALUES
(53, 1, 'TAX', 52, 1, '2026-12-05 09:00', 'VAT 8% (planned)', 7);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, ItemID, Quantity, Description, PostedByAccountID) VALUES
(54, 1, 'ITEM_CHARGE', '2026-12-07', '2026-12-05 09:05', 8, 1, 'Airport transfer at 10:00 on departure day', 7),
(55, 3, 'ITEM_CHARGE', '2026-12-06', '2026-12-05 09:40', 8, 1, 'Airport pick-up booked by phone (planned)', 7);
INSERT INTO FOLIO_TRANSACTION (TransactionID, FolioID, TransactionType, ServiceDate, PostedAt, Amount, PaymentMethod, ExternalPaymentRef, Description, PostedByAccountID) VALUES
(56, 5, 'PAYMENT', '2026-12-05', '2026-12-05 08:45', 500000, 'CASH', NULL, 'Incidentals deposit', 7);

-- ---------------------------------------------------------------- F. Stay activity
INSERT INTO FACILITY_VISIT (VisitID, PropertyID, ReservationID, GuestPersonID, FacilityID, EntryTransactionID, EnteredAt, ExitedAt,
                            RecordedAt, LateEntryReason, PartySize, AccessMethod) VALUES
(1, 1, 2, 16, 2, NULL, '2026-12-02 19:30', '2026-12-02 21:00', '2026-12-02 21:00', NULL, 1, 'KEY_CARD'),
(2, 1, 1, 14, 1, NULL, '2026-12-04 07:00', '2026-12-04 08:15', '2026-12-04 08:15', NULL, 2, 'KEY_CARD'),
(3, 1, 1, 14, 2, NULL, '2026-12-04 21:00', '2026-12-04 22:30', '2026-12-04 22:31', NULL, 2, 'KEY_CARD'),
(4, 2, 8, 24, 5,   10, '2026-11-21 09:00', '2026-11-21 15:30', '2026-11-23 09:30', 'System outage, from the wristband log', 2, 'WRISTBAND'),
(5, 1, 1, 15, 3, NULL, '2026-12-05 10:00', '2026-12-05 11:10', '2026-12-05 11:12', NULL, 1, 'STAFF_LOG'),
(6, 1, 7, 21, 4, NULL, '2026-12-05 06:00', '2026-12-05 06:50', '2026-12-05 06:50', NULL, 1, 'KEY_CARD');

INSERT INTO HOUSEKEEPING_TASK (TaskID, UnitID, EmploymentID, CreatedByAccountID, VerifiesTaskID, TaskType, ScheduledDate, Priority, Status,
                               ConditionBefore, ConditionAfter, StartedAt, CompletedAt, RecordedAt, LateEntryReason, Notes) VALUES
(1, 1, 4, 13, NULL, 'DEPARTURE_CLEAN', '2026-12-04', 'HIGH',   'DONE',        'DIRTY', 'CLEAN',     '2026-12-04 12:00', '2026-12-04 12:50', '2026-12-04 12:51', NULL, NULL),
(2, 1, 3,  8,    1, 'INSPECTION',      '2026-12-04', 'NORMAL', 'DONE',        'CLEAN', 'INSPECTED', '2026-12-04 13:05', '2026-12-04 13:15', '2026-12-04 13:15', NULL, 'Checked minibar and AC'),
(3, 7, 4,  6, NULL, 'DEEP_CLEAN',      '2026-12-04', 'NORMAL', 'DONE',        'CLEAN', 'CLEAN',     '2026-12-04 14:00', '2026-12-04 16:30', '2026-12-04 16:31', NULL, 'Family arriving 5 Dec: extra bed for a child'),
(4, 3, 4, 13, NULL, 'STAYOVER_CLEAN',  '2026-12-05', 'NORMAL', 'OPEN',        'DIRTY', NULL,        NULL, NULL, '2026-12-05 02:00', NULL, NULL),
(5, 2, 4, 13, NULL, 'DEPARTURE_CLEAN', '2026-12-05', 'HIGH',   'IN_PROGRESS', 'DIRTY', NULL,        '2026-12-05 12:30', NULL, '2026-12-05 12:31', NULL, 'Guest moved to 304'),
(6, 6, NULL, 8, NULL, 'TURNDOWN',      '2026-12-05', 'LOW',    'OPEN',        NULL,    NULL,        NULL, NULL, '2026-12-05 09:00', NULL, 'Corporate guest, chocolates on pillow'),
(7, 10, NULL, 16, NULL, 'DEPARTURE_CLEAN', '2026-10-12', 'NORMAL', 'DONE',    'DIRTY', 'CLEAN',     '2026-10-12 12:00', '2026-10-12 12:40', '2026-10-12 12:41', NULL, NULL);
UPDATE ACCOMMODATION_UNIT SET HousekeepingCondition = 'INSPECTED' WHERE UnitID = 1;

-- ---------------------------------------------------------------- H. Feedback
INSERT INTO FEEDBACK (FeedbackID, OrgID, AuthorPersonID, ReservationID, OfferingID, SupersedesFeedbackID, RespondedByAccountID, SubmittedAt,
                      Channel, OverallRating, Title, Comment, Visibility, ResponseText, RespondedAt) VALUES
(1, 1, 16, 2, NULL, NULL, 6, '2026-12-05 08:30', 'POST_STAY_SURVEY', 4, 'Great location, noisy AC',
    'Staff were lovely and the river view is great, but the air conditioner was loud on the second night.', 'PUBLIC',
    'Thank you, Mr Kim. We replaced the unit''s fan the next morning and hope to welcome you back.', '2026-12-05 09:10'),
(2, 1, 16, 2, NULL, 1, NULL, '2026-12-05 10:00', 'POST_STAY_SURVEY', 5, 'Updated review',
    'The manager called me and fixed everything. Would stay again.', 'PUBLIC', NULL, NULL),
(3, 1, 14, 1, 1, NULL, NULL, '2026-12-04 09:00', 'IN_STAY_APP', 5, 'Amazing rooftop pool',
    'Sunrise swim with a view of the river. Towels were ready.', 'PUBLIC', NULL, NULL),
(4, 1, 15, 1, 2, NULL, 6, '2026-12-05 12:00', 'IN_STAY_APP', 3, 'Slow cocktails',
    'The cocktails took 30 minutes to arrive.', 'PUBLIC',
    'Sorry for the wait, Mrs Smith. We have added a second bartender for the evening rush.', '2026-12-05 12:45'),
(5, 1, 12, NULL, 3, NULL, NULL, '2026-12-05 13:00', 'STAFF_REPORT', 2, 'Steam room heater broken',
    'Steam room does not heat above 35 C. Guests asked twice today.', 'INTERNAL', NULL, NULL),
(6, 2, 7, 9, 14, NULL, 16, '2026-10-13 20:00', 'POST_STAY_SURVEY', 5, 'Peaceful homestay',
    'Loved the lantern-making class and the family breakfast.', 'PUBLIC', 'Cảm ơn anh Long!', '2026-10-14 08:00'),
(7, 1, 24, 8, 5, NULL, NULL, '2026-11-23 10:30', 'POST_STAY_SURVEY', 4, 'Beach club',
    'Clean beach and friendly staff. The system outage made check-in slow.', 'PUBLIC', NULL, NULL);

INSERT INTO FEEDBACK_SCORE (FeedbackID, Criterion, Score) VALUES
(1, 'CLEANLINESS', 4), (1, 'SERVICE', 5), (1, 'LOCATION', 5), (1, 'COMFORT', 3),
(2, 'CLEANLINESS', 5), (2, 'SERVICE', 5), (2, 'LOCATION', 5), (2, 'COMFORT', 5),
(3, 'AMBIENCE', 5), (3, 'CLEANLINESS', 5),
(4, 'SERVICE', 2), (4, 'FOOD_QUALITY', 4), (4, 'AMBIENCE', 5),
(6, 'FRIENDLINESS', 5), (6, 'VALUE', 5),
(7, 'CLEANLINESS', 5), (7, 'SERVICE', 3);

-- ---------------------------------------------------------------- I. Staff time and pay
INSERT INTO WORK_ALLOCATION (EmploymentID, PropertyID, FromDate, OrgID, ToDate, SharePct, PositionAtProperty) VALUES
(1, 1, '2023-03-01', 1, NULL,         100, 'Front Office Manager'),
(2, 1, '2024-06-01', 1, NULL,         100, 'Receptionist'),
(3, 1, '2022-09-15', 1, '2024-12-31', 100, 'Housekeeping Supervisor'),
(3, 1, '2025-01-01', 1, NULL,          70, 'Housekeeping Supervisor'),
(3, 2, '2025-01-01', 1, NULL,          30, 'Housekeeping Supervisor (resort)'),
(4, 1, '2025-04-01', 1, NULL,         100, 'Room Attendant'),
(5, 1, '2024-11-01', 1, NULL,         100, 'Bartender - Sky Bar'),
(6, 3, '2025-01-10', 2, NULL,         100, 'Receptionist'),
(7, 1, '2023-05-01', 1, '2025-08-31', 100, 'Receptionist');

INSERT INTO PAY_RATE (EmploymentID, EffectiveFrom, EffectiveTo, PayBasis, Rate, OvertimeMultiplier, CurrencyCode) VALUES
(1, '2023-03-01', NULL,         'MONTHLY', 18000000, 1.50, 'VND'),
(2, '2024-06-01', '2025-05-31', 'MONTHLY',  8500000, 1.50, 'VND'),
(2, '2025-06-01', NULL,         'MONTHLY',  9500000, 1.50, 'VND'),
(3, '2022-09-15', NULL,         'MONTHLY', 14000000, 1.50, 'VND'),
(4, '2025-04-01', NULL,         'HOURLY',     32000, 1.50, 'VND'),
(5, '2024-11-01', NULL,         'HOURLY',     35000, 2.00, 'VND'),
(6, '2025-01-10', NULL,         'MONTHLY',  7000000, 1.50, 'VND'),
(7, '2023-05-01', '2025-08-31', 'MONTHLY',  8000000, 1.50, 'VND');

INSERT INTO WORK_SHIFT (ShiftID, EmploymentID, PropertyID, OrgID, StartAt, EndAt, BreakMinutes, RecordedAt, LateEntryReason, ApprovedByAccountID) VALUES
(1, 4, 1, 1, '2026-12-01 07:00', '2026-12-01 15:00', 60, '2026-12-01 15:02', NULL, 8),
(2, 4, 1, 1, '2026-12-02 07:00', '2026-12-02 15:00', 60, '2026-12-02 15:01', NULL, 8),
(3, 5, 1, 1, '2026-12-01 16:00', '2026-12-02 00:00', 30, '2026-12-02 00:05', NULL, 6),
(4, 4, 1, 1, '2026-12-04 07:00', '2026-12-04 17:00', 60, '2026-12-04 17:03', NULL, 8),
(5, 5, 1, 1, '2026-12-04 16:00', '2026-12-05 00:30', 30, '2026-12-05 00:31', NULL, 6),
(6, 2, 1, 1, '2026-12-05 06:00', '2026-12-05 14:00', 60, '2026-12-05 06:00', NULL, NULL),
(7, 6, 3, 2, '2026-10-10 07:00', '2026-10-10 19:00', 60, '2026-10-12 09:00', 'Forgot to clock out; confirmed by owner', NULL);

INSERT INTO PAYSLIP (EmploymentID, PeriodStart, PeriodEnd, GrossPay, Deductions, Status, PaidAt) VALUES
(1, '2026-11-01', '2026-11-30', 18000000, 1890000, 'DRAFT', NULL),
(2, '2026-11-01', '2026-11-30',  9500000,  997500, 'DRAFT', NULL),
(3, '2026-11-01', '2026-11-30', 14000000, 1470000, 'DRAFT', NULL),
(4, '2026-11-01', '2026-11-30',  3776000,  396480, 'DRAFT', NULL),
(5, '2026-11-01', '2026-11-30',  3360000,  352800, 'DRAFT', NULL),
(6, '2026-11-01', '2026-11-30',  7000000,  735000, 'DRAFT', NULL);

INSERT INTO PAYSLIP_LINE (EmploymentID, PeriodStart, PropertyID, OrgID, Hours, Amount, AllocationBasis) VALUES
(1, '2026-11-01', 1, 1,   0, 18000000, 'SHARE'),
(2, '2026-11-01', 1, 1,   0,  9500000, 'SHARE'),
(3, '2026-11-01', 1, 1,   0,  9800000, 'SHARE'),
(3, '2026-11-01', 2, 1,   0,  4200000, 'SHARE'),
(4, '2026-11-01', 1, 1, 118,  3776000, 'HOURS'),
(5, '2026-11-01', 1, 1,  96,  3360000, 'HOURS'),
(6, '2026-11-01', 3, 2,   0,  7000000, 'SHARE');

UPDATE PAYSLIP SET Status = 'PAID', PaidAt = '2026-12-01 09:00' WHERE PeriodStart = '2026-11-01' AND EmploymentID <> 6;
UPDATE PAYSLIP SET Status = 'APPROVED' WHERE PeriodStart = '2026-11-01' AND EmploymentID = 6;

-- ---------------------------------------------------------------- B. Guest profiles (KNOWN_TO)
INSERT INTO GUEST_PROFILE (GuestPersonID, OrgID, GuestStatus, InternalNotes, MarketingOptIn) VALUES
(16, 1, 'REGULAR', 'Business traveller; invoices to Samsung Electronics Vietnam', TRUE),
(14, 1, 'REGULAR', 'Celebrating wedding anniversary', TRUE),
(15, 1, 'REGULAR', NULL, FALSE),
(17, 1, 'VIP',     'Repeat Agoda guest at our previous PMS; needs lift access', FALSE),
(18, 1, 'REGULAR', 'Family of three, prefers a quiet high floor', TRUE),
(20, 1, 'REGULAR', NULL, FALSE),
(21, 1, 'VIP',     'FPT Software contract guest', FALSE),
(22, 1, 'REGULAR', NULL, TRUE),
(24, 1, 'REGULAR', 'Booked through the paper log during the 20 Nov outage', TRUE),
( 7, 2, 'REGULAR', 'Works in hotels himself; very detailed feedback', FALSE),
(25, 3, 'DISALLOWED', 'No-show on 15 Nov without notice', FALSE);

-- Stored derived totals: every CHECKED_OUT stay of the guest at that organization
UPDATE GUEST_PROFILE gp
JOIN (
    SELECT rg.GuestPersonID, p.OrgID,
           COUNT(DISTINCT r.ReservationID)                      AS Stays,
           SUM(DATEDIFF(r.DepartureDate, r.ArrivalDate))        AS Nights,
           MIN(r.ArrivalDate)                                   AS FirstStay,
           MAX(r.DepartureDate)                                 AS LastStay,
           SUM((SELECT COALESCE(SUM(t.Amount), 0) FROM FOLIO_TRANSACTION t
                WHERE t.ReservationID = r.ReservationID AND t.Status <> 'VOIDED'
                  AND t.TransactionType NOT IN ('PAYMENT', 'REFUND')) /
               (SELECT COUNT(*) FROM RESERVATION_GUEST x WHERE x.ReservationID = r.ReservationID)) AS Revenue
    FROM RESERVATION_GUEST rg
    JOIN RESERVATION r ON r.ReservationID = rg.ReservationID AND r.Status = 'CHECKED_OUT'
    JOIN PROPERTY p    ON p.PropertyID = r.PropertyID
    GROUP BY rg.GuestPersonID, p.OrgID
) s ON s.GuestPersonID = gp.GuestPersonID AND s.OrgID = gp.OrgID
SET gp.TotalStays = s.Stays, gp.TotalNights = s.Nights, gp.FirstStayDate = s.FirstStay,
    gp.LastStayDate = s.LastStay, gp.TotalRevenue = ROUND(s.Revenue, 0);

-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> 06_functions_2_4.sql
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

-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> 07_procedures_2_1.sql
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

-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> 08_procedures_2_3.sql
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
