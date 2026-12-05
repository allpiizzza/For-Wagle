#!/usr/bin/env python3
"""
erd.html 의 테이블 데이터(컬럼·타입·PK/FK·코멘트)를 실제 DB에서 읽어 다시 채운다.

사용법:
    python3 erd_build.py "postgresql://user:pass@host:5432/dbname"
    (Supabase: Project Settings → Database → Connection string)

psql 이 설치되어 있어야 한다. erd.html 의 // DATA-BEGIN ~ // DATA-END 구간만 교체한다.
"""
import json, pathlib, subprocess, sys

SQL = r"""
with cols as (
  select c.relname tbl, a.attnum, a.attname col,
         format_type(a.atttypid, a.atttypmod) typ,
         coalesce(col_description(c.oid, a.attnum), '') cmt,
         exists (select 1 from pg_index i where i.indrelid = c.oid and i.indisprimary
                 and a.attnum = any(i.indkey)) is_pk,
         exists (select 1 from pg_constraint k where k.conrelid = c.oid and k.contype = 'u'
                 and k.conkey = array[a.attnum]) is_uk,
         (select r.relname
            from pg_constraint k
            join pg_class r on r.oid = k.confrelid
           where k.conrelid = c.oid and k.contype = 'f' and a.attnum = any(k.conkey)
           order by array_length(k.conkey, 1)
           limit 1) fk
    from pg_class c
    join pg_attribute a on a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped
   where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
)
select json_object_agg(tbl, t) from (
  select cols.tbl,
         json_build_object(
           'comment', coalesce(obj_description((cols.tbl)::regclass, 'pg_class'), ''),
           'rows', json_agg(json_build_array(
              case when is_pk and fk is not null then 'PF' when is_pk then 'PK'
                   when fk is not null then 'FK' when is_uk then 'UK' else '' end,
              col, typ, cmt, fk) order by attnum)) t
    from cols group by cols.tbl
) x;
"""

TYPE_SHORT = {"boolean": "bool", "timestamp with time zone": "timestamptz", "integer": "int"}


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    out = subprocess.run(["psql", sys.argv[1], "-AtX", "-c", SQL],
                         check=True, capture_output=True, text=True).stdout.strip()
    data = json.loads(out)
    for t in data.values():
        for r in t["rows"]:
            r[2] = TYPE_SHORT.get(r[2], r[2])
            if r[1] == "event_id" and r[4]:   # 복합 FK에 포함돼도 논리적으로는 events 참조
                r[4] = "events"
    html = pathlib.Path(__file__).with_name("erd.html")
    s = html.read_text()
    a = s.index("// DATA-BEGIN") + len("// DATA-BEGIN")
    b = s.index("// DATA-END")
    s = s[:a] + "\nconst T = " + json.dumps(data, ensure_ascii=False, indent=1) + ";\n" + s[b:]
    html.write_text(s)
    print(f"erd.html 갱신: 테이블 {len(data)}개, 컬럼 {sum(len(t['rows']) for t in data.values())}개")


if __name__ == "__main__":
    main()
