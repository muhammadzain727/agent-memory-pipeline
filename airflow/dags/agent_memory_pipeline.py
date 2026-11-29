import logging
import os
from datetime import datetime, timedelta

from airflow import DAG
from airflow.models.param import Param
from airflow.operators.bash import BashOperator


log = logging.getLogger(__name__)


def log_failure(context):
    """Called by Airflow when a task has used up its retries.

    It writes one clear line to the task log. In a real deployment this is the
    place to send an e-mail or a chat message.
    """
    task_instance = context["task_instance"]
    log.error(
        "PIPELINE FAILURE: dag=%s task=%s run=%s try=%s error=%s",
        task_instance.dag_id,
        task_instance.task_id,
        context.get("run_id"),
        task_instance.try_number,
        context.get("exception"),
    )


default_args = {
    "owner": "data_engineering_team",
    "depends_on_past": False,
    "on_failure_callback": log_failure,
    "retries": 1,
    "retry_delay": timedelta(minutes=2)
}

PYTHON = "/opt/dbt-venv/bin/python"
SCRIPTS = "/opt/airflow/scripts"
DBT_ARGS = "--project-dir /opt/airflow/dbt --profiles-dir /opt/airflow/dbt"

# The version is part of the file name, so a new version is a new file:
# file_version=v1 reads agent_conversations_v1.json.
AGENT_FILE = (
    "/opt/airflow/data/agent/agent_conversations_{{ params.file_version }}.json"
)

# Default Jira input. It comes from the JIRA_DATA_FILE environment variable
# (set in .env, see .env.example) and can be overridden for a single run with
# the jira_file parameter, for example to load the small committed sample.
JIRA_DEFAULT_FILE = os.getenv(
    "JIRA_DATA_FILE",
    "/opt/airflow/data/jira/extracted/apache_issues_10000.jsonl"
)

# Both parameters end up inside shell commands, so they are validated with a
# pattern: only letters, digits and a few safe characters are accepted.
FILE_VERSION_PATTERN = r"^[A-Za-z0-9_.-]{1,20}$"
JIRA_FILE_PATTERN = r"^/[A-Za-z0-9_./-]{1,200}$"


with DAG(
    dag_id="agent_memory_pipeline",
    description="Agent and Jira ingestion, dbt transformations and quality tests",
    doc_md="""
### Agent memory pipeline

1. `generate_agent_data` creates the synthetic Agent interactions (fixed seed).
2. `validate_agent_data` checks the file before anything is loaded.
3. `load_agent_bronze_data` and `load_jira_bronze_data` upsert into bronze
   and write one row each to `audit.pipeline_runs`.
4. `dbt_transformations` builds staging, silver and gold.
5. `create_gold_relationships` adds primary and foreign keys to gold.
6. `dbt_data_quality_tests` runs the dbt tests.

Parameters (validated before the run starts):

* `file_version` (default `v1`): selects the Agent source file and its seed
  (v1 = seed 42, v2 = seed 43). Stored in both bronze tables. Running v2 after
  v1 updates the same 5,000 interactions with new values.
* `jira_file`: Jira JSONL file (UTF-16 or UTF-8). Default: env var
  `JIRA_DATA_FILE`.

Every load is an upsert, so a re-run creates no duplicates. Silver and the
Gold fact tables are incremental models.
""",
    default_args=default_args,
    start_date=datetime(2026, 11, 1),
    schedule="@daily",
    catchup=False,
    max_active_runs=1,
    params={
        "file_version": Param(
            "v1",
            type="string",
            pattern=FILE_VERSION_PATTERN,
            description="Source file version, for example v1 or v2"
        ),
        "jira_file": Param(
            JIRA_DEFAULT_FILE,
            type="string",
            pattern=JIRA_FILE_PATTERN,
            description="Absolute path of the Jira JSONL file in the container"
        )
    },
    tags=["data-engineering", "ingestion", "bronze", "dbt", "gold"]
) as dag:

    generate_agent_data = BashOperator(
        task_id="generate_agent_data",
        bash_command=(
            f"{PYTHON} {SCRIPTS}/generate_synthetic_data.py "
            "--output '" + AGENT_FILE + "' "
            "--file-version '{{ params.file_version }}'"
        )
    )

    validate_agent_data = BashOperator(
        task_id="validate_agent_data",
        bash_command=(
            f"{PYTHON} {SCRIPTS}/ingest_agent.py validate "
            "--file-path '" + AGENT_FILE + "'"
        )
    )

    load_agent_bronze = BashOperator(
        task_id="load_agent_bronze_data",
        bash_command=(
            f"{PYTHON} {SCRIPTS}/ingest_agent.py load "
            "--file-path '" + AGENT_FILE + "' "
            "--file-version '{{ params.file_version }}' "
            "--run-date '{{ ds }}'"
        )
    )

    load_jira_bronze = BashOperator(
        task_id="load_jira_bronze_data",
        bash_command=(
            f"{PYTHON} {SCRIPTS}/ingest_jira.py "
            "--file-path '{{ params.jira_file }}' "
            "--file-version '{{ params.file_version }}' "
            "--run-date '{{ ds }}'"
        )
    )

    dbt_run = BashOperator(
        task_id="dbt_transformations",
        bash_command=f"/opt/dbt-venv/bin/dbt run {DBT_ARGS}"
    )

    create_gold_relationships = BashOperator(
        task_id="create_gold_relationships",
        bash_command=(
            "/opt/dbt-venv/bin/dbt run-operation create_gold_constraints "
            + DBT_ARGS
        )
    )

    dbt_test = BashOperator(
        task_id="dbt_data_quality_tests",
        bash_command=f"/opt/dbt-venv/bin/dbt test {DBT_ARGS}"
    )

    generate_agent_data >> validate_agent_data >> load_agent_bronze

    [load_agent_bronze, load_jira_bronze] >> dbt_run

    dbt_run >> create_gold_relationships >> dbt_test
