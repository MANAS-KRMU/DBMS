# Phase 1: Data Modeling & Schema Design

## 1.1 Entity-Relationship (ER) Model & Cardinalities

```text
+-------------------+         1:N         +---------------------+
|    DEPARTMENT     |-------------------->|      EMPLOYEE       |
+-------------------+                     +---------------------+
| PK dept_id        |                        |  |  |  |
|    dept_name      |       +----------------+  |  |  +----------------+
|    location       |       | 1:N               |  | 1:1               | 1:N
+-------------------+       v                   |  v                   v
                  +-------------------+         | +-------------------+ +-------------------+
                  |    ATTENDANCE     |         | | SALARY_STRUCTURE  | |      PAYROLL      |
                  +-------------------+         | +-------------------+ +-------------------+
                  | PK attendance_id  |         | | PK structure_id   | | PK payroll_id     |
                  | FK emp_id         |         | | FK emp_id (UQ)    | | FK emp_id         |
                  |    att_date       |         | |    basic_pay      | |    pay_month      |
                  |    check_in       |         | |    hra            | |    pay_year       |
                  |    check_out      |         | |    special_allow  | |    working_days   |
                  |    status         |         | |    pf_deduction   | |    present_days   |
                  |    is_late        |         | |    prof_tax       | |    lop_days       |
                  +-------------------+         | |    effective_from | |    gross_earnings |
                                                | +-------------------+ |    total_deductions|
                                                |                       |    tds_tax        |
                                                | 1:N                   |    net_salary     |
                                                v                       |    payment_status |
                                      +-------------------+             |    generated_at   |
                                      |   LEAVE_REQUEST   |             +-------------------+
                                      +-------------------+
                                      | PK leave_id       |
                                      | FK emp_id         |
                                      |    leave_type     |
                                      |    start_date     |
                                      |    end_date       |
                                      |    reason         |
                                      |    status         |
                                      | FK approved_by    |
                                      +-------------------+
```

## 1.2 Normalization Analysis (Up to 3NF)
- **1NF (First Normal Form):** All attributes contain atomic values (`check_in` and `check_out` are separated; `pay_month` and `pay_year` are atomic integers). Every table has a surrogate primary key (`SERIAL`).
- **2NF (Second Normal Form):** Every table uses a single-column primary key (`dept_id`, `emp_id`, `attendance_id`, `leave_id`, `structure_id`, `payroll_id`), eliminating any partial dependencies on composite keys.
- **3NF (Third Normal Form):** Transitive dependencies are removed:
  - Department details (`dept_name`, `location`) are separated into `DEPARTMENT` rather than repeated in `EMPLOYEE`.
  - Static compensation components (`basic_pay`, `hra`, `pf_deduction`) are isolated in `SALARY_STRUCTURE` rather than duplicated across monthly `PAYROLL` rows, while `PAYROLL` stores only computed monthly figures (`gross_earnings`, `tds_tax`, `net_salary`) that depend strictly on `(emp_id, pay_month, pay_year)`.

## 1.3 Final Relational Schema (Locked for Phases 2-5)

| Table Name | Primary Key | Foreign Keys | Key Constraints & Business Rules |
| :--- | :--- | :--- | :--- |
| `department` | `dept_id` | — | `dept_name` UNIQUE NOT NULL |
| `employee` | `emp_id` | `dept_id` -> `department(dept_id)` | `email` UNIQUE, `pan_number` UNIQUE, `db_username` UNIQUE, `role` IN (`'HR_ADMIN'`, `'EMPLOYEE'`) |
| `salary_structure` | `structure_id` | `emp_id` -> `employee(emp_id)` | `emp_id` UNIQUE (1:1 active structure), `basic_pay > 0`, `hra >= 0` |
| `attendance` | `attendance_id` | `emp_id` -> `employee(emp_id)` | UNIQUE (`emp_id`, `att_date`), `status` IN (`'PRESENT'`, `'HALF_DAY'`, `'ABSENT'`, `'ON_LEAVE'`) |
| `leave_request` | `leave_id` | `emp_id` -> `employee(emp_id)`, `approved_by` -> `employee(emp_id)` | `end_date >= start_date`, `leave_type` IN (`'CL'`, `'SL'`, `'PL'`), `status` IN (`'PENDING'`, `'APPROVED'`, `'REJECTED'`) |
| `payroll` | `payroll_id` | `emp_id` -> `employee(emp_id)` | UNIQUE (`emp_id`, `pay_month`, `pay_year`), `net_salary >= 0`, `payment_status` IN (`'PROCESSED'`, `'PAID'`) |
