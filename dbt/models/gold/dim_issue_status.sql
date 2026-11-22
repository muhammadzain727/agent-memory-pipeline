{{ config(materialized='table') }}

-- One row per Jira issue status (Open, Resolved, ...).
SELECT DISTINCT
    status AS status_key

FROM {{ ref('silver_jira_issues') }}

WHERE status IS NOT NULL
