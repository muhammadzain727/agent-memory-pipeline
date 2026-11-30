{{ config(
    materialized='incremental',
    unique_key='issue_id',
    on_schema_change='sync_all_columns',
    indexes=[
        {'columns': ['issue_id'], 'unique': True},
        {'columns': ['ingested_at']},
        {'columns': ['project_key']}
    ]
) }}

-- Incremental model (same pattern as silver_agent_interactions).
-- The source dates are text such as 2015-03-02T10:11:12.000+0000. They are
-- converted to real DATE columns here, only when the text starts with a valid
-- yyyy-mm-dd date; otherwise the value stays NULL.
SELECT
    issue_id,
    issue_key,
    project_key,
    project_name,
    issue_type,
    status,
    priority,

    CASE
        WHEN created_at ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}'
        THEN LEFT(created_at, 10)::DATE
    END AS created_date,

    CASE
        WHEN updated_at ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}'
        THEN LEFT(updated_at, 10)::DATE
    END AS updated_date,

    summary,
    description,
    ingested_at

FROM {{ ref('stg_jira_issues') }}

WHERE issue_id IS NOT NULL
  AND issue_key IS NOT NULL
  AND project_key IS NOT NULL

{% if is_incremental() %}
  AND ingested_at > (
      SELECT COALESCE(MAX(ingested_at), '1900-01-01'::TIMESTAMP)
      FROM {{ this }}
  )
{% endif %}
