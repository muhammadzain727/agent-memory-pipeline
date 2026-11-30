-- Reconciliation for Jira: silver may drop issues that have no key or project
-- (the loader rejects those files, so normally none), but never more than 1%.
-- Every silver issue must be in the Gold fact table.
SELECT bronze_rows, silver_rows, gold_rows
FROM (
    SELECT
        (SELECT COUNT(*) FROM {{ source('bronze', 'jira_issues_raw') }}) AS bronze_rows,
        (SELECT COUNT(*) FROM {{ ref('silver_jira_issues') }}) AS silver_rows,
        (SELECT COUNT(*) FROM {{ ref('fact_jira_issue') }}) AS gold_rows
) AS counts
WHERE silver_rows < bronze_rows * 0.99
   OR silver_rows <> gold_rows
