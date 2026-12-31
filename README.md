# Data Engineering for Long Term AI Agent Memory Management

Projects 1-3, Data Engineering, University of Tartu, fall 2026. Project 2 implementation report: [`P2_Group11.pdf`](P2_Group11.pdf). Project 3 deliverables: the dashboard (`dashboard/`), [`Retrospective.pdf`](Retrospective.pdf) and [`Poster.pdf`](Poster.pdf). Final submitted version: Git tag `project3-final` on the final Project 3 commit.

## 1. Project overview

The pipeline compares three memory strategies for AI agents: `complete_history`, `recent_context_retrieval` and `retrieval_compression`. It loads synthetic agent interactions and public Jira issues into PostgreSQL, transforms them through a Bronze, Staging, Silver and Gold (medallion) architecture with dbt, and answers the five analytical questions of Project 1 on a Gold star schema. Apache Airflow runs everything as one DAG.

**Important:** the agent interactions, token counts and latencies are synthetic experimental data. They show that the pipeline works; they are not measurements of a real agent.

## 2. Technologies and dependencies

| Component | Version | Where it is defined |
|---|---|---|
| PostgreSQL | 16 | `docker-compose.yml` |
| Apache Airflow (standalone, SequentialExecutor) | 2.10.5, Python 3.11 | `airflow/Dockerfile` |
| dbt-postgres | 1.9.0 (in `/opt/dbt-venv`) | `airflow/Dockerfile` |
| pandas, psycopg2-binary | 2.2.3, 2.9.10 | `airflow/Dockerfile`, `dashboard/requirements.txt` |
| Streamlit dashboard | 1.42.2, Python 3.11 | `dashboard/requirements.txt` |
| Docker Compose | v2 | host machine |

## 3. Data sources

* **Jira issues:** the Public Jira Dataset (Zenodo, https://zenodo.org/records/15719919), Apache projects. The pipeline reads one JSON object per line (`id`, `key`, `fields.project`, `fields.issuetype`, `fields.status`, `fields.priority`, dates, summary, description). The dataset file is UTF-16 encoded; the loader detects UTF-16 and UTF-8 automatically. The results in this README and in the report use the first 10,000 Apache issues (`apache_issues_10000.jsonl`, 576 MB, not in Git). A 25-issue sample is committed in `sample_data/jira/` so a fresh clone runs without the big file (section 9).
* **Synthetic agent interactions:** 5,000 rows generated inside the DAG (`scripts/generate_synthetic_data.py`, seed 42 for version `v1`). Details in `docs/synthetic_data.md`.

## 4. Architecture

| Layer | Schema | Content |
|---|---|---|
| Bronze | `bronze` | Raw rows, full record as JSONB, `file_version`, load time |
| Staging | `staging` | 2 views: select and rename fields, extract the nested Jira JSON |
| Silver | `silver` | 2 **incremental** tables with unique key and indexes; cleaned, typed (Jira dates are real `DATE`s) |
| Gold | `gold` | Two star schemas: 7 dimension tables and 2 **incremental** fact tables |
| Audit | `audit` | `pipeline_runs`: status, processed, inserted, updated per load |

**Agent star schema** (grain: one interaction): `fact_agent_interaction` with `dim_date`, `dim_project`, `dim_memory_strategy`.
**Jira star schema** (grain: one issue): `fact_jira_issue` with `dim_jira_project`, `dim_issue_type`, `dim_issue_status`, `dim_issue_priority`.
9 primary keys and 7 foreign keys are created by the macro `create_gold_constraints`. Full description: `docs/architecture.md`; ER diagram: `docs/screenshots/gold_star_schema_erd.png`.

## 5. Airflow pipeline

![Airflow DAG](docs/diagrams/airflow_dag_diagram.png)

Screenshot of a successful run (all 7 tasks green):

![Airflow DAG run](docs/screenshots/airflow_dag_success_7_tasks.png)

| # | Task | What it does |
|---|---|---|
| 1 | `generate_agent_data` | Generate the synthetic file `agent_conversations_<file_version>.json` |
| 2 | `validate_agent_data` | Reject the file if a quality rule is broken |
| 3 | `load_agent_bronze_data` | Upsert into Bronze, write an audit row |
| 4 | `load_jira_bronze_data` | Validate the Jira file, upsert into Bronze, write an audit row |
| 5 | `dbt_transformations` | Build staging, Silver and Gold (13 models) |
| 6 | `create_gold_relationships` | Create the Gold primary and foreign keys |
| 7 | `dbt_data_quality_tests` | Run the 55 dbt tests |

DAG settings: `@daily`, no catch-up, `max_active_runs=1`, 1 retry after 2 minutes, a failure callback that logs the failed task.

**Parameters** (both are validated with a regular expression before the run starts, because they are used in shell commands):

| Parameter | Default | Meaning |
|---|---|---|
| `file_version` | `v1` | Selects the agent file and its random seed (`v1` = 42, `v2` = 43). Stored in both Bronze tables. |
| `jira_file` | env `JIRA_DATA_FILE` | Absolute path of the Jira JSONL file inside the container |

The Airflow logical date (`ds`) is passed to the loaders as the run date.

**Idempotent and incremental:** every load is `INSERT ... ON CONFLICT DO UPDATE`, so a repeated run creates no duplicates. The Silver and fact models only process rows whose Bronze `ingested_at` is newer than what they already hold. Try it: trigger the DAG with `{"file_version": "v2"}` after `v1`; the same 5,000 interactions are updated with new values (audit: 0 inserted, 5,000 updated) and flow through to Gold.

## 6. dbt models and tests

![dbt lineage](docs/diagrams/dbt_lineage_diagram.png)

* 13 models (2 staging views, 2 incremental Silver tables, 7 Gold dimensions, 2 incremental Gold facts) and 2 sources. Every model and column has a description in the `schema.yml` files.
* 55 tests: unique/not-null on every key, accepted values, relationships fact to dimension, tests on the Bronze sources, and 10 singular tests in `dbt/tests` (4 business rules, 2 row-count floors, 2 bronze-silver-gold reconciliations, 1 value-range test, 1 date-conversion check).
* `dbt docs generate` and `dbt docs serve` give the interactive lineage graph.

![dbt model build](docs/screenshots/dbt_models_13_passed.png)

The sample-backed run passed all 55 tests. The Airflow task log screenshot shows both the seven green tasks and the final dbt test summary:

![dbt tests](docs/screenshots/dbt_tests_55_passed.png)

## 7. Analytical queries and results

All queries are in `sql/analytical_queries.sql`. Queries 1 to 5 are the Project 1 example queries, joined to the dimension tables; query 6 is a monthly trend, query 7 a Jira question. The full output of the last run is saved in `docs/query_results.txt`.

| Q | Business question | complete_history | recent_context_retrieval | retrieval_compression |
|---|---|---:|---:|---:|
| 1 | Average context reduction (%) | 0.00 | 60.02 | 83.80 |
| 2 | Average input tokens | 7,289.87 | 2,571.66 | 1,206.49 |
| 3 | Average retrieval latency (ms) | 0.00 | 60.35 | 108.54 |
| 5 | Average retrieved memories per interaction | 0.00 | 4.99 | 6.03 |

Q4, interactions per project: Project 200 = 1,709, Project 100 = 1,650, Project 300 = 1,641 (total 5,000).
Q6, monthly trend (January and February 2026): average input tokens per strategy stay stable over time: 7,250.24 / 2,572.25 / 1,206.07 in January against 7,348.11 / 2,570.79 / 1,207.11 in February.
Q7, Jira issues per project and status: see `docs/query_results.txt`.

Screenshots of the five Project 1 queries: `docs/screenshots/query_01_context_reduction.png` to `query_05_retrieved_memories.png`.

### Project 3 dashboard: selected questions and validated results

The dashboard answers two questions for stakeholders choosing an agent memory strategy:

1. How much does each strategy reduce the selected context compared with full history?
2. What is the average retrieval latency for each strategy?

Both metrics are computed at one row per `gold.fact_agent_interaction`, joined to `gold.dim_project` and `gold.dim_memory_strategy`. Context reduction is the arithmetic mean of `context_reduction_pct`, in percent; latency is the arithmetic mean of `retrieval_latency_ms`, in milliseconds. Both are rounded to two decimal places. The Project filter applies to both charts and the metric table. `complete_history` has zero retrieval latency because it does not perform retrieval; this is not a like-for-like latency advantage.

The submitted results use the deterministic Agent `v1` generator (seed 42), 5,000 interactions (file SHA-256 `088D06B65FAF209B295D3CDCC98773CC9FA541612348A2681803FA238ED45895`), and the committed 25-issue Jira sample. A team run in Docker (`manual__project3_submission_v1_sample_20261224T2355`) passed all seven tasks. After the final changes, an offline `airflow dags test` on 25 December 2026 passed all seven tasks and all 55 dbt tests. The latest recorded Docker run on `main`, `manual__2026-12-27T20:22:12+00:00`, also passed all seven tasks; its dashboard check returned four `PASS` lines with the same results. See `docs/dashboard_validation_results.txt` and `docs/dashboard_check_output.txt`.

The all-project SQL check returned:

| Memory strategy | Interactions | Average context reduction (%) | Average retrieval latency (ms) |
|---|---:|---:|---:|
| `complete_history` | 1,667 | 0.00 | 0.00 |
| `recent_context_retrieval` | 1,667 | 60.02 | 60.35 |
| `retrieval_compression` | 1,666 | 83.80 | 108.54 |

For Project 100, the filter returned 1,650 interactions in total: 547 `complete_history`, 563 `recent_context_retrieval`, and 540 `retrieval_compression`. Their average context reductions were 0.00%, 60.41%, and 83.69%; average latencies were 0.00, 59.72, and 109.61 ms, respectively. The Streamlit interaction count changed to 1,650 when Project 100 was selected, matching the sum from `sql/dashboard_validation.sql`. The direct query output is saved in `docs/dashboard_validation_results.txt`.

The 60.02% all-project result is for the corrected `v1` generator. The 58.90% figure documented in `docs/synthetic_data.md` describes the earlier, invalid version and is not used as a final result. All Agent measurements are synthetic and do not establish real-world answer quality, token savings, or latency.

![Dashboard, all projects](docs/screenshots/dashboard_all_projects.png)

![Dashboard filtered to Project 100](docs/screenshots/dashboard_project100.png)

## 8. Bonus: semi-structured Jira data (JSON)

1. **Extract:** `scripts/ingest_jira.py` reads the JSONL file (UTF-16 or UTF-8), validates it (key and project present, no duplicate id) and stores each issue in `bronze.jira_issues_raw`: nested objects as JSONB columns, the whole record in `raw_payload`.
2. **Flatten:** the staging view and `silver_jira_issues` pull project, type, status, priority and dates out of the JSON.
3. **Dimensional model:** the Jira star schema in Gold.
4. **Compare:** `sql/jira_json_vs_relational.sql` answers one question on the raw JSON and on the star schema and checks that both are identical. Measured on the 10,000 issues: about 80 times faster on the star schema (median 6.7 ms against 519.8 ms) and 1.4 MB against 217 MB, with enforced keys; the JSONB table keeps the complete record and new fields without a model change. One machine, no JSON indexes tested. See `docs/semi_structured_jira.md`.

## 9. Running the project

### Prerequisites
Docker Desktop (or Docker Engine with Compose v2) and Git. About 3 GB of disk space.

### Environment variables

| Variable | Used by | Example | Meaning |
|---|---|---|---|
| `POSTGRES_DB` | PostgreSQL, scripts, dbt | `agent_memory` | Database name |
| `POSTGRES_USER` | PostgreSQL, scripts, dbt | `admin` | Database user |
| `POSTGRES_PASSWORD` | PostgreSQL, scripts, dbt | `change_me` | Database password (no default in the code) |
| `DB_HOST` | scripts, dbt | `postgres` | Host name inside the Docker network |
| `DB_PORT` | scripts, dbt | `5432` | Port inside the Docker network (the host port is 5433) |
| `JIRA_DATA_FILE` | DAG, `ingest_jira.py` | `/opt/airflow/sample_data/jira/apache_issues_sample.jsonl` | Jira file as a path inside the container |
| `AIRFLOW_UID` | Airflow image | `50000` | User id of the Airflow process |

### Setup

```bash
git clone https://github.com/muhammadzain727/agent-memory-pipeline.git
cd agent-memory-pipeline
```

Create the environment file. Windows PowerShell: `Copy-Item .env.example .env`. Linux or macOS: `cp .env.example .env`. Then set a password in `.env`.

```bash
docker compose up -d --build
docker compose ps
```

PostgreSQL must be `healthy`. On the first start `db/init/01_init.sql` creates the `bronze` and `audit` schemas and the raw tables (to start from scratch: `docker compose down -v`).

### Jira data

* **Quick start (default):** `.env.example` points to the committed sample `sample_data/jira/apache_issues_sample.jsonl` (25 issues). Nothing to download.
* **Full 10,000 issues:** download the dataset from Zenodo (link in section 3), extract the first 10,000 Apache issues as JSON lines, save them as `data/jira/extracted/apache_issues_10000.jsonl` and set `JIRA_DATA_FILE=/opt/airflow/data/jira/extracted/apache_issues_10000.jsonl` in `.env` (then `docker compose up -d`). To run the DAG once on another file without editing `.env`, trigger it with `{"jira_file": "/opt/airflow/data/jira/extracted/apache_issues_10000.jsonl"}`.
* **Make a new sample** from the full file (UTF-8 output, committed in Git):
  `docker compose exec airflow /opt/dbt-venv/bin/python /opt/airflow/scripts/make_jira_sample.py --input /opt/airflow/data/jira/extracted/apache_issues_10000.jsonl --output /opt/airflow/sample_data/jira/apache_issues_sample.jsonl --count 25`

### Run the pipeline

1. Open http://localhost:8080. User `admin`; the generated password is shown by
   `docker compose exec airflow cat /opt/airflow/standalone_admin_password.txt`
2. New DAGs start paused. Unpause and trigger `agent_memory_pipeline` in the UI, or:
   ```bash
   docker compose exec airflow airflow dags unpause agent_memory_pipeline
   docker compose exec airflow airflow dags trigger agent_memory_pipeline
   ```
3. When all 7 tasks are green, verify everything and save the output:
   ```bash
   docker compose exec -T postgres sh -c 'psql -U $POSTGRES_USER -d $POSTGRES_DB' < sql/verify_pipeline.sql
   docker compose exec -T postgres sh -c 'psql -U $POSTGRES_USER -d $POSTGRES_DB' < sql/analytical_queries.sql
   ```
   On Windows PowerShell (no `<` redirect): `Get-Content sql\verify_pipeline.sql | docker compose exec -T postgres sh -c 'psql -U $POSTGRES_USER -d $POSTGRES_DB'`
   `sql/verify_pipeline.sql` checks row counts per layer, the 9 primary and 7 foreign keys, orphan rows, indexes, the JSON-versus-star equivalence and shows the last audit rows. PostgreSQL is also reachable from the host on port 5433.
   The captured 25-issue sample-run verification is in `docs/sample_pipeline_verification.txt`; analytical query output is in `docs/query_results.txt`.

### Upgrading an existing database

If the database was built with an older version of the models, rebuild the incremental models once:
```bash
docker compose exec airflow /opt/dbt-venv/bin/dbt run --full-refresh --project-dir /opt/airflow/dbt --profiles-dir /opt/airflow/dbt
```

### Run dbt manually

```bash
docker compose exec airflow /opt/dbt-venv/bin/dbt run  --project-dir /opt/airflow/dbt --profiles-dir /opt/airflow/dbt
docker compose exec airflow /opt/dbt-venv/bin/dbt run-operation create_gold_constraints --project-dir /opt/airflow/dbt --profiles-dir /opt/airflow/dbt
docker compose exec airflow /opt/dbt-venv/bin/dbt test --project-dir /opt/airflow/dbt --profiles-dir /opt/airflow/dbt
```

### Run the dashboard

The Streamlit dashboard reads directly from the Agent Gold star schema. It compares
average context reduction and retrieval latency by memory strategy. The project
filter affects both charts and their result tables. These Agent measurements are
synthetic; they do not represent a production agent.

After the Airflow pipeline has completed successfully, build and start the dashboard:

```bash
docker compose up -d --build dashboard
```

Open http://localhost:8501. The dashboard container reads the PostgreSQL connection
settings from `.env` and connects to the `postgres` Compose service. To rebuild it
after changing its code or dependencies, run the same command again.
**Refresh:** trigger the DAG again (this refreshes the Gold layer), then reload the dashboard page; it does not cache query results. The submitted results use `file_version` `v1`.

**Automated check:** the script runs the dashboard headless, selects every filter option and compares the displayed count and table with values recalculated from Silver. Saved output: `docs/dashboard_check_output.txt`.

```bash
docker compose up -d --build dashboard
docker compose exec dashboard python /app/check_dashboard.py
```

To check the dashboard values against direct Gold-layer queries, select **All
projects** and then **Project 100** in the dashboard, and run:

```bash
docker compose exec -T postgres sh -c 'psql -U $POSTGRES_USER -d $POSTGRES_DB' < sql/dashboard_validation.sql
```

On Windows PowerShell:

```powershell
Get-Content sql\dashboard_validation.sql | docker compose exec -T postgres sh -c 'psql -U $POSTGRES_USER -d $POSTGRES_DB'
```

The first query is the all-project result; the second is the filtered result for
Project 100. Compare both metrics and interaction counts by strategy with the
corresponding dashboard tables. To validate another project, change `100` in the
second query to that project's key.

### Rebuild the poster and retrospective

The poster reads Gold and saves the values it shows in `poster/results.json`. The host needs Python 3.11 or newer; the official University of Tartu logo goes in `poster/ut_logo.svg` or `.png`.

```bash
python -m pip install playwright qrcode==8.0
python -m playwright install chromium
python poster/build_poster.py --offline
python report/build_retrospective.py
```

Offline mode reuses the saved, validated values and does not need a PostgreSQL driver. To query Gold instead, install `psycopg2-binary==2.9.10` from `poster/requirements.txt`, use a Python version with a compatible wheel (or configure the PostgreSQL client build tools), and set `POSTGRES_PASSWORD`; the database is expected at `localhost:5433`.

**Poster status:** The supplied University of Tartu logo is stored unchanged at `poster/ut_logo.png`. `Poster.pdf` was rebuilt in A0 portrait format from the saved validated `poster/results.json`. The latest recorded Docker validation on 27 December 2026 used Airflow run `manual__2026-12-27T20:22:12+00:00`; all seven DAG tasks succeeded and `scripts/check_dashboard.py` returned four `PASS` lines. The Docker daemon was unavailable during the 31 December documentation check, so that validation was not rerun. See `docs/dashboard_check_output.txt` and `docs/dashboard_validation_results.txt`.

## 10. Repository layout

| Path | Content |
|---|---|
| `airflow/` | Dockerfile and the DAG |
| `dashboard/` | Streamlit application, dependencies and Dockerfile |
| `poster/`, `report/` | Sources and build scripts of `Poster.pdf` and `Retrospective.pdf` |
| `dbt/` | dbt project: models (staging, silver, gold), macros, singular tests |
| `scripts/` | Data generation, ingestion, audit helper, Jira sample tool, dashboard check |
| `sql/` | Analytical queries, dashboard validation, JSON-versus-relational comparison, verification script |
| `db/init/` | Schemas and raw tables created on the first start |
| `sample_data/` | Small committed Jira sample |
| `docs/` | Architecture, synthetic data, semi-structured Jira, diagrams, screenshots, saved query results |

## 11. Project 2 team contributions

| Team member | Role | Contribution |
|---|---|---:|
| Muhammad Zain | First version of the pipeline: PostgreSQL setup, Airflow DAG, ingestion scripts, dbt models | 50% |
| Hashim Ali | Clean-environment verification and fixes, validation and audit logging, versioned and incremental loads, additional dbt tests, Jira star schema and JSON comparison (bonus), documentation, report | 50% |

The same statement is in `P2_Group11.pdf`.

## 12. Project 3 team contributions

| Team member | Role | Contribution |
|---|---|---:|
| Hashim Ali | Shared responsibility for Project 3 analysis, validation, documentation and presentation deliverables | 50% |
| Muhammad Zain | Shared responsibility for Project 3 analysis, validation, documentation and presentation deliverables | 50% |

## 13. AI assistance disclosure

The team used [ChatGPT](https://chatgpt.com/share/6b070e8a-4260-83ed-9b95-2c106d85e061?ogimg=plain) and GitHub Copilot in VS Code for project discussion, task breakdown, repository inspection, and drafting documentation. Copilot assistance was also used during the Project 3 snapshot/run verification and README update. The team checked the source configuration (Agent `v1`, seed 42), ran the selected Airflow pipeline and its seven tasks, executed `sql/dashboard_validation.sql`, and changed the live dashboard filter to Project 100 to compare its 1,650 interaction total with the query result. The earlier 58.90% value was rejected as a pre-fix result; 60.02% is the all-project figure returned by the verified `v1` run. Claude (Anthropic) was used on 25 December 2026 to review the repository, fix the time-zone handling of `date_key`, add the dashboard check and labels, and draft the poster, retrospective and README changes. The data remains synthetic, so no result establishes real-agent performance or answer quality.

## 14. Limitations

* The agent data is synthetic; the results do not describe a real agent.
* Airflow runs standalone with the SequentialExecutor and SQLite metadata inside the container, so DAG run history is lost when the container is recreated (the data in PostgreSQL is kept in a volume). A production setup would use PostgreSQL for the metadata and a Celery or Local executor.
* The two star schemas are not joined: the `issue_id` of the synthetic agent data is random and does not point to real Jira issues.
* The JSON-versus-relational timings come from one machine and are not a general benchmark.
