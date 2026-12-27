-- Dashboard metric definitions at the interaction grain.
-- Run the first query with "All projects" selected in the dashboard.
SELECT
    m.strategy_name,
    COUNT(*) AS interaction_count,
    ROUND(AVG(f.context_reduction_pct), 2)::DOUBLE PRECISION
        AS avg_context_reduction_pct,
    ROUND(AVG(f.retrieval_latency_ms), 2)::DOUBLE PRECISION
        AS avg_retrieval_latency_ms
FROM gold.fact_agent_interaction AS f
JOIN gold.dim_project AS p
    ON p.project_key = f.project_key
JOIN gold.dim_memory_strategy AS m
    ON m.memory_strategy_key = f.memory_strategy_key
GROUP BY m.strategy_name
ORDER BY m.strategy_name;

-- Compare this result with the dashboard after selecting Project 100.
-- Change the key to match any other project selected in the filter.
SELECT
    m.strategy_name,
    COUNT(*) AS interaction_count,
    ROUND(AVG(f.context_reduction_pct), 2)::DOUBLE PRECISION
        AS avg_context_reduction_pct,
    ROUND(AVG(f.retrieval_latency_ms), 2)::DOUBLE PRECISION
        AS avg_retrieval_latency_ms
FROM gold.fact_agent_interaction AS f
JOIN gold.dim_project AS p
    ON p.project_key = f.project_key
JOIN gold.dim_memory_strategy AS m
    ON m.memory_strategy_key = f.memory_strategy_key
WHERE p.project_key = 100
GROUP BY m.strategy_name
ORDER BY m.strategy_name;
