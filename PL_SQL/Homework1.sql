-- ============================================================
-- Lab 1: Work scenario with Oracle SQL Dev
-- Bialystok University of Technology - Faculty of Computer Science
-- Advanced Databases and Data Warehouses
-- Student: Sergio Rodríguez Martínez
-- ============================================================


-- ============================================================
-- ASSIGNMENT 1: Creating table and loading data
-- ============================================================

CREATE TABLE TEMP (
    ORDERNUMBER       NUMBER,
    QUANTITYORDERED   NUMBER,
    PRICEEACH         NUMBER(10,2),
    ORDERLINENUMBER   NUMBER,
    SALES             NUMBER(10,2),
    ORDERDATE         DATE,
    STATUS            VARCHAR2(50),
    QTR_ID            NUMBER,
    MONTH_ID          NUMBER,
    YEAR_ID           NUMBER,
    PRODUCTLINE       VARCHAR2(100),
    MSRP              NUMBER(10,2),
    PRODUCTCODE       VARCHAR2(50),
    CUSTOMERNAME      VARCHAR2(100),
    PHONE             VARCHAR2(50),
    ADDRESSLINE1      VARCHAR2(200),
    ADDRESSLINE2      VARCHAR2(200),
    CITY              VARCHAR2(100),
    STATE             VARCHAR2(50),
    POSTALCODE        VARCHAR2(20),
    COUNTRY           VARCHAR2(100)
);

-- Verify row count (should be ~2823)
SELECT COUNT(*) FROM TEMP;
SELECT * FROM TEMP WHERE ROWNUM <= 5;


-- ============================================================
-- ASSIGNMENT 2: Normalization
-- ============================================================

-- Product lines
CREATE TABLE PRODUCT_LINES (
    product_line_id   NUMBER PRIMARY KEY,
    product_line_name VARCHAR2(100) UNIQUE NOT NULL
);

-- Products
CREATE TABLE PRODUCTS (
    product_id       NUMBER PRIMARY KEY,
    product_code     VARCHAR2(50) UNIQUE NOT NULL,
    product_line_id  NUMBER,
    msrp             NUMBER(10,2),
    CONSTRAINT fk_product_line FOREIGN KEY (product_line_id)
        REFERENCES PRODUCT_LINES(product_line_id)
);

-- Customers
CREATE TABLE CUSTOMERS (
    customer_id        NUMBER PRIMARY KEY,
    customer_name      VARCHAR2(100) UNIQUE NOT NULL,
    phone              VARCHAR2(50),
    address_line1      VARCHAR2(200),
    address_line2      VARCHAR2(200),
    city               VARCHAR2(100),
    state              VARCHAR2(50),
    postal_code        VARCHAR2(20),
    country            VARCHAR2(100),
    territory          VARCHAR2(50),
    contact_lastname   VARCHAR2(100),
    contact_firstname  VARCHAR2(100)
);

-- Orders
CREATE TABLE ORDERS (
    order_id      NUMBER PRIMARY KEY,
    order_number  NUMBER UNIQUE NOT NULL,
    order_date    DATE,
    status        VARCHAR2(50),
    dealsize      VARCHAR2(20),
    customer_id   NUMBER,
    CONSTRAINT fk_customer FOREIGN KEY (customer_id)
        REFERENCES CUSTOMERS(customer_id)
);

-- Order items
CREATE TABLE ORDER_ITEMS (
    order_item_id     NUMBER PRIMARY KEY,
    order_id          NUMBER,
    product_id        NUMBER,
    quantity_ordered  NUMBER,
    price_each        NUMBER(10,2),
    sales             NUMBER(10,2),
    order_line_number NUMBER,
    CONSTRAINT fk_order   FOREIGN KEY (order_id)   REFERENCES ORDERS(order_id),
    CONSTRAINT fk_product FOREIGN KEY (product_id) REFERENCES PRODUCTS(product_id),
    CONSTRAINT order_item_uk UNIQUE (order_id, order_line_number)
);

-- Verify tables were created
SELECT table_name FROM user_tables
WHERE table_name IN ('PRODUCT_LINES','PRODUCTS','CUSTOMERS','ORDERS','ORDER_ITEMS');


-- ============================================================
-- ASSIGNMENT 3: Create sequences
-- ============================================================

CREATE SEQUENCE seq_product_lines;
CREATE SEQUENCE seq_products;
CREATE SEQUENCE seq_customers;
CREATE SEQUENCE seq_orders;
CREATE SEQUENCE seq_order_items;


-- ============================================================
-- ASSIGNMENT 4: Package
-- ============================================================

-- Package specification
CREATE OR REPLACE PACKAGE pkg_load_data AS
    PROCEDURE load_normalized_data;
    FUNCTION get_customer_total_sales(p_customer_id NUMBER) RETURN NUMBER;
    FUNCTION get_product_total_quantity(p_product_id NUMBER) RETURN NUMBER;
END pkg_load_data;
/

-- Package body
CREATE OR REPLACE PACKAGE BODY pkg_load_data AS

    PROCEDURE load_normalized_data IS
    BEGIN
        -- 1. Product lines
        MERGE INTO PRODUCT_LINES pl
        USING (SELECT DISTINCT PRODUCTLINE AS line_name FROM TEMP) src
        ON (pl.product_line_name = src.line_name)
        WHEN NOT MATCHED THEN
            INSERT (product_line_id, product_line_name)
            VALUES (seq_product_lines.NEXTVAL, src.line_name);

        -- 2. Products (group by product_code to avoid duplicates)
        MERGE INTO PRODUCTS p
        USING (
            SELECT
                PRODUCTCODE,
                MIN(PRODUCTLINE) AS PRODUCTLINE,
                MIN(MSRP)        AS MSRP
            FROM TEMP
            GROUP BY PRODUCTCODE
        ) src
        ON (p.product_code = src.PRODUCTCODE)
        WHEN NOT MATCHED THEN
            INSERT (product_id, product_code, product_line_id, msrp)
            VALUES (
                seq_products.NEXTVAL,
                src.PRODUCTCODE,
                (SELECT product_line_id FROM PRODUCT_LINES
                 WHERE product_line_name = src.PRODUCTLINE),
                src.MSRP
            );

        -- 3. Customers (group by customer_name to avoid duplicates)
        MERGE INTO CUSTOMERS c
        USING (
            SELECT
                CUSTOMERNAME,
                MIN(PHONE)          AS PHONE,
                MIN(ADDRESSLINE1)   AS ADDRESSLINE1,
                MIN(ADDRESSLINE2)   AS ADDRESSLINE2,
                MIN(CITY)           AS CITY,
                MIN(STATE)          AS STATE,
                MIN(POSTALCODE)     AS POSTALCODE,
                MIN(COUNTRY)        AS COUNTRY,
                MIN(TERRITORY)      AS TERRITORY,
                MIN(CONTACTLASTNAME)  AS CONTACTLASTNAME,
                MIN(CONTACTFIRSTNAME) AS CONTACTFIRSTNAME
            FROM TEMP
            GROUP BY CUSTOMERNAME
        ) src
        ON (c.customer_name = src.CUSTOMERNAME)
        WHEN NOT MATCHED THEN
            INSERT (customer_id, customer_name, phone, address_line1, address_line2,
                    city, state, postal_code, country, territory,
                    contact_lastname, contact_firstname)
            VALUES (
                seq_customers.NEXTVAL,
                src.CUSTOMERNAME, src.PHONE, src.ADDRESSLINE1, src.ADDRESSLINE2,
                src.CITY, src.STATE, src.POSTALCODE, src.COUNTRY, src.TERRITORY,
                src.CONTACTLASTNAME, src.CONTACTFIRSTNAME
            );

        -- 4. Orders (group by order_number to guarantee uniqueness)
        MERGE INTO ORDERS o
        USING (
            SELECT
                t.ORDERNUMBER,
                MIN(t.ORDERDATE) AS ORDERDATE,
                MIN(t.STATUS)    AS STATUS,
                MIN(t.DEALSIZE)  AS DEALSIZE,
                c.customer_id
            FROM TEMP t
            JOIN CUSTOMERS c ON c.customer_name = t.CUSTOMERNAME
            GROUP BY t.ORDERNUMBER, c.customer_id
        ) src
        ON (o.order_number = src.ORDERNUMBER)
        WHEN NOT MATCHED THEN
            INSERT (order_id, order_number, order_date, status, dealsize, customer_id)
            VALUES (
                seq_orders.NEXTVAL,
                src.ORDERNUMBER, src.ORDERDATE, src.STATUS, src.DEALSIZE, src.customer_id
            );

        -- 5. Order items (use DISTINCT to avoid duplicate lines)
        MERGE INTO ORDER_ITEMS oi
        USING (
            SELECT DISTINCT
                o.order_id,
                p.product_id,
                t.QUANTITYORDERED,
                t.PRICEEACH,
                t.SALES,
                t.ORDERLINENUMBER
            FROM TEMP t
            JOIN ORDERS   o ON o.order_number = t.ORDERNUMBER
            JOIN PRODUCTS p ON p.product_code = t.PRODUCTCODE
        ) src
        ON (oi.order_id = src.order_id AND oi.order_line_number = src.ORDERLINENUMBER)
        WHEN NOT MATCHED THEN
            INSERT (order_item_id, order_id, product_id,
                    quantity_ordered, price_each, sales, order_line_number)
            VALUES (
                seq_order_items.NEXTVAL,
                src.order_id, src.product_id,
                src.QUANTITYORDERED, src.PRICEEACH, src.SALES, src.ORDERLINENUMBER
            );

    END load_normalized_data;

    -- Functions remain unchanged
    FUNCTION get_customer_total_sales(p_customer_id NUMBER) RETURN NUMBER IS
        v_total NUMBER;
    BEGIN
        SELECT SUM(oi.sales) INTO v_total
        FROM ORDER_ITEMS oi
        JOIN ORDERS o ON oi.order_id = o.order_id
        WHERE o.customer_id = p_customer_id;
        RETURN NVL(v_total, 0);
    END;

    FUNCTION get_product_total_quantity(p_product_id NUMBER) RETURN NUMBER IS
        v_total NUMBER;
    BEGIN
        SELECT SUM(quantity_ordered) INTO v_total
        FROM ORDER_ITEMS
        WHERE product_id = p_product_id;
        RETURN NVL(v_total, 0);
    END;

END pkg_load_data;
/

-- Verify row counts
SELECT COUNT(*) FROM PRODUCT_LINES;
SELECT COUNT(*) FROM PRODUCTS;
SELECT COUNT(*) FROM CUSTOMERS;
SELECT COUNT(*) FROM ORDERS;
SELECT COUNT(*) FROM ORDER_ITEMS;

-- ORDER_ITEMS count should equal the TEMP count
SELECT COUNT(*) FROM TEMP;


-- ============================================================
-- ASSIGNMENT 5: Additional Trigger
-- ============================================================

-- Audit table
CREATE TABLE ORDERS_AUDIT (
    audit_id    NUMBER PRIMARY KEY,
    order_id    NUMBER,
    action      VARCHAR2(10),
    old_status  VARCHAR2(50),
    new_status  VARCHAR2(50),
    change_date DATE,
    changed_by  VARCHAR2(50)
);

CREATE SEQUENCE seq_orders_audit;

-- Trigger: fires after every status UPDATE on ORDERS
CREATE OR REPLACE TRIGGER trg_orders_audit
AFTER UPDATE OF status ON ORDERS
FOR EACH ROW
BEGIN
    INSERT INTO ORDERS_AUDIT
        (audit_id, order_id, action, old_status, new_status, change_date, changed_by)
    VALUES
        (seq_orders_audit.NEXTVAL, :OLD.order_id, 'UPDATE',
         :OLD.status, :NEW.status, SYSDATE, USER);
END;
/

-- Test: update a couple of orders
UPDATE ORDERS SET status = 'Shipped'   WHERE order_number = 10107;
UPDATE ORDERS SET status = 'Cancelled' WHERE order_number = 10108;
COMMIT;

-- Verify the audit log
SELECT * FROM ORDERS_AUDIT;

-- Sample data verification queries
SELECT * FROM PRODUCT_LINES  WHERE ROWNUM <= 10;
SELECT * FROM PRODUCTS        WHERE ROWNUM <= 10;
SELECT * FROM CUSTOMERS       WHERE ROWNUM <= 10;
SELECT * FROM ORDERS          WHERE ROWNUM <= 10;
SELECT * FROM ORDER_ITEMS     WHERE ROWNUM <= 10;
