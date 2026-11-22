-- Fails (returns a row) if the Jira fact table lost or duplicated issues
-- compared with the Silver table.
SELECT
    fact_rows,
    silver_rows

FROM (
    SELECT
        (SELECT COUNT(*) FROM {{ ref('fact_jira_issue') }}) AS fact_rows,
        (SELECT COUNT(*) FROM {{ ref('silver_jira_issues') }}) AS silver_rows
) counts

WHERE fact_rows <> silver_rows
