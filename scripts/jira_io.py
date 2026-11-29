"""Small helper shared by the Jira scripts: find out how a file is encoded."""

import codecs
from pathlib import Path


def detect_encoding(data_file):
    """Pick the text encoding from the byte order mark at the start of the file.

    The public Jira dataset is a UTF-16 file; a small sample made with
    scripts/make_jira_sample.py is UTF-8. Both are accepted.
    """
    with Path(data_file).open("rb") as file:
        start = file.read(4)

    if start.startswith((codecs.BOM_UTF16_LE, codecs.BOM_UTF16_BE)):
        return "utf-16"

    if start.startswith(codecs.BOM_UTF8):
        return "utf-8-sig"

    # No byte order mark: UTF-16 text has a zero byte next to every ASCII
    # character, UTF-8 text does not.
    if len(start) >= 2 and start[1] == 0:
        return "utf-16-le"

    if len(start) >= 2 and start[0] == 0:
        return "utf-16-be"

    return "utf-8"
