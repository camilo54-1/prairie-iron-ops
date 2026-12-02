#!/usr/bin/env python3
"""Check that no secret ended up in the browser files of the Next.js build.

Everything under .next/static is sent to browsers. This script fails if any of
those files contains a sign of the Supabase secret key:

  - "sb_secret_"            the prefix of every Supabase secret key
  - "SUPABASE_SECRET_KEY"   the name of the variable that holds it
  - "service_role"          the database role the secret key acts as

If SUPABASE_SECRET_KEY happens to be set in your shell, its value is searched
for too. The value is never printed.

Usage (after a build):
    npm run build
    npm run check:secrets      # or: python3 scripts/check_bundle_secrets.py
"""

import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STATIC = ROOT / ".next" / "static"

PATTERNS = ["sb_secret_", "SUPABASE_SECRET_KEY", "service_role"]


def main() -> int:
    if not STATIC.is_dir():
        print("No build found at .next/static. Run `npm run build` first.", file=sys.stderr)
        return 2

    needles = {pattern: pattern for pattern in PATTERNS}
    secret_value = os.environ.get("SUPABASE_SECRET_KEY", "").strip()
    if len(secret_value) >= 8:
        needles["(the value of SUPABASE_SECRET_KEY)"] = secret_value

    problems = []
    checked = 0
    for path in sorted(STATIC.rglob("*")):
        if not path.is_file():
            continue
        checked += 1
        text = path.read_bytes().decode("utf-8", errors="ignore")
        for label, needle in needles.items():
            if needle in text:
                problems.append(f"{path.relative_to(ROOT)}: contains {label}")

    if problems:
        print("Possible secret in browser files:", file=sys.stderr)
        for problem in problems:
            print(f"  {problem}", file=sys.stderr)
        return 1

    print(f"OK: checked {checked} browser files, no secrets found.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
