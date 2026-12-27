"""Check the values shown by the dashboard against the warehouse.

The dashboard is run headless with Streamlit's AppTest. For every option of
the Project filter, the displayed interaction count and table are compared
with values recalculated from the Silver token counts, so the check does not
reuse the dashboard's own query or the stored context_reduction_pct column.

Run after the pipeline, inside the dashboard container:
    docker compose exec dashboard python /app/check_dashboard.py
"""

import os
import sys
from contextlib import closing
from pathlib import Path

import psycopg2
from streamlit.testing.v1 import AppTest

HERE = Path(__file__).resolve().parent
# Repository layout first, container layout (/app) second.
APP = next(
    path for path in (HERE.parent / "dashboard" / "app.py", HERE / "app.py")
    if path.exists()
)

EXPECTED_QUERY = """
SELECT
    memory_strategy,
    COUNT(*),
    ROUND(AVG(ROUND((1 - selected_context_tokens::NUMERIC
                         / NULLIF(full_history_tokens, 0)) * 100, 2)), 2),
    ROUND(AVG(retrieval_latency_ms), 2)
FROM silver.silver_agent_interactions
WHERE (%s::INTEGER IS NULL OR project_id = %s)
GROUP BY memory_strategy
ORDER BY memory_strategy
"""


def expected(project_key):
    with closing(psycopg2.connect(
        host=os.getenv("DB_HOST", "postgres"),
        port=os.getenv("DB_PORT", "5432"),
        dbname=os.getenv("POSTGRES_DB", "agent_memory"),
        user=os.getenv("POSTGRES_USER", "admin"),
        password=os.environ["POSTGRES_PASSWORD"],
    )) as connection, connection.cursor() as cursor:
        cursor.execute(EXPECTED_QUERY, (project_key, project_key))
        return [
            (name, count, float(reduction), float(latency))
            for name, count, reduction, latency in cursor.fetchall()
        ]


def main():
    app = AppTest.from_file(str(APP), default_timeout=60).run()
    failures = 0

    for option in list(app.sidebar.selectbox[0].options):
        app.sidebar.selectbox[0].select(option).run()
        project_key = None if option == "All projects" else int(option.split()[-1])

        rows = expected(project_key)
        shown = [tuple(row) for row in app.dataframe[0].value.itertuples(index=False)]
        total = f"{sum(row[1] for row in rows):,}"
        passed = shown == rows and app.metric[0].value == total
        failures += not passed

        print(f"{'PASS' if passed else 'FAIL'}  {option}: {total} interactions")
        for name, count, reduction, latency in rows:
            print(f"      {name:<26}{count:>6}{reduction:>8.2f} %{latency:>9.2f} ms")

    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
