-- This model demonstrates another PIVOT (ANY) pattern that breaks Fusion introspection
-- Common use case: pivoting payment methods that may change over time
-- Fusion cannot statically determine the resulting column structure

{{ config(
    materialized='view',
    tags=['introspection_error', 'pivot_any', 'monthly_analysis']
) }}

with monthly_payment_data as (
    select 
        date_trunc('month', o.ordered_at) as order_month,
        -- Simulate payment methods based on order patterns
        case 
            when hash(o.order_id) % 3 = 0 then 'credit_card'
            when hash(o.order_id) % 3 = 1 then 'debit_card'
            else 'paypal'
        end as payment_method,
        -- Simulate order totals based on items
        sum(p.product_price * 0.01) as payment_method_revenue,  -- Convert cents to dollars
        count(*) as transaction_count
    from {{ ref('stg_orders') }} o
    join {{ ref('stg_order_items') }} i on o.order_id = i.order_id
    join {{ ref('stg_products') }} p on i.product_id = p.product_id
    where o.ordered_at >= to_timestamp('2023-01-01', 'YYYY-MM-DD')
    group by 
        date_trunc('month', o.ordered_at),
        case 
            when hash(o.order_id) % 3 = 0 then 'credit_card'
            when hash(o.order_id) % 3 = 1 then 'debit_card'
            else 'paypal'
        end
),

-- BREAKING: Another PIVOT (ANY) that causes Fusion introspection failure
-- This pattern is common when payment methods are added/removed dynamically
-- FIXED: Refactored to use explicit CASE statements for deterministic columns
monthly_revenue_by_payment_method as (
    select
        order_month,
        sum(case when payment_method = 'credit_card' then payment_method_revenue else 0 end) as credit_card_revenue,
        sum(case when payment_method = 'debit_card' then payment_method_revenue else 0 end) as debit_card_revenue,
        sum(case when payment_method = 'paypal' then payment_method_revenue else 0 end) as paypal_revenue,
        sum(case when payment_method = 'credit_card' then transaction_count else 0 end) as credit_card_transactions,
        sum(case when payment_method = 'debit_card' then transaction_count else 0 end) as debit_card_transactions,
        sum(case when payment_method = 'paypal' then transaction_count else 0 end) as paypal_transactions
    from monthly_payment_data
    group by order_month
)

select 
    -- FIXED: Now using explicit deterministic columns instead of dynamic PIVOT
    *
from monthly_revenue_by_payment_method
order by order_month