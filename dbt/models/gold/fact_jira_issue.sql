{{ config(materialized='table') }}

-- Grain: one row per Jira issue.
-- Built from the semi-structured Jira JSON (flattened in staging and silver).
-- The dates in the source are text, so they are only converted when they start
-- with a valid yyyy-mm-dd date; otherwise the value stays NULL.
WITH issues AS (

    SELECT
        issue_id,
        issue_key,
        project_key,
        issue_type AS issue_type_key,
        status AS status_key,
        priority AS priority_key,

        CASE
            WHEN created_at ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}'
            THEN LEFT(created_at, 10)::DATE
        END AS created_date,

        CASE
            WHEN updated_at ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}'
            THEN LEFT(updated_at, 10)::DATE
        END AS updated_date,

        LENGTH(COALESCE(summary, '')) AS summary_length,
        LENGTH(COALESCE(description, '')) AS description_length

    FROM {{ ref('silver_jira_issues') }}

)

SELECT
    issue_id,
    issue_key,
    project_key,
    issue_type_key,
    status_key,
    priority_key,
    created_date,
    updated_date,
    (updated_date - created_date) AS days_to_last_update,
    summary_length,
    description_length

FROM issues
