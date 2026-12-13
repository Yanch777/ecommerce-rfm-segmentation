-- ============================================================================
-- Проект: RFM-сегментация клиентской базы интернет-магазина
-- Описание: Расчет метрик Recency, Frequency, Monetary, присвоение квартильных 
--           баллов (1-4) и формирование итоговой витрины для Power BI.
-- ============================================================================

CREATE OR REPLACE VIEW view_customer_rfm_bi AS

-- 1. Расчет базовых RFM-метрик по каждому клиенту на дату среза (2026-07-16)
WITH customer_rfm_raw AS (
    SELECT 
        o.customer_id,
        DATE '2026-07-16' - MAX(o.order_date)::date AS recency,
        COUNT(DISTINCT o.order_id) AS frequency,
        ROUND(SUM(oi.quantity * oi.price_paid)::numeric, 2) AS monetary,
        MAX(o.order_date) AS last_order_date
    FROM fact_orders o
    JOIN fact_order_items oi ON o.order_id = oi.order_id
    GROUP BY o.customer_id
),

-- 2. Присвоение R, F, M баллов от 1 до 4 с помощью оконной функции NTILE
rfm_scores AS (
    SELECT 
        customer_id,
        recency,
        frequency,
        monetary,
        -- Чем меньше дней с последнего заказа, тем выше балл R
        NTILE(4) OVER (ORDER BY recency DESC) AS r_score,
        -- Чем больше заказов, тем выше балл F
        NTILE(4) OVER (ORDER BY frequency ASC) AS f_score,
        -- Чем больше сумма покупок, тем выше балл M
        NTILE(4) OVER (ORDER BY monetary ASC) AS m_score
    FROM customer_rfm_raw
),

-- 3. Формирование итоговых бизнес-сегментов на основе комбинации баллов
rfm_segments AS (
    SELECT 
        customer_id,
        recency,
        frequency,
        monetary,
        r_score,
        f_score,
        m_score,
        CONCAT(r_score, f_score, m_score) AS rfm_score,
        CASE 
            WHEN r_score >= 3 AND f_score >= 3 AND m_score >= 3 THEN 'Champions'
            WHEN r_score >= 3 AND f_score >= 3 THEN 'Loyal Customers'
            WHEN r_score >= 3 AND m_score >= 3 THEN 'Potential Loyalists'
            WHEN r_score = 4 AND f_score <= 2 THEN 'New Customers'
            WHEN r_score <= 2 AND f_score >= 3 THEN 'At Risk'
            WHEN r_score = 1 AND m_score = 4 THEN 'Can''t Lose Them'
            WHEN r_score = 2 THEN 'About to Sleep'
            WHEN r_score = 1 AND f_score <= 2 THEN 'Lost Customers'
            ELSE 'Others'
        END AS segment_name
    FROM rfm_scores
)

-- 4. Обогащение витрины социально-демографическими данными клиентов
SELECT 
    s.customer_id,
    c.city,
    c.gender,
    c.age,
    c.registration_date,
    s.recency,
    s.frequency,
    s.monetary,
    s.r_score,
    s.f_score,
    s.m_score,
    s.rfm_score,
    s.segment_name
FROM rfm_segments s
LEFT JOIN dim_customers c ON s.customer_id = c.customer_id;

-- ============================================================================
-- Итоговая сводка по сегментам (проверка распределения клиентов и выручки)
-- ============================================================================
SELECT 
    segment_name,
    COUNT(customer_id) AS customers_count,
    ROUND(SUM(monetary), 2) AS total_revenue,
    ROUND(AVG(monetary), 2) AS avg_ltv
FROM view_customer_rfm_bi
GROUP BY segment_name
ORDER BY total_revenue DESC;