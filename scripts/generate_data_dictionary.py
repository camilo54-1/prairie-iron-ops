#!/usr/bin/env python3
"""Generate the schema part of docs/DATA_DICTIONARY.md from the local database.

The descriptions come from COMMENT ON in the migrations. Only the text between
the BEGIN/END GENERATED markers is replaced; everything else in the file (such
as the Business definitions) is written by hand and kept as is.

Usage (the local Supabase stack must be running, e.g. `npx supabase start`):
    python3 scripts/generate_data_dictionary.py           # rewrite the file
    python3 scripts/generate_data_dictionary.py --check   # exit 1 if out of date

It runs psql inside the local database container, so it needs Docker but no
passwords or connection strings. It only reads from the database.
"""

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOC = ROOT / "docs" / "DATA_DICTIONARY.md"
CONFIG = ROOT / "supabase" / "config.jsonc"

BEGIN = "<!-- BEGIN GENERATED: run `python3 scripts/generate_data_dictionary.py`; do not edit by hand -->"
END = "<!-- END GENERATED -->"

# Tables in reading order; any table not listed is added at the end alphabetically.
TABLE_ORDER = [
    "warehouses", "products", "inventory", "customers", "orders",
    "order_lines", "warranty_claims", "claim_events", "staff_profiles",
]

SCHEMA_QUERY = r"""
select json_build_object(
  'domains', (
    select coalesce(json_agg(json_build_object(
      'name', t.typname,
      'base', format_type(t.typbasetype, t.typtypmod),
      'comment', obj_description(t.oid, 'pg_type'),
      'checks', (select json_agg(pg_get_constraintdef(c.oid) order by c.conname)
                 from pg_constraint c where c.contypid = t.oid)
    ) order by t.typname), '[]'::json)
    from pg_type t
    where t.typnamespace = 'public'::regnamespace and t.typtype = 'd'
  ),
  'tables', (
    select coalesce(json_agg(json_build_object(
      'name', c.relname,
      'comment', obj_description(c.oid, 'pg_class'),
      'rls', c.relrowsecurity,
      'columns', (
        select json_agg(json_build_object(
          'name', a.attname,
          'type', format_type(a.atttypid, a.atttypmod),
          'not_null', a.attnotnull,
          'identity', a.attidentity <> '',
          'generated', a.attgenerated <> '',
          'default', pg_get_expr(d.adbin, d.adrelid),
          'comment', col_description(c.oid, a.attnum)
        ) order by a.attnum)
        from pg_attribute a
        left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
        where a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped
      ),
      'constraints', (
        select json_agg(json_build_object(
          'name', k.conname, 'type', k.contype, 'def', pg_get_constraintdef(k.oid)
        ) order by position(k.contype in 'pufc'), k.conname)
        from pg_constraint k
        where k.conrelid = c.oid and k.contype in ('p', 'u', 'f', 'c')
      ),
      'indexes', (
        select json_agg(json_build_object('name', i.relname, 'def', pg_get_indexdef(i.oid))
                        order by i.relname)
        from pg_index x
        join pg_class i on i.oid = x.indexrelid
        where x.indrelid = c.oid
      )
    )), '[]'::json)
    from pg_class c
    where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
  )
);
"""

CONSTRAINT_LABELS = {"p": "Primary key", "u": "Unique", "f": "Foreign key", "c": "Check"}


def container_name() -> str:
    match = re.search(r'"project_id"\s*:\s*"([^"]+)"', CONFIG.read_text())
    if not match:
        sys.exit("Could not find project_id in supabase/config.jsonc")
    return f"supabase_db_{match.group(1)}"


def read_schema() -> dict:
    cmd = ["docker", "exec", "-i", container_name(),
           "psql", "-U", "postgres", "-d", "postgres", "-X", "-q", "-t", "-A",
           "-v", "ON_ERROR_STOP=1", "-c", SCHEMA_QUERY]
    try:
        out = subprocess.run(cmd, check=True, capture_output=True, text=True).stdout
    except FileNotFoundError:
        sys.exit("Docker is not installed or not on PATH.")
    except subprocess.CalledProcessError as err:
        sys.exit("Could not query the local database. Is it running? (npx supabase start)\n"
                 + err.stderr.strip())
    return json.loads(out)


def cell(text) -> str:
    """Make a value safe for a Markdown table cell."""
    if text is None or text == "":
        return ""
    return str(text).replace("|", "\\|").replace("\n", " ")


def code(text) -> str:
    return f"`{cell(text)}`" if text else ""


def column_default(col: dict) -> str:
    if col["identity"]:
        return "automatic (identity)"
    if col["generated"]:
        return f"calculated: {code(col['default'])}"
    return code(col["default"])


def render(schema: dict) -> str:
    order = {name: i for i, name in enumerate(TABLE_ORDER)}
    tables = sorted(schema["tables"], key=lambda t: (order.get(t["name"], len(order)), t["name"]))

    lines = ["## Tables", ""]
    lines += [f"- [`{t['name']}`](#{t['name']})" for t in tables]
    lines.append("")

    for t in tables:
        lines += [f"### {t['name']}", "", t["comment"] or "_No description._", ""]
        lines += [f"Row level security: **{'on' if t['rls'] else 'OFF'}**", ""]
        lines += ["| Column | Type | Required | Default | Description |",
                  "|---|---|---|---|---|"]
        for c in t["columns"]:
            lines.append("| {} | {} | {} | {} | {} |".format(
                code(c["name"]), cell(c["type"]), "yes" if c["not_null"] else "no",
                column_default(c), cell(c["comment"])))
        lines.append("")

        if t["constraints"]:
            lines += ["**Keys and rules**", ""]
            for k in t["constraints"]:
                lines.append(f"- {CONSTRAINT_LABELS[k['type']]}: {code(k['def'])}")
            lines.append("")

        if t["indexes"]:
            lines += ["**Indexes**", ""]
            for i in t["indexes"]:
                definition = re.sub(r"^CREATE (UNIQUE )?INDEX \S+ ON public\.\S+ USING btree ",
                                    lambda m: "unique " if m.group(1) else "", i["def"])
                lines.append(f"- {code(i['name'])}: {code(definition)}")
            lines.append("")

    if schema["domains"]:
        lines += ["## Types", ""]
        for d in schema["domains"]:
            lines += [f"### {d['name']}", "", d["comment"] or "_No description._", "",
                      f"Based on {code(d['base'])}."]
            for check in d["checks"] or []:
                lines.append(f"Rule: {code(check)}")
            lines.append("")

    return "\n".join(lines).rstrip() + "\n"


def main() -> None:
    check_only = "--check" in sys.argv[1:]
    generated = f"{BEGIN}\n\n{render(read_schema())}\n{END}"

    if not DOC.exists():
        sys.exit(f"{DOC.relative_to(ROOT)} is missing. It needs the BEGIN/END GENERATED markers.")
    current = DOC.read_text()
    if BEGIN not in current or END not in current:
        sys.exit(f"{DOC.relative_to(ROOT)} is missing the BEGIN/END GENERATED markers.")

    start = current.index(BEGIN)
    end = current.index(END) + len(END)
    updated = current[:start] + generated + current[end:]

    if check_only:
        if updated != current:
            sys.exit(f"{DOC.relative_to(ROOT)} is out of date. "
                     "Run: python3 scripts/generate_data_dictionary.py")
        print(f"{DOC.relative_to(ROOT)} is up to date.")
        return

    DOC.write_text(updated)
    print(f"Updated {DOC.relative_to(ROOT)}.")


if __name__ == "__main__":
    main()
