"""Create a small UTF-8 sample of the public Jira dataset.

The full file (apache_issues_10000.jsonl, about 550 MB, UTF-16) is too big for
Git. This script copies the first N issues into a small UTF-8 file that can be
committed and that the pipeline reads exactly like the full file.

Usage:
    python scripts/make_jira_sample.py \
        --input data/jira/extracted/apache_issues_10000.jsonl \
        --output data/jira/sample/apache_issues_sample.jsonl --count 25
"""

import argparse
import json
from pathlib import Path

from jira_io import detect_encoding


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--input", required=True, help="Full Jira JSONL file.")
    parser.add_argument("--output", required=True, help="Sample file to write.")
    parser.add_argument("--count", type=int, default=25)
    args = parser.parse_args()

    source = Path(args.input)
    target = Path(args.output)
    target.parent.mkdir(parents=True, exist_ok=True)

    written = 0

    with source.open("r", encoding=detect_encoding(source)) as reader, \
            target.open("w", encoding="utf-8", newline="\n") as writer:
        for line in reader:
            if not line.strip():
                continue

            json.loads(line)  # stop early if a line is not valid JSON
            writer.write(line.strip() + "\n")
            written += 1

            if written >= args.count:
                break

    print(f"Wrote {written} issues to {target}")
    print(f"Encoding of the input: {detect_encoding(source)}")


if __name__ == "__main__":
    main()
