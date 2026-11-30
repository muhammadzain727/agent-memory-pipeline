{#
    Creates the primary and foreign keys of the Gold layer.

    dbt rebuilds every table on each run, which drops the old constraints,
    so Airflow calls this macro after the dbt build. Each statement first
    checks pg_constraint, so running the macro again is safe.
#}
{% macro create_gold_constraints() %}

{% if execute %}

{# (table, constraint name, key column) #}
{% set primary_keys = [
    ('dim_date', 'pk_dim_date', 'date_key'),
    ('dim_project', 'pk_dim_project', 'project_key'),
    ('dim_memory_strategy', 'pk_dim_memory_strategy', 'memory_strategy_key'),
    ('fact_agent_interaction', 'pk_fact_agent_interaction', 'interaction_id'),
    ('dim_jira_project', 'pk_dim_jira_project', 'project_key'),
    ('dim_issue_type', 'pk_dim_issue_type', 'issue_type_key'),
    ('dim_issue_status', 'pk_dim_issue_status', 'status_key'),
    ('dim_issue_priority', 'pk_dim_issue_priority', 'priority_key'),
    ('fact_jira_issue', 'pk_fact_jira_issue', 'issue_id')
] %}

{# (fact table, constraint name, fact column, dimension table, dimension column) #}
{% set foreign_keys = [
    ('fact_agent_interaction', 'fk_fact_date', 'date_key', 'dim_date', 'date_key'),
    ('fact_agent_interaction', 'fk_fact_project', 'project_key', 'dim_project', 'project_key'),
    ('fact_agent_interaction', 'fk_fact_memory_strategy', 'memory_strategy_key', 'dim_memory_strategy', 'memory_strategy_key'),
    ('fact_jira_issue', 'fk_jira_project', 'project_key', 'dim_jira_project', 'project_key'),
    ('fact_jira_issue', 'fk_jira_issue_type', 'issue_type_key', 'dim_issue_type', 'issue_type_key'),
    ('fact_jira_issue', 'fk_jira_status', 'status_key', 'dim_issue_status', 'status_key'),
    ('fact_jira_issue', 'fk_jira_priority', 'priority_key', 'dim_issue_priority', 'priority_key')
] %}

{% for table_name, constraint_name, key_column in primary_keys %}
    {% set statement %}
        DO $$ BEGIN
            IF NOT EXISTS (
                SELECT 1 FROM pg_constraint
                WHERE conname = '{{ constraint_name }}'
                  AND conrelid = 'gold.{{ table_name }}'::regclass
            ) THEN
                ALTER TABLE gold.{{ table_name }}
                    ADD CONSTRAINT {{ constraint_name }} PRIMARY KEY ({{ key_column }});
            END IF;
        END $$
    {% endset %}
    {% do run_query(statement) %}
{% endfor %}

{% for table_name, constraint_name, column_name, dim_table, dim_column in foreign_keys %}
    {% set statement %}
        DO $$ BEGIN
            IF NOT EXISTS (
                SELECT 1 FROM pg_constraint
                WHERE conname = '{{ constraint_name }}'
                  AND conrelid = 'gold.{{ table_name }}'::regclass
            ) THEN
                ALTER TABLE gold.{{ table_name }}
                    ADD CONSTRAINT {{ constraint_name }}
                    FOREIGN KEY ({{ column_name }})
                    REFERENCES gold.{{ dim_table }}({{ dim_column }});
            END IF;
        END $$
    {% endset %}
    {% do run_query(statement) %}
{% endfor %}

{% endif %}

{% endmacro %}
