-- The Jira dates are converted from text to DATE in silver. If more than 5% of
-- the issues end up without a created date, the conversion or the source
-- format has a problem (this also catches a silver table that was not
-- rebuilt with --full-refresh after the model changed).
SELECT null_dates, total
FROM (
    SELECT
        COUNT(*) FILTER (WHERE created_date IS NULL) AS null_dates,
        COUNT(*) AS total
    FROM {{ ref('silver_jira_issues') }}
) AS counts
WHERE null_dates > total * 0.05
