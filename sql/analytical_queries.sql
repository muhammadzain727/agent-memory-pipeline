-- Analytical queries on the Gold star schemas.
-- Queries 1-5 are the Project 1 example queries (Agent star schema), now joined
-- to the dimension tables. Query 6 adds a time trend, query 7 a Jira question.
--
-- Run all of them and save the output:
--   docker compose exec -T postgres sh -c 'psql -U $POSTGRES_USER -d $POSTGRES_DB' < sql/analytical_queries.sql > docs/query_results.txt


-- Query 1: Context reduction by memory strategy
SELECT
    m.strategy_name,
    ROUND(AVG(f.context_reduction_pct), 2) AS avg_context_reduction_pct
FROM gold.fact_agent_interaction f
JOIN gold.dim_memory_strategy m ON m.memory_strategy_key = f.memory_strategy_key
GROUP BY m.strategy_name
ORDER BY avg_context_reduction_pct DESC;


-- Query 2: Average input tokens by memory strategy
SELECT
    m.strategy_name,
    ROUND(AVG(f.input_tokens), 2) AS avg_input_tokens
FROM gold.fact_agent_interaction f
JOIN gold.dim_memory_strategy m ON m.memory_strategy_key = f.memory_strategy_key
GROUP BY m.strategy_name
ORDER BY avg_input_tokens;


-- Query 3: Average retrieval latency by memory strategy
SELECT
    m.strategy_name,
    ROUND(AVG(f.retrieval_latency_ms), 2) AS avg_retrieval_latency_ms
FROM gold.fact_agent_interaction f
JOIN gold.dim_memory_strategy m ON m.memory_strategy_key = f.memory_strategy_key
GROUP BY m.strategy_name
ORDER BY avg_retrieval_latency_ms;


-- Query 4: Number of interactions by project
SELECT
    p.project_name,
    COUNT(*) AS total_interactions
FROM gold.fact_agent_interaction f
JOIN gold.dim_project p ON p.project_key = f.project_key
GROUP BY p.project_name
ORDER BY total_interactions DESC, p.project_name;


-- Query 5: Average number of retrieved memories
SELECT
    m.strategy_name,
    ROUND(AVG(f.retrieved_memory_count), 2) AS avg_retrieved_memories
FROM gold.fact_agent_interaction f
JOIN gold.dim_memory_strategy m ON m.memory_strategy_key = f.memory_strategy_key
GROUP BY m.strategy_name
ORDER BY avg_retrieved_memories DESC;


-- Query 6 (trend): Average input tokens per month and strategy
-- Uses dim_date. Shows whether a strategy's token use changes over time.
SELECT
    d.year,
    d.month,
    d.month_name,
    m.strategy_name,
    COUNT(*)                          AS interactions,
    ROUND(AVG(f.input_tokens), 2)     AS avg_input_tokens
FROM gold.fact_agent_interaction f
JOIN gold.dim_date d            ON d.date_key = f.date_key
JOIN gold.dim_memory_strategy m ON m.memory_strategy_key = f.memory_strategy_key
GROUP BY d.year, d.month, d.month_name, m.strategy_name
ORDER BY d.year, d.month, m.strategy_name;


-- Query 7 (Jira star schema): Issues per project and status
-- Same business question as sql/jira_json_vs_relational.sql, answered on the
-- relational Gold tables.
SELECT
    p.project_key,
    p.project_name,
    s.status_key AS status,
    COUNT(*)     AS issues
FROM gold.fact_jira_issue f
JOIN gold.dim_jira_project p ON p.project_key = f.project_key
JOIN gold.dim_issue_status s ON s.status_key  = f.status_key
GROUP BY p.project_key, p.project_name, s.status_key
ORDER BY p.project_key, issues DESC;
