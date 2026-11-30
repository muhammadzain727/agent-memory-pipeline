-- One-shot verification of the whole pipeline. Every check prints a result
-- and a PASS/FAIL column, so the output can be used as evidence.
--
-- Run it and save the output:
--   docker compose exec -T postgres sh -c 'psql -U $POSTGRES_USER -d $POSTGRES_DB' < sql/verify_pipeline.sql > docs/verify_pipeline_output.txt

\echo '== 1. Row counts per layer (bronze = silver = gold expected)'
SELECT 'agent' AS source,
       (SELECT COUNT(*) FROM bronze.agent_interactions_raw) AS bronze,
       (SELECT COUNT(*) FROM silver.silver_agent_interactions) AS silver,
       (SELECT COUNT(*) FROM gold.fact_agent_interaction) AS gold,
       CASE WHEN (SELECT COUNT(*) FROM bronze.agent_interactions_raw) = (SELECT COUNT(*) FROM silver.silver_agent_interactions)
             AND (SELECT COUNT(*) FROM silver.silver_agent_interactions) = (SELECT COUNT(*) FROM gold.fact_agent_interaction)
            THEN 'PASS' ELSE 'FAIL' END AS result
UNION ALL
SELECT 'jira',
       (SELECT COUNT(*) FROM bronze.jira_issues_raw),
       (SELECT COUNT(*) FROM silver.silver_jira_issues),
       (SELECT COUNT(*) FROM gold.fact_jira_issue),
       CASE WHEN (SELECT COUNT(*) FROM bronze.jira_issues_raw) = (SELECT COUNT(*) FROM silver.silver_jira_issues)
             AND (SELECT COUNT(*) FROM silver.silver_jira_issues) = (SELECT COUNT(*) FROM gold.fact_jira_issue)
            THEN 'PASS' ELSE 'FAIL' END;

\echo '== 2. Gold constraints (9 primary keys and 7 foreign keys expected)'
SELECT
    COUNT(*) FILTER (WHERE c.contype = 'p') AS primary_keys,
    COUNT(*) FILTER (WHERE c.contype = 'f') AS foreign_keys,
    CASE WHEN COUNT(*) FILTER (WHERE c.contype = 'p') = 9
          AND COUNT(*) FILTER (WHERE c.contype = 'f') = 7
         THEN 'PASS' ELSE 'FAIL' END AS result
FROM pg_constraint c
JOIN pg_namespace n ON n.oid = c.connamespace
WHERE n.nspname = 'gold';

\echo '== 3. Orphan rows in the fact tables (0 expected)'
SELECT 'fact_agent_interaction' AS fact_table,
       COUNT(*) FILTER (WHERE d.date_key IS NULL OR p.project_key IS NULL OR m.memory_strategy_key IS NULL) AS orphans,
       CASE WHEN COUNT(*) FILTER (WHERE d.date_key IS NULL OR p.project_key IS NULL OR m.memory_strategy_key IS NULL) = 0
            THEN 'PASS' ELSE 'FAIL' END AS result
FROM gold.fact_agent_interaction f
LEFT JOIN gold.dim_date d ON d.date_key = f.date_key
LEFT JOIN gold.dim_project p ON p.project_key = f.project_key
LEFT JOIN gold.dim_memory_strategy m ON m.memory_strategy_key = f.memory_strategy_key
UNION ALL
SELECT 'fact_jira_issue',
       COUNT(*) FILTER (WHERE p.project_key IS NULL OR t.issue_type_key IS NULL OR s.status_key IS NULL OR pr.priority_key IS NULL),
       CASE WHEN COUNT(*) FILTER (WHERE p.project_key IS NULL OR t.issue_type_key IS NULL OR s.status_key IS NULL OR pr.priority_key IS NULL) = 0
            THEN 'PASS' ELSE 'FAIL' END
FROM gold.fact_jira_issue f
LEFT JOIN gold.dim_jira_project p ON p.project_key = f.project_key
LEFT JOIN gold.dim_issue_type t ON t.issue_type_key = f.issue_type_key
LEFT JOIN gold.dim_issue_status s ON s.status_key = f.status_key
LEFT JOIN gold.dim_issue_priority pr ON pr.priority_key = f.priority_key;

\echo '== 4. Indexes created for the incremental silver and gold models'
SELECT schemaname, COUNT(*) AS indexes
FROM pg_indexes
WHERE schemaname IN ('silver', 'gold')
GROUP BY schemaname
ORDER BY schemaname;

\echo '== 5. JSON vs star schema equivalence (0 mismatching rows expected)'
WITH json_result AS (
    SELECT raw_payload -> 'fields' -> 'project' ->> 'key' AS project_key,
           status_info ->> 'name' AS status,
           COUNT(*) AS issues
    FROM bronze.jira_issues_raw
    WHERE raw_payload -> 'fields' -> 'project' ->> 'key' IS NOT NULL
      AND status_info ->> 'name' IS NOT NULL
    GROUP BY 1, 2
),
star_result AS (
    SELECT p.project_key, s.status_key AS status, COUNT(*) AS issues
    FROM gold.fact_jira_issue f
    JOIN gold.dim_jira_project p ON p.project_key = f.project_key
    JOIN gold.dim_issue_status s ON s.status_key = f.status_key
    GROUP BY 1, 2
),
diff AS (
    SELECT * FROM (SELECT * FROM json_result EXCEPT SELECT * FROM star_result) a
    UNION ALL
    SELECT * FROM (SELECT * FROM star_result EXCEPT SELECT * FROM json_result) b
)
SELECT COUNT(*) AS mismatching_rows,
       CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END AS result
FROM diff;

\echo '== 6. Last ingestion runs (audit.pipeline_runs)'
SELECT run_id, source_name, status, records_processed, records_inserted, records_updated, created_at::timestamp(0)
FROM audit.pipeline_runs
ORDER BY run_id DESC
LIMIT 8;
