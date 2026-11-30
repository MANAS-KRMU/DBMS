-- ============================================================================
-- PHASE 3: ANALYTICAL QUERIES, REPORTING & QUERY OPTIMIZATION
-- ============================================================================

SET search_path TO payroll_sys;

-- REPORT 1: Monthly Attendance Summary (October 2026)
SELECT 
    e.emp_code,
    e.full_name,
    d.dept_name,
    COUNT(*) FILTER (WHERE a.status = 'PRESENT') AS present_days,
    COUNT(*) FILTER (WHERE a.status = 'ON_LEAVE') AS approved_leaves,
    COUNT(*) FILTER (WHERE a.status = 'ABSENT') AS lop_absences,
    COUNT(*) FILTER (WHERE a.is_late = TRUE) AS late_marks
FROM employee e
JOIN department d ON e.dept_id = d.dept_id
LEFT JOIN attendance a ON e.emp_id = a.emp_id 
    AND a.att_date BETWEEN '2026-10-01' AND '2026-10-31'
GROUP BY e.emp_code, e.full_name, d.dept_name
ORDER BY e.emp_code;

-- REPORT 2: Detailed Employee Salary Slip (October 2026)
SELECT 
    e.emp_code,
    e.full_name,
    e.pan_number,
    d.dept_name,
    p.pay_month || '/' || p.pay_year AS pay_period,
    p.working_days,
    p.present_days,
    p.lop_days,
    s.basic_pay,
    s.hra,
    s.special_allowance,
    p.gross_earnings,
    s.pf_deduction,
    s.prof_tax,
    p.tds_tax,
    p.total_deductions,
    p.net_salary,
    p.payment_status
FROM payroll p
JOIN employee e ON p.emp_id = e.emp_id
JOIN department d ON e.dept_id = d.dept_id
JOIN salary_structure s ON e.emp_id = s.emp_id
WHERE p.pay_month = 10 AND p.pay_year = 2026
ORDER BY e.emp_code;

-- REPORT 3: Late-Marks & Punctuality Audit Report (Q3: Aug-Oct 2026)
SELECT 
    e.emp_code,
    e.full_name,
    d.dept_name,
    COUNT(a.attendance_id) AS total_late_days,
    ROUND(AVG(EXTRACT(EPOCH FROM (a.check_in - TIME '09:30:00')) / 60), 1) AS avg_mins_late,
    MAX(a.check_in) AS latest_arrival
FROM attendance a
JOIN employee e ON a.emp_id = e.emp_id
JOIN department d ON e.dept_id = d.dept_id
WHERE a.is_late = TRUE
  AND a.att_date BETWEEN '2026-08-01' AND '2026-10-31'
GROUP BY e.emp_code, e.full_name, d.dept_name
HAVING COUNT(a.attendance_id) >= 3
ORDER BY total_late_days DESC, avg_mins_late DESC;

-- ============================================================================
-- QUERY OPTIMIZATION: BEFORE vs AFTER INDEXING
-- ============================================================================

-- BEFORE INDEXING: Inspect Execution Plan
EXPLAIN (ANALYZE, BUFFERS)
SELECT e.emp_code, e.full_name, COUNT(a.attendance_id)
FROM payroll_sys.attendance a
JOIN payroll_sys.employee e ON a.emp_id = e.emp_id
WHERE a.is_late = TRUE AND a.att_date BETWEEN '2026-08-01' AND '2026-10-31'
GROUP BY e.emp_code, e.full_name;

-- CREATE OPTIMIZATION INDEXES
CREATE INDEX idx_attendance_late_date ON payroll_sys.attendance (att_date, emp_id) WHERE is_late = TRUE;
CREATE INDEX idx_attendance_emp_date ON payroll_sys.attendance (emp_id, att_date);
CREATE INDEX idx_payroll_period_emp ON payroll_sys.payroll (pay_year, pay_month, emp_id);
CREATE INDEX idx_employee_dept ON payroll_sys.employee (dept_id);

ANALYZE payroll_sys.attendance;
ANALYZE payroll_sys.payroll;

-- AFTER INDEXING: Re-run Execution Plan
EXPLAIN (ANALYZE, BUFFERS)
SELECT e.emp_code, e.full_name, COUNT(a.attendance_id)
FROM payroll_sys.attendance a
JOIN payroll_sys.employee e ON a.emp_id = e.emp_id
WHERE a.is_late = TRUE AND a.att_date BETWEEN '2026-08-01' AND '2026-10-31'
GROUP BY e.emp_code, e.full_name;
