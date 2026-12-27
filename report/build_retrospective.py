"""Build Retrospective.pdf from report/retrospective.html."""

from pathlib import Path

from playwright.sync_api import sync_playwright

HERE = Path(__file__).resolve().parent

with sync_playwright() as playwright:
    browser = playwright.chromium.launch()
    page = browser.new_page()
    page.goto((HERE / "retrospective.html").as_uri(), wait_until="load")
    page.pdf(path=str(HERE.parent / "Retrospective.pdf"),
             prefer_css_page_size=True, display_header_footer=True,
             header_template="<span></span>",
             footer_template='<div style="font-size:9px;width:100%;text-align:center">'
                             '<span class="pageNumber"></span> / <span class="totalPages"></span></div>')
    browser.close()
