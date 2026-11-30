import psycopg2
from psycopg2 import sql
import getpass
import sys

DB_CONFIG = {
    "dbname": "nexatech_db",
    "host": "localhost",
    "port": "5432"
}

def get_connection(username, password):
    try:
        conn = psycopg2.connect(user=username, password=password, **DB_CONFIG)
        conn.autocommit = False  # Enforce explicit transaction control
        return conn
    except psycopg2.Error as e:
        print(f"\n[AUTH ERROR] Connection failed: {e}")
        sys.exit(1)

def fetch_user_profile(conn):
    with conn.cursor() as cur:
        cur.execute("SET search_path TO payroll_sys;")
        cur.execute("""
            SELECT emp_id, emp_code, full_name, role, designation 
            FROM employee WHERE db_username = current_user;
        """)
        return cur.fetchone()

def view_salary_slip(conn, emp_id, month, year):
    with conn.cursor() as cur:
        cur.execute("""
            SELECT e.emp_code, e.full_name, e.pan_number, p.working_days, p.present_days,
                   p.lop_days, s.basic_pay, s.hra, s.special_allowance, p.gross_earnings,
                   s.pf_deduction, s.prof_tax, p.tds_tax, p.total_deductions, p.net_salary
            FROM payroll p
            JOIN employee e ON p.emp_id = e.emp_id
            JOIN salary_structure s ON e.emp_id = s.emp_id
            WHERE p.emp_id = %s AND p.pay_month = %s AND p.pay_year = %s;
        """, (emp_id, month, year))
        row = cur.fetchone()
        if not row:
            print("\nNo payslip found (or unauthorized access blocked by RLS).")
            return
        print("\n" + "="*55)
        print(f" NEXATECH INDIA PVT LTD - SALARY SLIP ({month:02d}/{year})")
        print("="*55)
        print(f" Employee : {row[1]} ({row[0]}) | PAN: {row[2]}")
        print(f" Days     : Working: {row[3]} | Paid: {row[4]} | LOP: {row[5]}")
        print("-"*55)
        print(f" Basic Pay         : ₹{row[6]:>10,.2f}")
        print(f" HRA               : ₹{row[7]:>10,.2f}")
        print(f" Special Allowance : ₹{row[8]:>10,.2f}")
        print(f" GROSS EARNINGS    : ₹{row[9]:>10,.2f}")
        print("-"*55)
        print(f" Provident Fund    : ₹{row[10]:>10,.2f}")
        print(f" Professional Tax  : ₹{row[11]:>10,.2f}")
        print(f" Income Tax (TDS)  : ₹{row[12]:>10,.2f}")
        print(f" TOTAL DEDUCTIONS  : ₹{row[13]:>10,.2f}")
        print("="*55)
        print(f" NET PAYABLE       : ₹{row[14]:>10,.2f}")
        print("="*55)

def view_attendance_summary(conn, month, year):
    with conn.cursor() as cur:
        cur.execute("""
            SELECT e.emp_code, e.full_name,
                   COUNT(*) FILTER (WHERE a.status = 'PRESENT') AS present,
                   COUNT(*) FILTER (WHERE a.status = 'ON_LEAVE') AS leaves,
                   COUNT(*) FILTER (WHERE a.status = 'ABSENT') AS lop,
                   COUNT(*) FILTER (WHERE a.is_late = TRUE) AS late_marks
            FROM employee e
            LEFT JOIN attendance a ON e.emp_id = a.emp_id
                AND EXTRACT(MONTH FROM a.att_date) = %s
                AND EXTRACT(YEAR FROM a.att_date) = %s
            GROUP BY e.emp_code, e.full_name
            ORDER BY e.emp_code;
        """, (month, year))
        rows = cur.fetchall()
        print(f"\n{'Code':<8} {'Name':<20} {'Present':<8} {'Leave':<8} {'LOP':<6} {'Late':<6}")
        print("-" * 60)
        for r in rows:
            print(f"{r[0]:<8} {r[1]:<20} {r[2]:<8} {r[3]:<8} {r[4]:<6} {r[5]:<6}")

def hr_run_payroll_transaction(conn):
    try:
        emp_id = int(input("Enter Employee ID: "))
        month = int(input("Enter Month (1-12): "))
        year = int(input("Enter Year (e.g., 2026): "))
        with conn.cursor() as cur:
            cur.execute("CALL payroll_sys.sp_generate_monthly_payroll(%s, %s, %s, 22);", (emp_id, month, year))
        conn.commit()
        print(f"[COMMIT] Payroll successfully generated for Emp ID {emp_id} ({month:02d}/{year}).")
    except Exception as e:
        conn.rollback()
        print(f"[ROLLBACK] Transaction failed safely: {e}")

def hr_revise_salary_transaction(conn):
    try:
        emp_id = int(input("Enter Employee ID: "))
        new_basic = float(input("Enter New Basic Pay (₹): "))
        new_hra = float(input("Enter New HRA (₹): "))
        with conn.cursor() as cur:
            cur.execute("""
                UPDATE payroll_sys.salary_structure 
                SET basic_pay = %s, hra = %s WHERE emp_id = %s;
            """, (new_basic, new_hra, emp_id))
            if cur.rowcount == 0:
                raise ValueError("Employee ID not found.")
        conn.commit()
        print("[COMMIT] Salary structure updated successfully.")
    except Exception as e:
        conn.rollback()
        print(f"[ROLLBACK] Invalid update rolled back: {e}")

def main():
    print("=== NEXATECH PAYROLL & ATTENDANCE DBMS PORTAL ===")
    username = input("DB Username (e.g., hr_admin_user / emp_rohan): ").strip()
    password = getpass.getpass("DB Password: ")

    conn = get_connection(username, password)
    profile = fetch_user_profile(conn)
    if not profile:
        print("User profile not mapped in employee table.")
        return

    emp_id, emp_code, full_name, role, designation = profile
    print(f"\nLogged in as: {full_name} ({emp_code}) | Role: [{role}] | {designation}")

    while True:
        if role == "HR_ADMIN":
            print("\n--- HR ADMIN MENU ---")
            print("1. View Monthly Attendance Summary (All Employees)")
            print("2. View Any Employee Salary Slip")
            print("3. Run Monthly Payroll (Transactional)")
            print("4. Revise Employee Salary (Transactional)")
            print("5. Exit")
            choice = input("Select option: ")
            if choice == "1":
                m, y = int(input("Month: ")), int(input("Year: "))
                view_attendance_summary(conn, m, y)
            elif choice == "2":
                target_id = int(input("Target Employee ID: "))
                m, y = int(input("Month: ")), int(input("Year: "))
                view_salary_slip(conn, target_id, m, y)
            elif choice == "3":
                hr_run_payroll_transaction(conn)
            elif choice == "4":
                hr_revise_salary_transaction(conn)
            elif choice == "5":
                break
        else:
            print("\n--- EMPLOYEE SELF-SERVICE MENU ---")
            print("1. View My Monthly Attendance Summary")
            print("2. View My Salary Slip")
            print("3. Exit")
            choice = input("Select option: ")
            if choice == "1":
                m, y = int(input("Month: ")), int(input("Year: "))
                view_attendance_summary(conn, m, y)
            elif choice == "2":
                m, y = int(input("Month: ")), int(input("Year: "))
                view_salary_slip(conn, emp_id, m, y)
            elif choice == "3":
                break

    conn.close()

if __name__ == "__main__":
    main()
