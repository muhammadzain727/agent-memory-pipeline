# Semi-structured data: Jira JSON in the warehouse

This document shows how the semi-structured Jira JSON is handled, how it ends up in a dimensional model, and how the JSON form compares with the relational form. All numbers were measured on the team's pipeline run of 22 November 2026.

## 1. Source and handling

Each Jira issue is a nested JSON record (project, issue type, status, priority, dates, description). The pipeline handles it in four steps:

| Step | Where | What happens |
|---|---|---|
| Extract | `scripts/ingest_jira.py` | Reads the JSONL file (10,000 issues) and upserts every record on `issue_id`. |
| Store as JSON | `bronze.jira_issues_raw` | The nested objects are kept as JSONB columns (`project_info`, `status_info`, `priority_info`) and the complete record as `raw_payload`. |
| Flatten | `stg_jira_issues`, `silver_jira_issues` | The nested fields are pulled out into plain columns (`project_key`, `issue_type`, `status`, `priority`, dates) and cleaned. |
| Dimensional model | Gold Jira star schema | The flattened data is stored in one fact table and four dimensions. |

## 2. Gold Jira star schema

Grain: one row per Jira issue.

| Table | Content | Rows |
|---|---|---:|
| `fact_jira_issue` | `issue_id` (PK), `issue_key`, four foreign keys, `created_date`, `updated_date`, `days_to_last_update`, `summary_length`, `description_length` | 10,000 |
| `dim_jira_project` | `project_key` (PK), `project_name` | 4 |
| `dim_issue_type` | `issue_type_key` (PK) | 8 |
| `dim_issue_status` | `status_key` (PK) | 6 |
| `dim_issue_priority` | `priority_key` (PK) | 5 |

The constraints are created by the dbt macro `create_gold_constraints` after every build. The Gold schema now has 9 primary keys and 7 foreign keys in total (both star schemas). The tests for this star schema are in `dbt/models/gold/schema.yml` and `dbt/tests/assert_jira_fact_has_all_silver_issues.sql`; the full dbt run passes 55 of 55 tests.

The dates in the source are text. The fact model converts a date only when the text starts with `yyyy-mm-dd`; otherwise the value stays empty.

## 3. Comparison: JSON versus relational

Business question: how many issues does each project have in each status?

The file `sql/jira_json_vs_relational.sql` answers it twice and compares the results:

* **A**: directly on the Bronze JSONB columns (`raw_payload -> 'fields' -> 'project' ->> 'key'`, `status_info ->> 'name'`).
* **B**: on the Gold star schema (join of `fact_jira_issue` with `dim_jira_project` and `dim_issue_status`).
* **C**: an equivalence check. It returned 0 rows, so both ways give identical results (15 project and status combinations).

| | Raw JSON (Bronze JSONB) | Star schema (Gold) |
|---|---|---|
| Query time, three runs (`EXPLAIN ANALYZE`) | 865.6 ms, 470.1 ms, 519.8 ms | 9.0 ms, 6.0 ms, 6.7 ms |
| Table size (`pg_total_relation_size`) | 217 MB | 1,408 kB |
| Result | 15 groups | the same 15 groups |
| Integrity | no constraints on the JSON fields | primary and foreign keys and dbt tests |
| New field | available immediately in `raw_payload` | needs a model change and a new load |
| Readability | long JSON path expressions | plain columns and joins |

How to read it:

* The star schema answers the question about 80 times faster (median 6.7 ms against 519.8 ms). The JSON query has to read the large `raw_payload` data of every issue.
* The fact table is much smaller because it only stores the flattened columns, while the Bronze table keeps the complete records. This is why Bronze is kept: any new field can be added to the model later without loading the source again.
* We did not test indexes on the JSON columns, so the gap would be smaller with a JSON index. The measurements come from one machine and a small number of runs.

## 4. Reproduce the comparison

```bash
# results of A, B and the equivalence check C
docker compose exec -T postgres sh -c 'psql -U $POSTGRES_USER -d $POSTGRES_DB' < sql/jira_json_vs_relational.sql
```

Timing for A and B: run each query with `EXPLAIN (ANALYZE)` and read the `Execution Time` line. Size comparison:

```sql
SELECT pg_size_pretty(pg_total_relation_size('bronze.jira_issues_raw')) AS bronze_json,
       pg_size_pretty(pg_total_relation_size('gold.fact_jira_issue'))   AS gold_fact;
```

## 5. Limitation

The agent interactions carry an `issue_id`, but the values are synthetic and do not point to real Jira issues (see `docs/synthetic_data.md`). The two star schemas are therefore separate; linking them is future work.
