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
