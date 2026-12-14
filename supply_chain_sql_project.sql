create database supply_chain_management;
show tables;
-- =====================================================================
-- 1. AGGREGATION
-- =====================================================================

-- Total orders, revenue and average delay
SELECT COUNT(*)                 AS total_orders,
       ROUND(SUM(Revenue), 2)   AS total_revenue,
       ROUND(AVG(Delay_Days), 2) AS avg_delay_days
FROM fact_orders;

--  Number of orders per delivery status
SELECT Delivery_Status, COUNT(*) AS orders
FROM fact_orders
GROUP BY Delivery_Status;

-- Revenue and units by ship mode, highest revenue first
SELECT Ship_Mode,
       SUM(Order_Quantity)     AS units,
       ROUND(SUM(Revenue), 2)  AS revenue
FROM fact_orders
GROUP BY Ship_Mode
ORDER BY revenue DESC;

-- Monthly revenue and order count
SELECT YEAR(Order_Date)  AS yr,
       MONTH(Order_Date) AS mth,
       COUNT(*)          AS orders,
       ROUND(SUM(Revenue), 2) AS revenue
FROM fact_orders
GROUP BY YEAR(Order_Date), MONTH(Order_Date)
ORDER BY yr, mth;

--  HAVING: carriers with more than 500 orders and average delay above 1 day
SELECT Carrier,
       COUNT(*)                  AS orders,
       ROUND(AVG(Delay_Days), 2) AS avg_delay
FROM fact_orders
GROUP BY Carrier
HAVING COUNT(*) > 500 AND AVG(Delay_Days) > 1
ORDER BY avg_delay DESC;

-- Profit and margin % by product category
SELECT p.Category,
       ROUND(SUM(o.Revenue), 2)                              AS revenue,
       ROUND(SUM(o.Revenue - o.COGS - o.Shipping_Cost), 2)   AS profit,
       ROUND(100 * SUM(o.Revenue - o.COGS - o.Shipping_Cost) / SUM(o.Revenue), 2) AS margin_pct
FROM fact_orders o
JOIN dim_product p ON p.Product_ID = o.Product_ID
GROUP BY p.Category
ORDER BY profit DESC;


-- =====================================================================
-- 2. WINDOW FUNCTIONS
-- =====================================================================

-- Number each customer's orders from newest to oldest
SELECT Customer_ID, Order_ID, Order_Date, Revenue,
       ROW_NUMBER() OVER (PARTITION BY Customer_ID ORDER BY Order_Date DESC) AS order_no
FROM fact_orders
ORDER BY Customer_ID, order_no
LIMIT 50;

--  Rank all products by total revenue
SELECT Product_ID,
       ROUND(SUM(Revenue), 2) AS revenue,
       RANK() OVER (ORDER BY SUM(Revenue) DESC) AS revenue_rank
FROM fact_orders
GROUP BY Product_ID;

-- Top 3 products by revenue inside each category
SELECT *
FROM (
    SELECT p.Category, p.Product_Name,
           ROUND(SUM(o.Revenue), 2) AS revenue,
           DENSE_RANK() OVER (PARTITION BY p.Category ORDER BY SUM(o.Revenue) DESC) AS rnk
    FROM fact_orders o
    JOIN dim_product p ON p.Product_ID = o.Product_ID
    GROUP BY p.Category, p.Product_ID, p.Product_Name
) t
WHERE rnk <= 3;

--  Running (cumulative) revenue by month
WITH monthly AS (
    SELECT DATE_FORMAT(Order_Date, '%Y-%m') AS ym, SUM(Revenue) AS revenue
    FROM fact_orders
    GROUP BY DATE_FORMAT(Order_Date, '%Y-%m')
)
SELECT ym,
       ROUND(revenue, 2) AS revenue,
       ROUND(SUM(revenue) OVER (ORDER BY ym), 2) AS running_total
FROM monthly;

-- LAG: month-over-month revenue change
WITH monthly AS (
    SELECT DATE_FORMAT(Order_Date, '%Y-%m') AS ym, SUM(Revenue) AS revenue
    FROM fact_orders
    GROUP BY DATE_FORMAT(Order_Date, '%Y-%m')
)
SELECT ym,
       ROUND(revenue, 2) AS revenue,
       ROUND(LAG(revenue) OVER (ORDER BY ym), 2) AS prev_month,
       ROUND(100 * (revenue - LAG(revenue) OVER (ORDER BY ym)) / LAG(revenue) OVER (ORDER BY ym), 2) AS growth_pct
FROM monthly;

-- NTILE: split customers into 4 spending groups
SELECT Customer_ID,
       ROUND(total_spend, 2) AS total_spend,
       NTILE(4) OVER (ORDER BY total_spend DESC) AS spend_quartile
FROM (
    SELECT Customer_ID, SUM(Revenue) AS total_spend
    FROM fact_orders
    GROUP BY Customer_ID
) c;


-- =====================================================================
-- 3. JOINS
-- =====================================================================

--  INNER JOIN: orders with product name and category
SELECT o.Order_ID, o.Order_Date, p.Product_Name, p.Category, o.Revenue
FROM fact_orders o
INNER JOIN dim_product p ON p.Product_ID = o.Product_ID
LIMIT 50;

-- 3.2 (Easy) Orders with customer segment and country
SELECT o.Order_ID, c.Customer_Segment, c.Customer_Country, o.Revenue
FROM fact_orders o
JOIN dim_customer c ON c.Customer_ID = o.Customer_ID
LIMIT 50;

-- LEFT JOIN: customers who have never placed an order
SELECT c.Customer_ID, c.Customer_Country, c.Customer_Segment
FROM dim_customer c
LEFT JOIN fact_orders o ON o.Customer_ID = c.Customer_ID
WHERE o.Order_ID IS NULL;

-- Join 4 tables: order, product, supplier and warehouse in one result
SELECT o.Order_ID, p.Product_Name, s.Supplier_Name, w.Warehouse_City, o.Revenue
FROM fact_orders o
JOIN dim_product   p ON p.Product_ID   = o.Product_ID
JOIN dim_supplier  s ON s.Supplier_ID  = o.Supplier_ID
JOIN dim_warehouse w ON w.Warehouse_ID = o.Warehouse_ID
LIMIT 50;

-- Join + GROUP BY: revenue by warehouse region
SELECT w.Warehouse_Region,
       COUNT(*) AS orders,
       ROUND(SUM(o.Revenue), 2) AS revenue
FROM fact_orders o
JOIN dim_warehouse w ON w.Warehouse_ID = o.Warehouse_ID
GROUP BY w.Warehouse_Region
ORDER BY revenue DESC;

--   Self join: pairs of suppliers located in the same city
SELECT a.Supplier_Name AS supplier_1,
       b.Supplier_Name AS supplier_2,
       a.Supplier_City
FROM dim_supplier a
JOIN dim_supplier b
  ON a.Supplier_City = b.Supplier_City
 AND a.Supplier_ID < b.Supplier_ID
ORDER BY a.Supplier_City;


-- =====================================================================
-- 4. VIEWS
-- =====================================================================

--  Product catalogue with margin
CREATE OR REPLACE VIEW v_product_margin AS
SELECT Product_ID, Product_Name, Category, Unit_Cost, Unit_Price,
       ROUND(Unit_Price - Unit_Cost, 2) AS margin,
       ROUND(100 * (Unit_Price - Unit_Cost) / Unit_Price, 1) AS margin_pct
FROM dim_product;

SELECT * FROM v_product_margin ORDER BY margin_pct DESC;

--  Delayed orders only
CREATE OR REPLACE VIEW v_delayed_orders AS
SELECT Order_ID, Customer_ID, Product_ID, Promised_Delivery_Date,
       Actual_Delivery_Date, Delay_Days, Delivery_Status
FROM fact_orders
WHERE Delivery_Status = 'Delayed';

SELECT * FROM v_delayed_orders ORDER BY Delay_Days DESC LIMIT 20;

--  Monthly sales summary
CREATE OR REPLACE VIEW v_monthly_sales AS
SELECT DATE_FORMAT(Order_Date, '%Y-%m') AS ym,
       COUNT(*)                         AS orders,
       SUM(Order_Quantity)              AS units,
       ROUND(SUM(Revenue), 2)           AS revenue
FROM fact_orders
GROUP BY DATE_FORMAT(Order_Date, '%Y-%m');

SELECT * FROM v_monthly_sales ORDER BY ym;

-- Full order details (joins in one view)
CREATE OR REPLACE VIEW v_order_details AS
SELECT o.Order_ID, o.Order_Date, o.Ship_Mode, o.Delivery_Status, o.Revenue,
       p.Product_Name, p.Category,
       c.Customer_Segment, c.Customer_Country,
       s.Supplier_Name,
       w.Warehouse_City
FROM fact_orders o
JOIN dim_product   p ON p.Product_ID   = o.Product_ID
JOIN dim_customer  c ON c.Customer_ID  = o.Customer_ID
JOIN dim_supplier  s ON s.Supplier_ID  = o.Supplier_ID
JOIN dim_warehouse w ON w.Warehouse_ID = o.Warehouse_ID;

SELECT Category, COUNT(*) AS orders FROM v_order_details GROUP BY Category;

-- Supplier performance
CREATE OR REPLACE VIEW v_supplier_performance AS
SELECT s.Supplier_ID, s.Supplier_Name, s.Supplier_Tier,
       COUNT(o.Order_ID)                                  AS orders,
       ROUND(AVG(o.Delay_Days), 2)                        AS avg_delay_days,
       ROUND(100 * AVG(o.Delivery_Status = 'On-Time'), 1) AS on_time_pct
FROM dim_supplier s
LEFT JOIN fact_orders o ON o.Supplier_ID = s.Supplier_ID
GROUP BY s.Supplier_ID, s.Supplier_Name, s.Supplier_Tier;

SELECT * FROM v_supplier_performance ORDER BY on_time_pct DESC;

-- Inventory items at or below reorder level (latest snapshot)
CREATE OR REPLACE VIEW v_low_stock AS
SELECT i.Product_ID, p.Product_Name, i.Warehouse_ID, i.Snapshot_Date,
       i.Stock_On_Hand, i.Reorder_Level, i.Safety_Stock,
       CASE WHEN i.Stock_On_Hand <= i.Safety_Stock THEN 'CRITICAL' ELSE 'REORDER' END AS status
FROM fact_inventory i
JOIN dim_product p ON p.Product_ID = i.Product_ID
WHERE i.Snapshot_Date = (SELECT MAX(Snapshot_Date) FROM fact_inventory)
  AND i.Stock_On_Hand <= i.Reorder_Level;

SELECT * FROM v_low_stock;


-- =====================================================================
-- 5. STORED PROCEDURES

-- =====================================================================
DELIMITER //

--  Orders of one customer
DROP PROCEDURE IF EXISTS sp_customer_orders //
CREATE PROCEDURE sp_customer_orders(IN p_customer VARCHAR(15))
BEGIN
    SELECT Order_ID, Order_Date, Product_ID, Order_Quantity, Revenue, Delivery_Status
    FROM fact_orders
    WHERE Customer_ID = p_customer
    ORDER BY Order_Date;
END //

--  Monthly sales for a chosen year
DROP PROCEDURE IF EXISTS sp_sales_by_year //
CREATE PROCEDURE sp_sales_by_year(IN p_year INT)
BEGIN
    SELECT MONTH(Order_Date) AS mth,
           COUNT(*)          AS orders,
           ROUND(SUM(Revenue), 2) AS revenue
    FROM fact_orders
    WHERE YEAR(Order_Date) = p_year
    GROUP BY MONTH(Order_Date)
    ORDER BY mth;
END //

-- Suppliers of a given tier
DROP PROCEDURE IF EXISTS sp_suppliers_by_tier //
CREATE PROCEDURE sp_suppliers_by_tier(IN p_tier CHAR(1))
BEGIN
    SELECT Supplier_ID, Supplier_Name, Supplier_Country, Reliability_Score
    FROM dim_supplier
    WHERE Supplier_Tier = p_tier
    ORDER BY Reliability_Score DESC;
END //

-- Top N products by revenue in a category
DROP PROCEDURE IF EXISTS sp_top_products //
CREATE PROCEDURE sp_top_products(IN p_category VARCHAR(50), IN p_n INT)
BEGIN
    SELECT p.Product_Name, ROUND(SUM(o.Revenue), 2) AS revenue
    FROM fact_orders o
    JOIN dim_product p ON p.Product_ID = o.Product_ID
    WHERE p.Category = p_category
    GROUP BY p.Product_ID, p.Product_Name
    ORDER BY revenue DESC
    LIMIT p_n;
END //

-- OUT parameter: total revenue between two dates
DROP PROCEDURE IF EXISTS sp_revenue_between //
CREATE PROCEDURE sp_revenue_between(IN p_from DATE, IN p_to DATE, OUT p_total DECIMAL(14,2))
BEGIN
    SELECT IFNULL(SUM(Revenue), 0) INTO p_total
    FROM fact_orders
    WHERE Order_Date BETWEEN p_from AND p_to;
END //

-- IF logic: classify a warehouse's stock health
DROP PROCEDURE IF EXISTS sp_warehouse_stock_health //
CREATE PROCEDURE sp_warehouse_stock_health(IN p_warehouse VARCHAR(10))
BEGIN
    DECLARE v_total INT;
    DECLARE v_low   INT;

    SELECT COUNT(*), SUM(Stock_On_Hand <= Reorder_Level)
      INTO v_total, v_low
    FROM fact_inventory
    WHERE Warehouse_ID = p_warehouse
      AND Snapshot_Date = (SELECT MAX(Snapshot_Date) FROM fact_inventory);

    SELECT p_warehouse AS warehouse, v_total AS products_checked, v_low AS products_low,
           CASE WHEN v_total = 0 THEN 'No data'
                WHEN v_low / v_total > 0.30 THEN 'Poor'
                WHEN v_low / v_total > 0.10 THEN 'Fair'
                ELSE 'Good' END AS stock_health;
END //

DELIMITER ;

-- Calling them
CALL sp_customer_orders('CUST00352');
CALL sp_sales_by_year(2024);
CALL sp_suppliers_by_tier('A');
CALL sp_top_products('Electronics', 5);
CALL sp_revenue_between('2024-01-01', '2024-06-30', @total);
SELECT @total AS revenue_h1_2024;
CALL sp_warehouse_stock_health('WH03');


-- =====================================================================
-- 6. TRIGGERS
-- =====================================================================

-- Helper tables used by some triggers
CREATE TABLE IF NOT EXISTS audit_price_changes (
    audit_id   INT AUTO_INCREMENT PRIMARY KEY,
    Product_ID VARCHAR(10),
    old_price  DECIMAL(10,2),
    new_price  DECIMAL(10,2),
    changed_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS audit_deleted_orders (
    audit_id    INT AUTO_INCREMENT PRIMARY KEY,
    Order_ID    VARCHAR(12),
    Customer_ID VARCHAR(15),
    Revenue     DECIMAL(14,2),
    deleted_at  TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS low_stock_alerts (
    alert_id      INT AUTO_INCREMENT PRIMARY KEY,
    Product_ID    VARCHAR(10),
    Warehouse_ID  VARCHAR(10),
    Stock_On_Hand INT,
    Reorder_Level INT,
    created_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

DELIMITER //

-- 6. BEFORE INSERT: calculate Revenue and COGS automatically
DROP TRIGGER IF EXISTS trg_calc_revenue //
CREATE TRIGGER trg_calc_revenue
BEFORE INSERT ON fact_orders
FOR EACH ROW
BEGIN
    SET NEW.Revenue = NEW.Order_Quantity * NEW.Unit_Price;
    SET NEW.COGS    = NEW.Order_Quantity * NEW.Unit_Cost;
END //

--  BEFORE INSERT: shipped quantity can never exceed ordered quantity
DROP TRIGGER IF EXISTS trg_check_shipped_qty //
CREATE TRIGGER trg_check_shipped_qty
BEFORE INSERT ON fact_orders
FOR EACH ROW
BEGIN
    IF NEW.Shipped_Quantity > NEW.Order_Quantity THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Shipped quantity cannot be greater than ordered quantity';
    END IF;
END //

-- BEFORE INSERT: set fill rate, delay days and delivery status
DROP TRIGGER IF EXISTS trg_set_delivery_status //
CREATE TRIGGER trg_set_delivery_status
BEFORE INSERT ON fact_orders
FOR EACH ROW
BEGIN
    SET NEW.Fill_Rate_Pct = ROUND(100 * NEW.Shipped_Quantity / NEW.Order_Quantity, 2);

    IF NEW.Actual_Delivery_Date IS NOT NULL AND NEW.Promised_Delivery_Date IS NOT NULL THEN
        SET NEW.Delay_Days = GREATEST(0, DATEDIFF(NEW.Actual_Delivery_Date, NEW.Promised_Delivery_Date));
        SET NEW.Delivery_Status = CASE
            WHEN NEW.Delay_Days = 0 THEN 'On-Time'
            WHEN NEW.Delay_Days <= 3 THEN 'Slightly Delayed'
            ELSE 'Delayed'
        END;
    END IF;
END //

--  AFTER UPDATE: log product price changes
DROP TRIGGER IF EXISTS trg_log_price_change //
CREATE TRIGGER trg_log_price_change
AFTER UPDATE ON dim_product
FOR EACH ROW
BEGIN
    IF OLD.Unit_Price <> NEW.Unit_Price THEN
        INSERT INTO audit_price_changes (Product_ID, old_price, new_price)
        VALUES (OLD.Product_ID, OLD.Unit_Price, NEW.Unit_Price);
    END IF;
END //

-- AFTER DELETE: keep a copy of deleted orders
DROP TRIGGER IF EXISTS trg_log_deleted_order //
CREATE TRIGGER trg_log_deleted_order
AFTER DELETE ON fact_orders
FOR EACH ROW
BEGIN
    INSERT INTO audit_deleted_orders (Order_ID, Customer_ID, Revenue)
    VALUES (OLD.Order_ID, OLD.Customer_ID, OLD.Revenue);
END //

-- AFTER INSERT on inventory: alert when stock is at or below reorder level
DROP TRIGGER IF EXISTS trg_low_stock_alert //
CREATE TRIGGER trg_low_stock_alert
AFTER INSERT ON fact_inventory
FOR EACH ROW
BEGIN
    IF NEW.Stock_On_Hand <= NEW.Reorder_Level THEN
        INSERT INTO low_stock_alerts (Product_ID, Warehouse_ID, Stock_On_Hand, Reorder_Level)
        VALUES (NEW.Product_ID, NEW.Warehouse_ID, NEW.Stock_On_Hand, NEW.Reorder_Level);
    END IF;
END //

DELIMITER ;



SHOW TRIGGERS;