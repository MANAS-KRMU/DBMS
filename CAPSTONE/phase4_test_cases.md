# Phase 4: Test Case Matrix & Execution Results

| Test ID | Category | Test Scenario & SQL / Action | Expected Behavior | Actual Result & DB Error/Output | Status |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **TC-01** | **Valid** | HR runs `CALL sp_generate_monthly_payroll(2, 10, 2026, 22)` | Computes gross ₹1,85,000, TDS ₹23,010, Net ₹1,50,390 | Row inserted into `payroll` with `PROCESSED` status | **PASS** |
| **TC-02** | **Invalid** | Insert negative basic salary: `INSERT INTO salary_structure ... VALUES (..., -5000, ...)` | Reject via `CHECK (basic_pay > 0)` | `ERROR: new row for relation "salary_structure" violates check constraint` | **PASS** |
| **TC-03** | **Invalid** | Duplicate attendance entry for `emp_id=2` on `'2026-10-01'` | Reject via `UNIQUE (emp_id, att_date)` | `ERROR: duplicate key value violates unique constraint "uq_emp_att_date"` | **PASS** |
| **TC-04** | **Trigger** | Insert overlapping leave `'2026-08-11'` to `'2026-08-13'` for `emp_id=3` (already on leave Aug 10–11) | Trigger `trg_validate_leave_overlap` blocks insert | `ERROR: Leave overlap detected for emp_id 3 between 2026-08-11 and 2026-08-13` | **PASS** |
| **TC-05** | **Trigger** | Mark `emp_id=3` as `'PRESENT'` on `'2026-08-10'` (approved leave date) | Trigger `trg_validate_attendance` blocks conflict | `ERROR: Employee 3 is on APPROVED leave on 2026-08-10; cannot mark PRESENT` | **PASS** |
| **TC-06** | **Boundary** | Check-in at `'09:30:00'` vs `'09:30:01'` | `09:30:00` -> `is_late = FALSE`; `09:30:01` -> `is_late = TRUE` | Exact boundary respected by `fn_validate_attendance` | **PASS** |
| **TC-07** | **Security** | Connect as `emp_rohan` and run `SELECT * FROM payroll;` | RLS filters output to only `emp_id = 2` (3 rows instead of 30) | Returned only Rohan Verma's 3 payslips | **PASS** |
| **TC-08** | **Security** | Connect as `emp_rohan` and run `UPDATE payroll SET net_salary = 999999;` | Block unauthorized write via RBAC `GRANT` | `ERROR: permission denied for table payroll` | **PASS** |
| **TC-09** | **Transaction** | Start `BEGIN`, update salary, raise error in payroll proc, catch & `ROLLBACK` | Salary update rolled back; database remains consistent | `basic_pay` remained unchanged at pre-transaction value | **PASS** |
