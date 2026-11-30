-- ============================================================================
-- PHASE 4: SECURITY (RBAC), ROW-LEVEL SECURITY (RLS) & TRANSACTIONS
-- ============================================================================

SET search_path TO payroll_sys;

-- 1. Create Database Roles
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'role_hr_admin') THEN
        CREATE ROLE role_hr_admin NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'role_employee') THEN
        CREATE ROLE role_employee NOLOGIN;
    END IF;
END $$;

-- Create Login Users mapped to Employee records
DROP USER IF EXISTS hr_admin_user;
CREATE USER hr_admin_user WITH PASSWORD 'HrPass@2026' IN ROLE role_hr_admin;

DROP USER IF EXISTS emp_rohan;
CREATE USER emp_rohan WITH PASSWORD 'EmpPass@2026' IN ROLE role_employee;

-- 2. Schema & Table Privileges
GRANT USAGE ON SCHEMA payroll_sys TO role_hr_admin, role_employee;
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA payroll_sys TO role_hr_admin;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA payroll_sys TO role_hr_admin;
GRANT EXECUTE ON ALL PROCEDURES IN SCHEMA payroll_sys TO role_hr_admin;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA payroll_sys TO role_hr_admin;

-- Employees get strictly READ-ONLY access (and ability to apply for leave)
GRANT SELECT ON department, employee, salary_structure, attendance, leave_request, payroll TO role_employee;
GRANT INSERT ON leave_request TO role_employee;
GRANT USAGE, SELECT ON SEQUENCE leave_request_leave_id_seq TO role_employee;

-- 3. Enable Row-Level Security (RLS) on Sensitive Tables
ALTER TABLE employee ENABLE ROW LEVEL SECURITY;
ALTER TABLE salary_structure ENABLE ROW LEVEL SECURITY;
ALTER TABLE attendance ENABLE ROW LEVEL SECURITY;
ALTER TABLE leave_request ENABLE ROW LEVEL SECURITY;
ALTER TABLE payroll ENABLE ROW LEVEL SECURITY;

-- Policies for HR_ADMIN (Full Access)
CREATE POLICY hr_all_emp ON employee FOR ALL TO role_hr_admin USING (TRUE) WITH CHECK (TRUE);
CREATE POLICY hr_all_sal ON salary_structure FOR ALL TO role_hr_admin USING (TRUE) WITH CHECK (TRUE);
CREATE POLICY hr_all_att ON attendance FOR ALL TO role_hr_admin USING (TRUE) WITH CHECK (TRUE);
CREATE POLICY hr_all_lv  ON leave_request FOR ALL TO role_hr_admin USING (TRUE) WITH CHECK (TRUE);
CREATE POLICY hr_all_pay ON payroll FOR ALL TO role_hr_admin USING (TRUE) WITH CHECK (TRUE);

-- Policies for EMPLOYEE (Strictly Own Records via current_user)
CREATE POLICY emp_own_profile ON employee FOR SELECT TO role_employee
    USING (db_username = current_user);

CREATE POLICY emp_own_salary ON salary_structure FOR SELECT TO role_employee
    USING (emp_id = (SELECT emp_id FROM employee WHERE db_username = current_user));

CREATE POLICY emp_own_attendance ON attendance FOR SELECT TO role_employee
    USING (emp_id = (SELECT emp_id FROM employee WHERE db_username = current_user));

CREATE POLICY emp_own_leave ON leave_request FOR ALL TO role_employee
    USING (emp_id = (SELECT emp_id FROM employee WHERE db_username = current_user))
    WITH CHECK (emp_id = (SELECT emp_id FROM employee WHERE db_username = current_user));

CREATE POLICY emp_own_payroll ON payroll FOR SELECT TO role_employee
    USING (emp_id = (SELECT emp_id FROM employee WHERE db_username = current_user));

-- 4. Atomic Transaction Example (Salary Revision + Payroll Recalculation)
BEGIN;
    SAVEPOINT sp_before_revision;
    UPDATE payroll_sys.salary_structure 
    SET basic_pay = 105000, hra = 52500 
    WHERE emp_id = 2;

    CALL payroll_sys.sp_generate_monthly_payroll(2, 10, 2026, 22);
COMMIT;
