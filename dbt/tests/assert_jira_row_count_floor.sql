-- Row-count floor: even the small committed sample has 25 issues, the full
-- file has 10,000. An empty silver table means the Jira load or flattening
-- failed.
SELECT row_count
FROM (
    SELECT COUNT(*) AS row_count
    FROM {{ ref('silver_jira_issues') }}
) AS counts
WHERE row_count < 20
