-- Semi-structured vs relational: the same business question answered two ways.
-- Question: how many Jira issues does each project have in each status?
--
-- A) Directly on the semi-structured Bronze JSON (JSONB columns).
-- B) On the relational Gold star schema built from that JSON.
-- C) Equivalence check: must return 0 rows if A and B give identical results.

-- ---------------------------------------------------------------- A
-- A) Bronze JSONB
SELECT
    raw_payload -> 'fields' -> 'project' ->> 'key' AS project_key,
    status_info ->> 'name'                          AS status,
    COUNT(*)                                        AS issues
FROM bronze.jira_issues_raw
GROUP BY 1, 2
ORDER BY 1, 2;

-- ---------------------------------------------------------------- B
-- B) Gold star schema
SELECT
    p.project_key,
    s.status_key AS status,
    COUNT(*)     AS issues
FROM gold.fact_jira_issue f
JOIN gold.dim_jira_project p ON p.project_key = f.project_key
JOIN gold.dim_issue_status s ON s.status_key  = f.status_key
GROUP BY 1, 2
ORDER BY 1, 2;

-- ---------------------------------------------------------------- C
-- C) Equivalence check (0 rows = identical results)
WITH json_result AS (
    SELECT
        raw_payload -> 'fields' -> 'project' ->> 'key' AS project_key,
        status_info ->> 'name'                          AS status,
        COUNT(*)                                        AS issues
    FROM bronze.jira_issues_raw
    WHERE raw_payload -> 'fields' -> 'project' ->> 'key' IS NOT NULL
      AND status_info ->> 'name' IS NOT NULL
    GROUP BY 1, 2
),
star_result AS (
    SELECT
        p.project_key,
        s.status_key AS status,
        COUNT(*)     AS issues
    FROM gold.fact_jira_issue f
    JOIN gold.dim_jira_project p ON p.project_key = f.project_key
    JOIN gold.dim_issue_status s ON s.status_key  = f.status_key
    GROUP BY 1, 2
)
SELECT 'only in JSON' AS side, * FROM (SELECT * FROM json_result EXCEPT SELECT * FROM star_result) a
UNION ALL
SELECT 'only in star' AS side, * FROM (SELECT * FROM star_result EXCEPT SELECT * FROM json_result) b;
