{{ config(
    materialized='incremental',
    unique_key='interaction_id',
    on_schema_change='sync_all_columns',
    indexes=[
        {'columns': ['interaction_id'], 'unique': True},
        {'columns': ['ingested_at']},
        {'columns': ['project_id']}
    ]
) }}

-- Incremental model: after the first build, only the bronze rows that were
-- inserted or updated since the previous run (ingested_at is newer than the
-- newest row already in this table) are processed. unique_key makes dbt delete
-- the old version of an updated row before inserting the new one.
-- Rebuild everything with: dbt run --full-refresh
SELECT
    interaction_id,
    interaction_time,
    user_id,
    project_id,
    issue_id,
    user_question,
    agent_response,
    memory_strategy,

    full_history_tokens,
    selected_context_tokens,
    input_tokens,

    retrieved_memory_count,
    retrieval_latency_ms,
    response_latency_ms,

    ingested_at

FROM {{ ref('stg_agent_interactions') }}

WHERE input_tokens >= 0
  AND full_history_tokens >= 0
  AND selected_context_tokens >= 0
  AND retrieved_memory_count >= 0
  AND retrieval_latency_ms >= 0
  AND response_latency_ms >= 0

{% if is_incremental() %}
  AND ingested_at > (
      SELECT COALESCE(MAX(ingested_at), '1900-01-01'::TIMESTAMP)
      FROM {{ this }}
  )
{% endif %}
