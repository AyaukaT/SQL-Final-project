select * from customers_transactions.customers_new;
select * from customers_transactions.transactions;

-- Cписок клиентов с непрерывной историей за год
-- Создаем CTE для того, чтобы укзать начало каждого месяца
WITH RECURSIVE months AS (
  SELECT DATE('2015-06-01') AS month_start
  UNION ALL
  SELECT DATE_ADD(month_start, INTERVAL 1 MONTH)
  FROM months
  WHERE month_start < '2016-05-01'
)
SELECT * FROM months;

-- Находим клиентов с операциями в каждом месяце
WITH RECURSIVE months AS (
  SELECT DATE('2015-06-01') AS month_start
  UNION ALL
  SELECT DATE_ADD(month_start, INTERVAL 1 MONTH)
  FROM months
  WHERE month_start < '2016-05-01'
)
SELECT t.ID_client
FROM months m
JOIN (
    SELECT ID_client, DATE_FORMAT(date_new, '%Y-%m-01') AS month_start
    FROM customers_transactions.transactions
    WHERE date_new >= '2015-06-01' AND date_new < '2016-06-01'
    GROUP BY ID_client, month_start
) t ON m.month_start = t.month_start
GROUP BY t.ID_client
HAVING COUNT(*) = 12;

-- информацию в разрезе месяцев:
-- средняя сумма чека в месяц;
-- среднее количество операций в месяц;
-- среднее количество клиентов, которые совершали операции;
-- долю от общего количества операций за год и долю в месяц от общей суммы операций;
-- вывести % соотношение M/F/NA в каждом месяце с их долей затрат;
-- возрастные группы клиентов с шагом 10 лет и отдельно клиентов, у которых нет данной информации, с параметрами сумма и количество операций за весь период, и поквартально - средние показатели и %.

WITH transactions_with_gender AS (
    SELECT 
        t.ID_client,
        c.gender,
        t.Sum_payment,
        DATE_FORMAT(t.date_new, '%Y-%m') AS month
    FROM customers_transactions.transactions t
    JOIN customers_transactions.customers_new c ON t.ID_client = c.ID_client
),

-- агрегаты по месяцу
monthly_stats AS (
    SELECT 
        month,
        COUNT(*) AS operations_in_month,
        COUNT(DISTINCT ID_client) AS clients_in_month,
        SUM(Sum_payment) AS sum_in_month,
        ROUND(AVG(Sum_payment), 2) AS avg_check
    FROM transactions_with_gender
    GROUP BY month
),

-- агрегаты по году
year_stats AS (
    SELECT 
        COUNT(*) AS total_operations_year,
        SUM(Sum_payment) AS total_sum_year
    FROM transactions_with_gender
),

-- распределение по полу в каждом месяце
gender_monthly_stats AS (
    SELECT 
        month,
        gender,
        COUNT(*) AS gender_operations,
        SUM(Sum_payment) AS gender_sum
    FROM transactions_with_gender
    GROUP BY month, gender
),

-- объединение всего (так же за год и за месяц доли от общего количества операций за год и доля в месяц от общей суммы)
final_stats AS (
    SELECT 
        ms.month,
        ms.avg_check,
        ms.operations_in_month,
        ms.clients_in_month,
        ROUND(ms.operations_in_month / ys.total_operations_year * 100, 2) AS operation_share_percent,
        ROUND(ms.sum_in_month / ys.total_sum_year * 100, 2) AS sum_share_percent
    FROM monthly_stats ms
    CROSS JOIN year_stats ys
)

SELECT 
    fs.month,
    fs.avg_check,
    fs.operations_in_month,
    fs.clients_in_month,
    fs.operation_share_percent,
    fs.sum_share_percent,
    
    -- % соотношение клиентов по полу и их доля затрат
    CONCAT(ROUND(SUM(CASE WHEN g.gender = 'M' THEN g.gender_operations ELSE 0 END) / fs.operations_in_month * 100, 2), '%') AS male_share_ops,
    CONCAT(ROUND(SUM(CASE WHEN g.gender = 'F' THEN g.gender_operations ELSE 0 END) / fs.operations_in_month * 100, 2), '%') AS female_share_ops,
    CONCAT(ROUND(SUM(CASE WHEN g.gender = 'NA' THEN g.gender_operations ELSE 0 END) / fs.operations_in_month * 100, 2), '%') AS na_share_ops,
    
    CONCAT(ROUND(SUM(CASE WHEN g.gender = 'M' THEN g.gender_sum ELSE 0 END) / fs.sum_share_percent * 100, 2), '%') AS male_share_spending,
    CONCAT(ROUND(SUM(CASE WHEN g.gender = 'F' THEN g.gender_sum ELSE 0 END) / fs.sum_share_percent * 100, 2), '%') AS female_share_spending,
    CONCAT(ROUND(SUM(CASE WHEN g.gender = 'NA' THEN g.gender_sum ELSE 0 END) / fs.sum_share_percent * 100, 2), '%') AS na_share_spending

FROM final_stats fs
LEFT JOIN gender_monthly_stats g ON fs.month = g.month
GROUP BY fs.month, fs.avg_check, fs.operations_in_month, fs.clients_in_month, fs.operation_share_percent, fs.sum_share_percent
ORDER BY fs.month;

-- возрастные группы клиентов с шагом 10 лет и отдельно клиентов, у которых нет данной информации, с параметрами сумма и количество операций за весь период, и поквартально - средние показатели и %.

WITH age_grouped AS (
    SELECT 
        t.ID_client,
        t.date_new,
        t.Sum_payment,
        c.age,
        CASE
            WHEN c.age IS NULL THEN 'NA'
            WHEN c.age < 10 THEN '0-9'
            WHEN c.age BETWEEN 10 AND 19 THEN '10-19'
            WHEN c.age BETWEEN 20 AND 29 THEN '20-29'
            WHEN c.age BETWEEN 30 AND 39 THEN '30-39'
            WHEN c.age BETWEEN 40 AND 49 THEN '40-49'
            WHEN c.age BETWEEN 50 AND 59 THEN '50-59'
            WHEN c.age BETWEEN 60 AND 69 THEN '60-69'
            WHEN c.age BETWEEN 70 AND 79 THEN '70-79'
            ELSE '80+'
        END AS age_group
    FROM customers_transactions.transactions t
    LEFT JOIN customers_transactions.customers_new c
        ON t.ID_client = c.Id_client
),

-- Общая статистика за весь период по возрастной группе
total_stats AS (
    SELECT 
        age_group,
        COUNT(*) AS total_operations,
        ROUND(SUM(Sum_payment), 2) AS total_sum
    FROM age_grouped
    GROUP BY age_group
),

-- Статистика по кварталам
quarterly_stats AS (
    SELECT 
        age_group,
        CONCAT(YEAR(date_new), '-Q', QUARTER(date_new)) AS quarter,
        COUNT(*) AS operations_in_quarter,
        ROUND(SUM(Sum_payment), 2) AS sum_in_quarter,
        ROUND(AVG(Sum_payment), 2) AS avg_check_in_quarter
    FROM age_grouped
    GROUP BY age_group, CONCAT(YEAR(date_new), '-Q', QUARTER(date_new))
),

-- Общие суммы и количество операций по всем клиентам
year_totals AS (
    SELECT 
        COUNT(*) AS total_ops_all,
        SUM(Sum_payment) AS total_sum_all
    FROM age_grouped
),

-- Добавляем доли
quarterly_percent AS (
    SELECT 
        qs.age_group,
        qs.quarter,
        qs.operations_in_quarter,
        qs.sum_in_quarter,
        qs.avg_check_in_quarter,
        ROUND(qs.operations_in_quarter / yt.total_ops_all * 100, 2) AS operations_share_percent,
        ROUND(qs.sum_in_quarter / yt.total_sum_all * 100, 2) AS sum_share_percent
    FROM quarterly_stats qs
    CROSS JOIN year_totals yt
)

-- Финальный вывод
SELECT 
    age_group,
    quarter,
    operations_in_quarter,
    sum_in_quarter,
    avg_check_in_quarter,
    operations_share_percent,
    sum_share_percent
FROM quarterly_percent
ORDER BY age_group, quarter;



