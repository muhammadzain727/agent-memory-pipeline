
{{ config(materialized='table') }}

-- Calendar dates are taken in UTC, so the result does not depend on the
-- time zone of the database server.
WITH interaction_dates AS (

    SELECT DISTINCT
        CAST(interaction_time AT TIME ZONE 'UTC' AS DATE) AS date_key

    FROM {{ ref('silver_agent_interactions') }}

    WHERE interaction_time IS NOT NULL

)

SELECT
    date_key,
    EXTRACT(YEAR FROM date_key)::INTEGER AS year,
    EXTRACT(MONTH FROM date_key)::INTEGER AS month,
    EXTRACT(DAY FROM date_key)::INTEGER AS day,
    TO_CHAR(date_key, 'FMMonth') AS month_name,
    TO_CHAR(date_key, 'FMDay') AS day_name

FROM interaction_dates
