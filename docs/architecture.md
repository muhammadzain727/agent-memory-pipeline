# Project Architecture

## 1. Introduction

The project implements a data engineering pipeline for analysing long term AI Agent memory management.

It combines public Jira issue data with synthetic AI Agent interactions. The architecture uses Apache Airflow for orchestration, PostgreSQL for storage and dbt for data transformation and testing.

The pipeline follows a Medallion Architecture with Bronze, Staging, Silver and Gold layers.

## 2. High Level Architecture

The architecture consists of five main components:

1. **Data Sources:** Public Jira data and synthetic Agent interactions.
2. **Ingestion:** Python scripts load source records into PostgreSQL.
3. **Orchestration:** Airflow manages task execution and dependencies.
4. **Transformation:** dbt creates staging, Silver and Gold models.
5. **Analytics:** SQL queries and a Streamlit dashboard analyse the Gold star schema.

## 3. Architecture Flow

```mermaid
flowchart TD
    A["Public Jira Dataset"] --> B["Jira Ingestion"]
    C["Synthetic Agent Data"] --> D["Generate and Validate"]
    D --> E["Agent Ingestion"]

    B --> F["Bronze Layer"]
    E --> F

    F --> G["Staging Views"]
    G --> H["Silver Layer"]

    H --> I["Gold Dimensions<br/>(Agent and Jira)"]
    H --> J["Gold Fact Tables<br/>(Agent and Jira)"]

    I --> J
    J --> K["Analytical SQL Queries"]
    J --> N["Streamlit Dashboard"]
    K --> L["Business Results"]

    M["Apache Airflow"] -.-> B
    M -.-> D
    M -.-> E
    M -.-> G
    M -.-> H
    M -.-> I
    M -.-> J
```

## 4. Data Sources

### Jira Dataset

The first source contains public Jira issue records. A sample of 10,000 issues is extracted and loaded into the Bronze layer.

### Synthetic Agent Interactions

The second source contains approximately 5,000 synthetic Agent interactions.

Each interaction includes information such as:

* Interaction ID and timestamp
* User and project identifiers
* Issue identifier
* Memory strategy
* Full history token count
* Selected context token count
* Input token count
* Retrieved memory count
* Retrieval latency
* Response latency

The synthetic dataset allows comparison of different memory strategies without requiring a production AI Agent.

## 5. Medallion Architecture

### Bronze Layer

The Bronze layer stores the original ingested records.

Main tables:

* `jira_issues_raw`
* `agent_interactions_raw`

Data is loaded using Python ingestion scripts. Jira ingestion uses PostgreSQL upsert logic based on issue identifiers.

### Staging Layer

The staging layer contains dbt views.

Models:

* `stg_jira_issues`
* `stg_agent_interactions`

These models extract required fields and prepare source data for further transformations.

### Silver Layer

The Silver layer contains cleaned and structured datasets.

Models:

* `silver_jira_issues`
* `silver_agent_interactions`

The Agent Silver model contains 5,000 experiment interactions. The Jira Silver model contains 10,000 issues.

### Gold Layer

Calendar dates (`date_key`) are taken in UTC, independent of the database server time zone.

The Gold layer provides two analytical star schemas.

**Agent star schema** (grain: one agent interaction)

`fact_agent_interaction` contains interaction measurements such as token consumption, retrieved memory counts, retrieval latency and context reduction. Its dimensions are:

* `dim_date`: Date related information.
* `dim_project`: Project information.
* `dim_memory_strategy`: Memory strategy descriptions.

**Jira star schema** (grain: one Jira issue)

`fact_jira_issue` is built from the semi-structured Jira JSON after it has been flattened in staging and Silver. It holds the issue identifiers, the creation and last update dates, the days between them and the length of the summary and description. Its dimensions are:

* `dim_jira_project`: Jira project key and name.
* `dim_issue_type`: Issue types such as Bug.
* `dim_issue_status`: Issue statuses such as Open.
* `dim_issue_priority`: Issue priorities such as Major.

Primary keys are defined on every Gold table, and both fact tables connect to their dimensions through foreign keys (9 primary keys and 7 foreign keys in total).

The agent interactions carry an `issue_id`, but these values are synthetic and do not point to real Jira issues, so the two star schemas are not joined (see `docs/synthetic_data.md`).

## 6. Airflow Orchestration

Apache Airflow controls the complete pipeline using seven tasks.

| Task | Responsibility |
|---|---|
| `generate_agent_data` | Generates the synthetic Agent interactions (fixed seed 42) into a versioned file |
| `validate_agent_data` | Rejects the file when a field is missing, an ID is duplicated, a value is negative or the selected context is larger than the full history |
| `load_agent_bronze_data` | Upserts Agent records into Bronze and writes a row to `audit.pipeline_runs` |
| `load_jira_bronze_data` | Upserts Jira records into Bronze and writes a row to `audit.pipeline_runs` |
| `dbt_transformations` | Builds all dbt models |
| `create_gold_relationships` | Creates Gold primary and foreign keys |
| `dbt_data_quality_tests` | Executes dbt quality tests |

Both ingestion branches must finish before dbt transformations begin.

After the Gold models are built, the relationship task creates the database constraints. Finally, dbt executes its data quality tests.

The DAG has two parameters, both validated with a regular expression before any task starts because they are used inside shell commands: `file_version` (default `v1`) and `jira_file` (default: environment variable `JIRA_DATA_FILE`). The Airflow logical date (`{{ ds }}`) is passed to the loaders as the run date. The Agent source file name contains the version (`agent_conversations_v1.json`) and the version also selects the random seed (v1 = 42, v2 = 43), so a new version is really new data: loading v2 after v1 updates the same 5,000 interactions with new values. The version is stored in the `file_version` column of both bronze tables. Every load is an upsert on the business key, so running the pipeline again for the same file creates no duplicates; the audit table records how many rows were inserted and how many were updated.

## 7. dbt Transformation Design

dbt manages transformations through model dependencies using `ref()`.

The project contains thirteen models:

| Layer | Model count |
|---|---:|
| Staging | 2 |
| Silver | 2 |
| Gold | 9 (2 facts and 7 dimensions) |
| Total | 13 |

Materialization: the staging models are views. The two Silver models and the two Gold fact tables are **incremental models** with a unique key (`interaction_id` or `issue_id`) and indexes: after the first build, only rows whose bronze `ingested_at` is newer than the newest row already in the table are processed, and `unique_key` makes dbt replace the old version of an updated row. The seven Gold dimensions are small and are rebuilt on every run. Because the fact tables are dropped-and-referenced by foreign keys, each Jira fact depends explicitly on its dimensions so that dbt never rebuilds a dimension while the fact table is being written (this avoided a deadlock found during testing). After a change to a model definition, rebuild once with `dbt run --full-refresh`.

The Gold relationship creation is handled by a dbt macro called `create_gold_constraints`.

Airflow invokes this macro after dbt transformations. It checks whether the constraints already exist before creating them, making the operation safe to retry.

The project contains 55 dbt tests: unique and not null checks on every key, accepted values for the memory strategy, relationship tests from each fact table to its dimensions, tests on the bronze sources, and ten singular tests in `dbt/tests`: four business rules (selected context never above full history, input tokens never below selected context, no context reduction for complete history, the Jira fact table holding every Silver issue), two row-count floors, two bronze-to-silver-to-gold reconciliations, a value range test for the Agent measures and a check that the Jira dates were converted to real dates.

## 8. Database Design and Technology Selection

PostgreSQL 16 was selected for this workload:

* **Query patterns:** grouped aggregations over a small star schema with many-to-one joins.
* **Data volume:** 5,000 agent interactions and up to 10,000 Jira issues, far below the size at which a columnar engine matters.
* **Update patterns:** repeated loads upsert rows on a business key, and incremental models replace changed rows. Row-level updates and enforced primary and foreign keys are a natural fit.
* **Semi-structured data:** JSONB keeps the complete Jira records next to the relational tables.
* **Deployment:** one server in Docker Compose that Airflow, dbt and the dashboard can use at the same time.

| Alternative | Why it was not chosen |
|---|---|
| DuckDB | Columnar and simple to run, but an embedded file database where only one process can write, which is awkward when Airflow, dbt and the dashboard are separate containers. |
| ClickHouse | Very fast on large analytical scans, but frequent upserts and enforced foreign keys do not fit its model, and it adds operational work that this data volume does not justify. |

The database separates data into four schemas:

* `bronze`
* `staging`
* `silver`
* `gold`

This separation makes the data processing stages easier to manage and understand.

## 9. Analytical Layer

The Gold star schema supports five analytical questions:

1. Context reduction by memory strategy.
2. Average input tokens by memory strategy.
3. Average retrieval latency by memory strategy.
4. Number of interactions by project.
5. Average retrieved memories by strategy.

These queries help compare memory strategies and understand the relationship between context size, token consumption and retrieval latency.

## 10. Validation Results

The fresh environment verification produced the following results:

| Component | Verified result |
|---|---:|
| Jira Bronze | 10,000 records |
| Agent Bronze | 5,000 records |
| Jira Silver | 10,000 records |
| Agent Silver | 5,000 records |
| Gold agent fact table | 5,000 records |
| Gold Jira fact table | 10,000 records |
| dbt models | 13 successful |
| dbt tests | 55 passed |
| Gold constraints | 9 primary keys and 7 foreign keys |
| Airflow tasks | 7 successful |

The five analytical queries were also executed successfully.

## 11. Limitations

The Agent interaction dataset is synthetic. The token counts, retrieval latency and memory retrieval measurements are experimental values generated for this project.

The results demonstrate a data engineering and analytical workflow. They do not represent real world production performance.

## 12. Conclusion

The implemented architecture provides an automated pipeline for ingesting, validating, transforming and analysing Jira and synthetic Agent interaction data.

Airflow manages the workflow, PostgreSQL stores the data, and dbt manages transformations and data quality.

The Gold star schema provides a structured foundation for analysing different AI Agent memory management strategies.