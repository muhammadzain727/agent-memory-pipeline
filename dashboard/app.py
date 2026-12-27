import os
from contextlib import closing

import altair as alt
import pandas as pd
import psycopg2
import streamlit as st


PROJECTS_QUERY = """
SELECT project_key, project_name
FROM gold.dim_project
ORDER BY project_key
"""

METRICS_QUERY = """
SELECT
    m.strategy_name,
    COUNT(*) AS interaction_count,
    ROUND(AVG(f.context_reduction_pct), 2)::DOUBLE PRECISION
        AS avg_context_reduction_pct,
    ROUND(AVG(f.retrieval_latency_ms), 2)::DOUBLE PRECISION
        AS avg_retrieval_latency_ms
FROM gold.fact_agent_interaction AS f
JOIN gold.dim_project AS p
    ON p.project_key = f.project_key
JOIN gold.dim_memory_strategy AS m
    ON m.memory_strategy_key = f.memory_strategy_key
WHERE (%s IS NULL OR p.project_key = %s)
GROUP BY m.strategy_name
ORDER BY m.strategy_name
"""


STRATEGY_ORDER = [
    "complete_history",
    "recent_context_retrieval",
    "retrieval_compression",
]


def get_connection():
    password = os.getenv("POSTGRES_PASSWORD")
    if not password:
        raise RuntimeError("POSTGRES_PASSWORD is not set. Configure it in .env.")

    return psycopg2.connect(
        host=os.getenv("DB_HOST", "postgres"),
        port=os.getenv("DB_PORT", "5432"),
        dbname=os.getenv("POSTGRES_DB", "agent_memory"),
        user=os.getenv("POSTGRES_USER", "admin"),
        password=password,
    )


def query_dataframe(query, parameters=()):
    with closing(get_connection()) as connection:
        with connection.cursor() as cursor:
            cursor.execute(query, parameters)
            rows = cursor.fetchall()
            columns = [column.name for column in cursor.description]

    return pd.DataFrame(rows, columns=columns)


def render_metric_chart(metrics, metric_column, axis_title, value_suffix):
    data = metrics.copy()
    data["value_label"] = data[metric_column].map(
        lambda value: f"{value:.2f}{value_suffix}"
    )
    if metric_column == "avg_retrieval_latency_ms":
        # 0 ms for complete_history means "nothing was retrieved".
        data.loc[
            data["strategy_name"] == "complete_history", "value_label"
        ] = "no retrieval step"

    base = alt.Chart(alt.Data(values=data.to_dict(orient="records"))).encode(
        x=alt.X(
            f"{metric_column}:Q",
            title=axis_title,
            # Head room so the label after the longest bar is not cut off.
            scale=alt.Scale(domain=[0, max(data[metric_column].max() * 1.2, 1)]),
        ),
        y=alt.Y(
            "strategy_name:N",
            title="Memory strategy",
            sort=STRATEGY_ORDER,
            axis=alt.Axis(labelLimit=300),
        ),
    )
    bars = base.mark_bar().encode(
        tooltip=[
            alt.Tooltip("strategy_name:N", title="Memory strategy"),
            alt.Tooltip("interaction_count:Q", title="Interactions", format=","),
            alt.Tooltip(f"{metric_column}:Q", title=axis_title, format=".2f"),
        ]
    )
    labels = base.mark_text(align="left", dx=6, fontSize=13, color="#808495").encode(
        text="value_label:N"
    )
    st.altair_chart((bars + labels).properties(height=200), use_container_width=True)


st.set_page_config(page_title="Agent Memory Strategy Analysis", layout="wide")
st.title("Agent memory strategy analysis")
st.write(
    "Compare context reduction and retrieval latency across the memory strategies "
    "in the Project 2 Gold layer."
)
st.caption(
    "Agent interaction measurements are synthetic and illustrate this project's "
    "pipeline; they are not measurements of a production agent."
)

try:
    projects = query_dataframe(PROJECTS_QUERY)
except (psycopg2.Error, RuntimeError) as error:
    st.error(
        "Could not load Gold-layer projects. Check that PostgreSQL is running, "
        "POSTGRES_PASSWORD is configured in .env, and the Airflow/dbt pipeline "
        f"has completed successfully. Database error: {error}"
    )
    st.stop()

project_options = {"All projects": None}
project_options.update(
    {
        row.project_name: row.project_key
        for row in projects.itertuples(index=False)
    }
)
selected_project_name = st.sidebar.selectbox(
    "Project",
    options=list(project_options),
    help="This filter affects both charts and their result tables.",
)
selected_project_key = project_options[selected_project_name]

try:
    metrics = query_dataframe(
        METRICS_QUERY,
        (selected_project_key, selected_project_key),
    )
except (psycopg2.Error, RuntimeError) as error:
    st.error(f"Could not load Gold-layer metrics. Database error: {error}")
    st.stop()

if metrics.empty:
    st.warning("No Agent interactions are available for the selected project.")
    st.stop()

total_interactions = int(metrics["interaction_count"].sum())
st.metric("Interactions in selection", f"{total_interactions:,}")
st.caption(
    f"Project filter: {selected_project_name}. It changes the interaction count, "
    "both charts and the table below."
)

st.subheader("Context reduction by memory strategy")
render_metric_chart(
    metrics,
    "avg_context_reduction_pct",
    "Average context reduction (%)",
    "%",
)

st.subheader("Retrieval latency by memory strategy")
render_metric_chart(
    metrics,
    "avg_retrieval_latency_ms",
    "Average retrieval latency (ms)",
    " ms",
)

st.subheader("Metric values by memory strategy")
st.dataframe(
    metrics.rename(
        columns={
            "strategy_name": "Memory strategy",
            "interaction_count": "Interactions",
            "avg_context_reduction_pct": "Average reduction (%)",
            "avg_retrieval_latency_ms": "Average retrieval latency (ms)",
        }
    ),
    hide_index=True,
    use_container_width=True,
)

st.caption(
    "The complete_history strategy does not retrieve memories; its 0 ms value "
    "represents no retrieval step, not a like-for-like retrieval speed advantage."
)
