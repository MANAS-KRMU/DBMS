-- ============================================================================
-- PHASE 2: DDL, TRIGGERS, STORED FUNCTIONS/PROCEDURES & SEED DATA
-- ============================================================================

DROP SCHEMA IF EXISTS payroll_sys CASCADE;
CREATE SCHEMA payroll_sys;
SET search_path TO payroll_sys;

-- 1. DDL IMPLEMENTATION (Exact Phase 1 Schema)
CREATE TABLE department (
    dept_id SERIAL PRIMARY KEY,
    dept_name VARCHAR(60) UNIQUE NOT NULL,
    location VARCHAR(60) NOT NULL DEFAULT 'Bengaluru'
);

CREATE TABLE employee (
    emp_id SERIAL PRIMARY KEY,
    emp_code VARCHAR(15) UNIQUE NOT NULL,
    full_name VARCHAR(100) NOT NULL,
    email VARCHAR(100) UNIQUE NOT NULL,
    pan_number VARCHAR(10) UNIQUE NOT NULL,
    dept_id INT NOT NULL REFERENCES department(dept_id) ON DELETE RESTRICT,
    designation VARCHAR(60) NOT NULL,
    join_date DATE NOT NULL,
    role VARCHAR(20) NOT NULL CHECK (role IN ('HR_ADMIN', 'EMPLOYEE')),
    db_username VARCHAR(50) UNIQUE NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE salary_structure (
    structure_id SERIAL PRIMARY KEY,
    emp_id INT UNIQUE NOT NULL REFERENCES employee(emp_id) ON DELETE CASCADE,
    basic_pay NUMERIC(10,2) NOT NULL CHECK (basic_pay > 0),
    hra NUMERIC(10,2) NOT NULL CHECK (hra >= 0),
    special_allowance NUMERIC(10,2) NOT NULL CHECK (special_allowance >= 0),
    pf_deduction NUMERIC(10,2) NOT NULL CHECK (pf_deduction >= 0),
    prof_tax NUMERIC(10,2) NOT NULL DEFAULT 200.00 CHECK (prof_tax >= 0),
    effective_from DATE NOT NULL
);

CREATE TABLE attendance (
    attendance_id SERIAL PRIMARY KEY,
    emp_id INT NOT NULL REFERENCES employee(emp_id) ON DELETE CASCADE,
    att_date DATE NOT NULL,
    check_in TIME,
    check_out TIME,
    status VARCHAR(15) NOT NULL CHECK (status IN ('PRESENT', 'HALF_DAY', 'ABSENT', 'ON_LEAVE')),
    is_late BOOLEAN NOT NULL DEFAULT FALSE,
    CONSTRAINT uq_emp_att_date UNIQUE (emp_id, att_date),
    CONSTRAINT chk_checkout_after_checkin CHECK (check_out IS NULL OR check_in IS NULL OR check_out >= check_in)
);

CREATE TABLE leave_request (
    leave_id SERIAL PRIMARY KEY,
    emp_id INT NOT NULL REFERENCES employee(emp_id) ON DELETE CASCADE,
    leave_type VARCHAR(10) NOT NULL CHECK (leave_type IN ('CL', 'SL', 'PL')),
    start_date DATE NOT NULL,
    end_date DATE NOT NULL,
    reason TEXT NOT NULL,
    status VARCHAR(15) NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'APPROVED', 'REJECTED')),
    approved_by INT REFERENCES employee(emp_id),
    CONSTRAINT chk_leave_dates CHECK (end_date >= start_date)
);

CREATE TABLE payroll (
    payroll_id SERIAL PRIMARY KEY,
    emp_id INT NOT NULL REFERENCES employee(emp_id) ON DELETE CASCADE,
    pay_month INT NOT NULL CHECK (pay_month BETWEEN 1 AND 12),
    pay_year INT NOT NULL CHECK (pay_year >= 2020),
    working_days INT NOT NULL CHECK (working_days > 0),
    present_days NUMERIC(4,1) NOT NULL CHECK (present_days >= 0),
    lop_days NUMERIC(4,1) NOT NULL CHECK (lop_days >= 0),
    gross_earnings NUMERIC(10,2) NOT NULL CHECK (gross_earnings >= 0),
    total_deductions NUMERIC(10,2) NOT NULL CHECK (total_deductions >= 0),
    tds_tax NUMERIC(10,2) NOT NULL CHECK (tds_tax >= 0),
    net_salary NUMERIC(10,2) NOT NULL CHECK (net_salary >= 0),
    payment_status VARCHAR(15) NOT NULL DEFAULT 'PROCESSED' CHECK (payment_status IN ('PROCESSED', 'PAID')),
    generated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_emp_month_year UNIQUE (emp_id, pay_month, pay_year)
);

-- 2. TRIGGERS FOR VALIDATION & AUTOMATION

-- Trigger A: Prevent overlapping approved/pending leave requests for the same employee
CREATE OR REPLACE FUNCTION fn_validate_leave_overlap()
RETURNS TRIGGER AS $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM payroll_sys.leave_request
        WHERE emp_id = NEW.emp_id
          AND leave_id <> COALESCE(NEW.leave_id, -1)
          AND status IN ('PENDING', 'APPROVED')
          AND daterange(start_date, end_date, '[]') && daterange(NEW.start_date, NEW.end_date, '[]')
    ) THEN
        RAISE EXCEPTION 'Leave overlap detected for emp_id % between % and %', NEW.emp_id, NEW.start_date, NEW.end_date;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_validate_leave_overlap
BEFORE INSERT OR UPDATE ON leave_request
FOR EACH ROW EXECUTE FUNCTION fn_validate_leave_overlap();

-- Trigger B: Auto-flag late marks (after 09:30:00) & block PRESENT punch if on APPROVED leave
CREATE OR REPLACE FUNCTION fn_validate_attendance()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.status IN ('PRESENT', 'HALF_DAY') AND EXISTS (
        SELECT 1 FROM payroll_sys.leave_request
        WHERE emp_id = NEW.emp_id
          AND status = 'APPROVED'
          AND NEW.att_date BETWEEN start_date AND end_date
    ) THEN
        RAISE EXCEPTION 'Employee % is on APPROVED leave on %; cannot mark %', NEW.emp_id, NEW.att_date, NEW.status;
    END IF;

    IF NEW.check_in IS NOT NULL AND NEW.check_in > TIME '09:30:00' AND NEW.status = 'PRESENT' THEN
        NEW.is_late := TRUE;
    ELSE
        NEW.is_late := FALSE;
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_validate_attendance
BEFORE INSERT OR UPDATE ON attendance
FOR EACH ROW EXECUTE FUNCTION fn_validate_attendance();

-- 3. STORED FUNCTIONS & PROCEDURES FOR TAX & PAYROLL

-- Function: Calculate Monthly TDS (Indian New Tax Regime Slab Approximation)
CREATE OR REPLACE FUNCTION fn_calculate_monthly_tds(p_monthly_gross NUMERIC)
RETURNS NUMERIC AS $$
DECLARE
    v_annual_income NUMERIC := p_monthly_gross * 12;
    v_taxable NUMERIC;
    v_annual_tax NUMERIC := 0;
BEGIN
    -- Standard deduction of Rs. 75,000
    v_taxable := GREATEST(v_annual_income - 75000, 0);

    -- Rebate u/s 87A up to Rs. 12,00,000 taxable income
    IF v_taxable <= 1200000 THEN
        RETURN 0.00;
    END IF;

    IF v_taxable > 400000 THEN
        v_annual_tax := v_annual_tax + LEAST(v_taxable - 400000, 400000) * 0.05;
    END IF;
    IF v_taxable > 800000 THEN
        v_annual_tax := v_annual_tax + LEAST(v_taxable - 800000, 400000) * 0.10;
    END IF;
    IF v_taxable > 1200000 THEN
        v_annual_tax := v_annual_tax + LEAST(v_taxable - 1200000, 400000) * 0.15;
    END IF;
    IF v_taxable > 1600000 THEN
        v_annual_tax := v_annual_tax + LEAST(v_taxable - 1600000, 400000) * 0.20;
    END IF;
    IF v_taxable > 2000000 THEN
        v_annual_tax := v_annual_tax + LEAST(v_taxable - 2000000, 400000) * 0.25;
    END IF;
    IF v_taxable > 2400000 THEN
        v_annual_tax := v_annual_tax + (v_taxable - 2400000) * 0.30;
    END IF;

    -- Add 4% Health & Education Cess and divide by 12
    RETURN ROUND((v_annual_tax * 1.04) / 12.0, 2);
END;
$$ LANGUAGE plpgsql IMMUTABLE;

-- Procedure: Generate Monthly Payroll for an Employee
CREATE OR REPLACE PROCEDURE sp_generate_monthly_payroll(
    p_emp_id INT,
    p_month INT,
    p_year INT,
    p_working_days INT DEFAULT 22
)
LANGUAGE plpgsql AS $$
DECLARE
    v_struct RECORD;
    v_present_days NUMERIC(4,1);
    v_lop_days NUMERIC(4,1);
    v_full_gross NUMERIC(10,2);
    v_earned_gross NUMERIC(10,2);
    v_tds NUMERIC(10,2);
    v_total_ded NUMERIC(10,2);
    v_net NUMERIC(10,2);
BEGIN
    SELECT * INTO v_struct FROM payroll_sys.salary_structure WHERE emp_id = p_emp_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'No salary structure found for emp_id %', p_emp_id;
    END IF;

    -- Calculate payable days: PRESENT (1.0) + ON_LEAVE (1.0) + HALF_DAY (0.5)
    SELECT COALESCE(SUM(
        CASE 
            WHEN status IN ('PRESENT', 'ON_LEAVE') THEN 1.0
            WHEN status = 'HALF_DAY' THEN 0.5
            ELSE 0.0
        END
    ), 0) INTO v_present_days
    FROM payroll_sys.attendance
    WHERE emp_id = p_emp_id
      AND EXTRACT(MONTH FROM att_date) = p_month
      AND EXTRACT(YEAR FROM att_date) = p_year;

    v_lop_days := GREATEST(p_working_days - v_present_days, 0);
    v_full_gross := v_struct.basic_pay + v_struct.hra + v_struct.special_allowance;
    v_earned_gross := ROUND(v_full_gross * (v_present_days / p_working_days), 2);
    v_tds := payroll_sys.fn_calculate_monthly_tds(v_earned_gross);
    v_total_ded := v_struct.pf_deduction + v_struct.prof_tax + v_tds;
    v_net := GREATEST(v_earned_gross - v_total_ded, 0);

    INSERT INTO payroll_sys.payroll (
        emp_id, pay_month, pay_year, working_days, present_days, lop_days,
        gross_earnings, total_deductions, tds_tax, net_salary, payment_status
    ) VALUES (
        p_emp_id, p_month, p_year, p_working_days, v_present_days, v_lop_days,
        v_earned_gross, v_total_ded, v_tds, v_net, 'PROCESSED'
    )
    ON CONFLICT (emp_id, pay_month, pay_year) DO UPDATE SET
        working_days = EXCLUDED.working_days,
        present_days = EXCLUDED.present_days,
        lop_days = EXCLUDED.lop_days,
        gross_earnings = EXCLUDED.gross_earnings,
        total_deductions = EXCLUDED.total_deductions,
        tds_tax = EXCLUDED.tds_tax,
        net_salary = EXCLUDED.net_salary,
        generated_at = CURRENT_TIMESTAMP;
END;
$$;

-- 4. REALISTIC SEED DATA (10 Employees, 3 Months: Aug, Sep, Oct 2026)
INSERT INTO department (dept_name, location) VALUES
('Platform Engineering', 'Bengaluru'),
('Data & AI', 'Hyderabad'),
('Product & Design', 'Pune'),
('Human Resources', 'Bengaluru');

INSERT INTO employee (emp_code, full_name, email, pan_number, dept_id, designation, join_date, role, db_username) VALUES
('IT1001', 'Ananya Sharma',   'ananya.sharma@nexatech.in',   'ABCPS1234A', 4, 'HR Manager',             '2022-03-15', 'HR_ADMIN', 'hr_admin_user'),
('IT1002', 'Rohan Verma',     'rohan.verma@nexatech.in',     'DEFPV2345B', 1, 'Principal Architect',    '2021-06-01', 'EMPLOYEE', 'emp_rohan'),
('IT1003', 'Priya Nair',      'priya.nair@nexatech.in',      'GHIPN3456C', 1, 'Senior Backend Dev',     '2023-01-10', 'EMPLOYEE', 'emp_priya'),
('IT1004', 'Karthik Reddy',   'karthik.reddy@nexatech.in',   'JKLPR4567D', 2, 'Lead Data Scientist',    '2022-08-20', 'EMPLOYEE', 'emp_karthik'),
('IT1005', 'Sneha Kulkarni',  'sneha.kulkarni@nexatech.in',  'MNOPK5678E', 3, 'Senior UX Designer',     '2023-05-12', 'EMPLOYEE', 'emp_sneha'),
('IT1006', 'Vikramaditya Rao','vikram.rao@nexatech.in',      'PQRPR6789F', 1, 'DevOps Engineer',        '2024-02-01', 'EMPLOYEE', 'emp_vikram'),
('IT1007', 'Meera Krishnan',  'meera.krishnan@nexatech.in',  'STUPK7890G', 2, 'ML Engineer',            '2023-11-15', 'EMPLOYEE', 'emp_meera'),
('IT1008', 'Arjun Malhotra',  'arjun.malhotra@nexatech.in',  'VWXPM8901H', 1, 'Software Engineer II',   '2024-07-01', 'EMPLOYEE', 'emp_arjun'),
('IT1009', 'Divya Menon',     'divya.menon@nexatech.in',     'YZAPM9012I', 3, 'Product Manager',        '2022-11-01', 'EMPLOYEE', 'emp_divya'),
('IT1010', 'Siddharth Joshi', 'siddharth.joshi@nexatech.in', 'BCDEJ0123J', 4, 'Talent Acquisition Lead','2023-09-01', 'EMPLOYEE', 'emp_siddharth');

INSERT INTO salary_structure (emp_id, basic_pay, hra, special_allowance, pf_deduction, prof_tax, effective_from) VALUES
(1,  60000, 30000, 25000, 7200, 200, '2026-04-01'),
(2,  95000, 47500, 42500, 11400, 200, '2026-04-01'),
(3,  65000, 32500, 27500, 7800, 200, '2026-04-01'),
(4,  85000, 42500, 37500, 10200, 200, '2026-04-01'),
(5,  55000, 27500, 22500, 6600, 200, '2026-04-01'),
(6,  50000, 25000, 20000, 6000, 200, '2026-04-01'),
(7,  60000, 30000, 25000, 7200, 200, '2026-04-01'),
(8,  45000, 22500, 17500, 5400, 200, '2026-04-01'),
(9,  75000, 37500, 32500, 9000, 200, '2026-04-01'),
(10, 48000, 24000, 18000, 5760, 200, '2026-04-01');

-- Approved Leave Requests across Aug-Oct 2026
INSERT INTO leave_request (emp_id, leave_type, start_date, end_date, reason, status, approved_by) VALUES
(3, 'CL', '2026-08-10', '2026-08-11', 'Family function in Kochi', 'APPROVED', 1),
(6, 'SL', '2026-09-14', '2026-09-15', 'Viral fever recovery', 'APPROVED', 1),
(8, 'PL', '2026-10-05', '2026-10-07', 'Diwali travel home', 'APPROVED', 1);

-- Generate Weekday Attendance for all 10 employees across Aug, Sep, Oct 2026 (22 working days/month)
DO $$
DECLARE
    d DATE;
    e INT;
    m INT;
    day_count INT;
BEGIN
    FOR m IN 8..10 LOOP
        FOR e IN 1..10 LOOP
            day_count := 0;
            d := make_date(2026, m, 1);
            WHILE EXTRACT(MONTH FROM d) = m AND day_count < 22 LOOP
                IF EXTRACT(ISODOW FROM d) < 6 THEN
                    day_count := day_count + 1;
                    IF EXISTS (
                        SELECT 1 FROM payroll_sys.leave_request
                        WHERE emp_id = e AND status = 'APPROVED' AND d BETWEEN start_date AND end_date
                    ) THEN
                        INSERT INTO payroll_sys.attendance (emp_id, att_date, check_in, check_out, status)
                        VALUES (e, d, NULL, NULL, 'ON_LEAVE');
                    ELSIF (e = 8 AND m = 9 AND day_count = 12) OR (e = 6 AND m = 10 AND day_count = 18) THEN
                        INSERT INTO payroll_sys.attendance (emp_id, att_date, check_in, check_out, status)
                        VALUES (e, d, NULL, NULL, 'ABSENT');
                    ELSIF (e IN (3, 6, 8) AND day_count % 5 = 0) THEN
                        INSERT INTO payroll_sys.attendance (emp_id, att_date, check_in, check_out, status)
                        VALUES (e, d, TIME '09:48:00', TIME '18:45:00', 'PRESENT');
                    ELSE
                        INSERT INTO payroll_sys.attendance (emp_id, att_date, check_in, check_out, status)
                        VALUES (e, d, TIME '09:15:00', TIME '18:15:00', 'PRESENT');
                    END IF;
                END IF;
                d := d + 1;
            END LOOP;
            CALL payroll_sys.sp_generate_monthly_payroll(e, m, 2026, 22);
        END LOOP;
    END LOOP;
END $$;
