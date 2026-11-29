{{ config(
    materialized='incremental',
    unique_key='issue_id',
    on_schema_change='sync_all_columns',
    indexes=[
        {'columns': ['project_key']},
        {'columns': ['status_key']},
        {'columns': ['issue_type_key']},
        {'columns': ['ingested_at']}
    ]
) }}

-- Grain: one row per Jira issue.
-- Built from the semi-structured Jira JSON (flattened in staging and silver).
-- Incremental: only issues loaded or updated since the last run are processed.
--
-- The comments below are dbt dependencies on purpose: dbt rebuilds the
-- dimensions by dropping them, and a drop needs a lock on this table because
-- of the foreign keys. Running this model after the dimensions avoids a
-- deadlock between the two.
-- depends_on: {{ ref('dim_jira_project') }}
-- depends_on: {{ ref('dim_issue_type') }}
-- depends_on: {{ ref('dim_issue_status') }}
-- depends_on: {{ ref('dim_issue_priority') }}
SELECT
    issue_id,
    issue_key,
    project_key,
    issue_type AS issue_type_key,
    status AS status_key,
    priority AS priority_key,
    created_date,
    updated_date,
    (updated_date - created_date) AS days_to_last_update,
    LENGTH(COALESCE(summary, '')) AS summary_length,
    LENGTH(COALESCE(description, '')) AS description_length,
    ingested_at

FROM {{ ref('silver_jira_issues') }}

{% if is_incremental() %}
WHERE ingested_at > (
    SELECT COALESCE(MAX(ingested_at), '1900-01-01'::TIMESTAMP)
    FROM {{ this }}
)
{% endif %}
