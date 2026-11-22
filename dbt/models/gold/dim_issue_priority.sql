{{ config(materialized='table') }}

-- One row per Jira issue priority (Major, Minor, ...).
SELECT DISTINCT
    priority AS priority_key

FROM {{ ref('silver_jira_issues') }}

WHERE priority IS NOT NULL
