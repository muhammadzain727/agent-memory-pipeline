-- Reconciliation: every Agent interaction in bronze must reach silver and the
-- Gold fact table. The synthetic data passes all cleaning rules, so any
-- difference means rows were lost (or duplicated) between the layers.
SELECT bronze_rows, silver_rows, gold_rows
FROM (
    SELECT
        (SELECT COUNT(*) FROM {{ source('bronze', 'agent_interactions_raw') }}) AS bronze_rows,
        (SELECT COUNT(*) FROM {{ ref('silver_agent_interactions') }}) AS silver_rows,
        (SELECT COUNT(*) FROM {{ ref('fact_agent_interaction') }}) AS gold_rows
) AS counts
WHERE bronze_rows <> silver_rows
   OR silver_rows <> gold_rows
