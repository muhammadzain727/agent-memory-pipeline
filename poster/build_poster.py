"""Build Poster.pdf (A0, portrait) from the Gold layer.

    pip install -r poster/requirements.txt && playwright install chromium
    python poster/build_poster.py              # query Gold, then render
    python poster/build_poster.py --offline    # reuse poster/results.json

Put the official University of Tartu logo in poster/ as ut_logo.svg or
ut_logo.png before the final build.
"""

import argparse
import base64
import io
import json
import os
from contextlib import closing
from pathlib import Path

import qrcode
import qrcode.image.svg
from playwright.sync_api import sync_playwright

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
REPOSITORY = "https://github.com/muhammadzain727/agent-memory-pipeline"

QUERY = """
SELECT
    p.project_name,
    m.strategy_name,
    COUNT(*),
    ROUND(AVG(f.context_reduction_pct), 2)::DOUBLE PRECISION,
    ROUND(AVG(f.retrieval_latency_ms), 2)::DOUBLE PRECISION
FROM gold.fact_agent_interaction AS f
JOIN gold.dim_project AS p ON p.project_key = f.project_key
JOIN gold.dim_memory_strategy AS m
    ON m.memory_strategy_key = f.memory_strategy_key
GROUP BY GROUPING SETS ((m.strategy_name), (p.project_name, m.strategy_name))
ORDER BY p.project_name NULLS FIRST, m.strategy_name
"""

STRATEGIES = {
    "complete_history": ("Complete history", "#8a94a6"),
    "recent_context_retrieval": ("Recent context + retrieval", "#2f80c9"),
    "retrieval_compression": ("Retrieval + compression", "#10325c"),
}


def extract():
    """Read the displayed values from Gold and save them for offline builds."""
    import psycopg2

    with closing(psycopg2.connect(
        host=os.getenv("DB_HOST", "localhost"),
        port=os.getenv("DB_PORT", "5433"),
        dbname=os.getenv("POSTGRES_DB", "agent_memory"),
        user=os.getenv("POSTGRES_USER", "admin"),
        password=os.environ["POSTGRES_PASSWORD"],
    )) as connection, connection.cursor() as cursor:
        cursor.execute(QUERY)
        rows = [
            {"project": project or "All projects", "strategy": strategy,
             "interactions": count, "reduction_pct": reduction,
             "latency_ms": latency}
            for project, strategy, count, reduction, latency in cursor.fetchall()
        ]
    (HERE / "results.json").write_text(json.dumps(rows, indent=2) + "\n")
    return rows


def bar_chart(rows, field, maximum, unit, zero_label):
    """Horizontal bar chart as inline SVG, with a zero-based axis."""
    parts = ['<svg viewBox="0 0 1000 400" width="100%">']
    for i, row in enumerate(rows):
        name, colour = STRATEGIES[row["strategy"]]
        y = i * 135
        value = row[field]
        width = value / maximum * 780
        label = zero_label if value == 0 else f"{value:.2f}{unit}"
        parts.append(
            f'<text x="0" y="{y + 36}" font-size="34">{name}</text>'
            f'<rect x="0" y="{y + 52}" width="{max(width, 4):.1f}" height="62" '
            f'fill="{colour}"/>'
            f'<text x="{max(width, 4) + 18:.1f}" y="{y + 97}" font-size="40" '
            f'font-weight="bold">{label}</text>'
        )
    return "".join(parts) + "</svg>"


def logo():
    for name, mime in (("ut_logo.svg", "image/svg+xml"), ("ut_logo.png", "image/png")):
        path = HERE / name
        if path.exists():
            data = base64.b64encode(path.read_bytes()).decode()
            return f'<img class="logo" alt="University of Tartu" src="data:{mime};base64,{data}">'
    print("WARNING: no poster/ut_logo.svg or .png - the poster is NOT ready to submit.")
    return '<div class="logo missing">University of Tartu logo<br>missing</div>'


def qr_code():
    buffer = io.BytesIO()
    qrcode.make(REPOSITORY, image_factory=qrcode.image.svg.SvgPathImage,
                border=1).save(buffer)
    data = base64.b64encode(buffer.getvalue()).decode()
    return f'<img class="qr" alt="Repository QR code" src="data:image/svg+xml;base64,{data}">'


def render(rows):
    totals = [row for row in rows if row["project"] == "All projects"]
    by_strategy = {row["strategy"]: row for row in totals}
    recent = by_strategy["recent_context_retrieval"]
    compressed = by_strategy["retrieval_compression"]

    table = []
    for project in ["All projects"] + sorted({r["project"] for r in rows} - {"All projects"}):
        values = {r["strategy"]: r for r in rows if r["project"] == project}
        count = sum(r["interactions"] for r in values.values())
        cells = "".join(
            f'<td>{values[s]["reduction_pct"]:.2f}</td>' for s in list(STRATEGIES)[1:]
        ) + "".join(
            f'<td>{values[s]["latency_ms"]:.2f}</td>' for s in list(STRATEGIES)[1:]
        )
        table.append(f"<tr><th>{project}</th><td>{count:,}</td>{cells}</tr>")

    fields = {
        "LOGO": logo(),
        "QR": qr_code(),
        "REPOSITORY": REPOSITORY.removeprefix("https://"),
        "TOTAL": f"{sum(r['interactions'] for r in totals):,}",
        "REDUCTION_CHART": bar_chart(totals, "reduction_pct", 100, " %", "0.00 % (baseline)"),
        "LATENCY_CHART": bar_chart(totals, "latency_ms", 130, " ms", "no retrieval step"),
        "TABLE": "".join(table),
        "EXTRA_REDUCTION": f"{compressed['reduction_pct'] - recent['reduction_pct']:.2f}",
        "EXTRA_LATENCY": f"{compressed['latency_ms'] - recent['latency_ms']:.2f}",
        "RECENT_REDUCTION": f"{recent['reduction_pct']:.2f}",
        "RECENT_LATENCY": f"{recent['latency_ms']:.2f}",
        "COMPRESSED_REDUCTION": f"{compressed['reduction_pct']:.2f}",
        "COMPRESSED_LATENCY": f"{compressed['latency_ms']:.2f}",
    }
    html = (HERE / "poster.html").read_text(encoding="utf-8")
    for key, value in fields.items():
        html = html.replace("{{" + key + "}}", value)
    return html


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--offline", action="store_true")
    arguments = parser.parse_args()

    rows = (json.loads((HERE / "results.json").read_text())
            if arguments.offline else extract())

    with sync_playwright() as playwright:
        browser = playwright.chromium.launch()
        page = browser.new_page(viewport={"width": 3179, "height": 4494})
        page.set_content(render(rows), wait_until="load")
        overflow = page.evaluate(
            "() => document.querySelector('.sheet').scrollHeight"
            " - document.querySelector('.sheet').clientHeight"
        )
        if overflow > 0:
            raise SystemExit(f"Poster content is {overflow}px taller than A0.")
        spare = page.evaluate(
            "() => document.querySelector('footer').offsetTop"
            " - [...document.querySelectorAll('section')].pop().getBoundingClientRect().bottom"
        )
        print(f"Spare space above footer: {spare:.0f}px")
        page.pdf(path=str(ROOT / "Poster.pdf"), width="841mm", height="1189mm",
                 print_background=True)
        browser.close()
    print("Wrote Poster.pdf")


if __name__ == "__main__":
    main()
