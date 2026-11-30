{{ config(materialized='table') }}

-- One row per Jira project, flattened from the nested Jira JSON.
SELECT
    project_key,
    MAX(project_name) AS project_name

FROM {{ ref('silver_jira_issues') }}

WHERE project_key IS NOT NULL

GROUP BY project_key
