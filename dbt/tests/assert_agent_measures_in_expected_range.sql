-- Range test: values outside the ranges of the synthetic generator (with a
-- wide safety margin) point to a broken source file or a unit mistake.
-- Generator ranges: history 2,000-12,000 tokens, selected context 300-12,000,
-- latency 0-180 ms, retrieved memories 0-10, response time 200-2,000 ms.
SELECT interaction_id
FROM {{ ref('silver_agent_interactions') }}
WHERE full_history_tokens NOT BETWEEN 1000 AND 20000
   OR selected_context_tokens NOT BETWEEN 100 AND 20000
   OR input_tokens NOT BETWEEN 100 AND 25000
   OR retrieval_latency_ms NOT BETWEEN 0 AND 1000
   OR retrieved_memory_count NOT BETWEEN 0 AND 50
   OR response_latency_ms NOT BETWEEN 0 AND 10000
