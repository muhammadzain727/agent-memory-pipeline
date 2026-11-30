-- Row-count floor: the pipeline generates 5,000 Agent interactions. Fewer than
-- 1,000 rows in silver means a load or a transformation lost most of the data.
-- The test returns a row (and fails) only when the floor is broken.
SELECT row_count
FROM (
    SELECT COUNT(*) AS row_count
    FROM {{ ref('silver_agent_interactions') }}
) AS counts
WHERE row_count < 1000
