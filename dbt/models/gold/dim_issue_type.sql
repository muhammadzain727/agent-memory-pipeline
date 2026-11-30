{{ config(materialized='table') }}

-- One row per Jira issue type (Bug, Improvement, ...).
SELECT DISTINCT
    issue_type AS issue_type_key

FROM {{ ref('silver_jira_issues') }}

WHERE issue_type IS NOT NULL
