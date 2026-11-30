# NexaTech Payroll & Attendance Management System (Full-Lifecycle DBMS Project)

An end-to-end relational database application built on **PostgreSQL** and **Python**, demonstrating ER modeling, 3NF normalization, PL/pgSQL procedural logic, query optimization, Row-Level Security (RBAC), ACID transaction management, and a role-based CLI portal.

## Project Structure
- `phase1_schema_design.md` — ER Diagram, 3NF normalization proof, and relational schema specification.
- `phase2_setup.sql` — DDL schema creation, validation triggers, TDS/Payroll stored procedures, and 3-month seed data (10 employees).
- `phase3_reports.sql` — Analytical reporting queries (Attendance Summary, Salary Slips, Late-Marks Audit) + Index creation & `EXPLAIN ANALYZE` optimization proof.
- `phase4_security.sql` — Database roles (`role_hr_admin`, `role_employee`), Row-Level Security (RLS) policies, and ACID transaction blocks.
- `phase4_test_cases.md` — Comprehensive test matrix covering valid, invalid, boundary, trigger, security, and rollback test cases.
- `app.py` — Unified Python CLI application connecting directly to the PostgreSQL backend.
- `requirements.txt` — Python dependencies.

## Setup & Deployment Instructions

1. **Install Prerequisites:**
   - PostgreSQL 15+
   - Python 3.10+
   ```bash
   pip install -r requirements.txt
   ```

2. **Initialize & Configure the Database:**
   ```bash
   createdb nexatech_db
   psql -d nexatech_db -f phase2_setup.sql
   psql -d nexatech_db -f phase3_reports.sql
   psql -d nexatech_db -f phase4_security.sql
   ```

3. **Run the Integrated CLI Application:**
   ```bash
   python app.py
   ```
   - **HR Admin Login:** `hr_admin_user` / `HrPass@2026`
   - **Employee Login:** `emp_rohan` / `EmpPass@2026`

## Real-World Enterprise Scaling Report (10,000+ Employees)
1. **Declarative Table Partitioning:** At 10,000 employees, `attendance` generates ~2.6 million rows/year. Range-partitioning `attendance` by `att_date` keeps active B-tree indexes compact in RAM and enables instant archival of older years without table locks.
2. **Connection Pooling & Session-Based RLS:** Instead of creating individual PostgreSQL roles per employee at 10,000+ scale, deploy **PgBouncer** with a single application service role and pass the authenticated user's `emp_id` via session variables (`SET LOCAL app.current_emp_id = '1002';`) evaluated inside RLS policies.
3. **Batch Payroll Processing & Read Replicas:** Process `sp_generate_monthly_payroll` in asynchronous worker batches grouped by `dept_id` to minimize row-lock contention, while routing heavy analytical reports to a streaming **Read Replica**.
4. **Immutable Audit Logging:** Attach an `AFTER UPDATE` trigger on `salary_structure` and `payroll` writing to an append-only `audit_log` table to satisfy statutory financial compliance.
