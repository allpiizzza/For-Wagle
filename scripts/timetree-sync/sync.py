"""타임트리 → Supabase(club.schedules) 동기화.

사용법:
    python sync.py <ICS 폴더>            # 폴더 안의 <캘린더코드>.ics 를 모두 반영
    python sync.py <ICS 폴더> --dry-run  # DB에 쓰지 않고 개수만 출력

환경 변수:
    SUPABASE_DB_URL      timetree_sync 계정의 Session pooler 주소 (--dry-run이면 불필요)

일정을 반영한 뒤 일요일 밤 8~10시 일정을 온라인 프로그램 회차로도 반영합니다 (online_programs.py).
    MIN_KEEP_RATIO       이번에 받은 일정 수가 DB의 살아 있는 일정 수 × 이 비율보다 적으면
                         삭제 처리를 건너뜀 (기본 0.5)
    WINDOW_DAYS          반복 일정을 오늘 기준 앞뒤로 며칠씩 펼칠지 (기본 400)

레포가 공개라서 GitHub Actions 로그도 공개입니다.
일정 제목·장소 같은 내용은 절대 출력하지 않고 개수만 출력합니다.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
from dataclasses import dataclass, field
from datetime import date, datetime, time, timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo

from dateutil.rrule import rrulestr
from icalendar import Calendar, vRecur

sys.path.insert(0, str(Path(__file__).resolve().parent))  # python -I 로 돌려도 옆 파일을 찾게
import online_programs  # noqa: E402

KST = ZoneInfo("Asia/Seoul")
UTC = timezone.utc
CODE_RE = re.compile(r"^[A-Za-z0-9_-]+$")
RECURRENCE_PROPS = ("RRULE", "EXDATE", "RDATE")
MAX_OCCURRENCES_PER_EVENT = 1000


# ---------------------------------------------------------------------------
# 파싱
# ---------------------------------------------------------------------------
@dataclass
class Schedule:
    timetree_uid: str
    calendar_code: str
    title: str
    all_day: bool
    start_at: datetime | None
    end_at: datetime | None
    start_date: date | None
    end_date: date | None
    timezone: str
    location: str | None
    description: str | None
    labels: list[str]
    recurrence: list[str]
    related_uid: str | None
    source_updated_at: datetime | None
    raw_hash: str = ""
    occurrences: list[tuple] = field(default_factory=list)  # (start_at, end_at, all_day, occurs_on)

    def hash_payload(self) -> dict:
        return {
            "title": self.title,
            "all_day": self.all_day,
            "start_at": _iso(self.start_at),
            "end_at": _iso(self.end_at),
            "start_date": _iso(self.start_date),
            "end_date": _iso(self.end_date),
            "timezone": self.timezone,
            "location": self.location,
            "description": self.description,
            "labels": self.labels,
            "recurrence": self.recurrence,
            "related_uid": self.related_uid,
        }


def _iso(v):
    return v.isoformat() if v is not None else None


def _text(v) -> str | None:
    if v is None:
        return None
    s = str(v).strip()
    return s or None


def _tz_name(dt: datetime) -> str:
    key = getattr(dt.tzinfo, "key", None)
    if key:
        return key
    if dt.utcoffset() == timedelta(0):
        return "UTC"
    return "Asia/Seoul"


def _as_aware(dt: datetime) -> datetime:
    # TZID 없는 시각은 타임트리 기본값인 한국 시간으로 봅니다.
    return dt if dt.tzinfo is not None else dt.replace(tzinfo=KST)


def _labels(comp) -> list[str]:
    cat = comp.get("CATEGORIES")
    if cat is None:
        return []
    items = cat if isinstance(cat, list) else [cat]
    out: list[str] = []
    for c in items:
        out.extend(s for s in (str(x).strip() for x in c.cats) if s)
    return out


def _recurrence_lines(comp) -> list[str]:
    """RRULE / EXDATE / RDATE 줄을 ICS 원문 그대로 (접힌 줄은 편 상태로)."""
    raw = comp.to_ical().decode("utf-8")
    unfolded = re.sub(r"\r?\n[ \t]", "", raw)
    lines = []
    for line in unfolded.splitlines():
        name = re.split(r"[;:]", line, maxsplit=1)[0].upper()
        if name in RECURRENCE_PROPS:
            lines.append(line.strip())
    return lines


def _date_list(comp, name: str) -> list:
    prop = comp.get(name)
    if prop is None:
        return []
    props = prop if isinstance(prop, list) else [prop]
    out = []
    for p in props:
        for d in p.dts:
            out.append(d.dt)
    return out


def parse_ics(path: Path, calendar_code: str) -> list[Schedule]:
    cal = Calendar.from_ical(path.read_bytes())
    schedules: dict[str, Schedule] = {}
    for comp in cal.walk("VEVENT"):
        uid = _text(comp.get("UID"))
        dtstart = comp.get("DTSTART")
        if not uid or dtstart is None:
            continue
        start = dtstart.dt
        dtend = comp.get("DTEND")
        end = dtend.dt if dtend is not None else None

        if isinstance(start, datetime):
            start = _as_aware(start)
            end = _as_aware(end) if isinstance(end, datetime) else start
            if end < start:
                end = start
            s = Schedule(
                timetree_uid=uid, calendar_code=calendar_code,
                title=_text(comp.get("SUMMARY")) or "(제목 없음)",
                all_day=False,
                start_at=start.astimezone(UTC), end_at=end.astimezone(UTC),
                start_date=None, end_date=None,
                timezone=_tz_name(start),
                location=None, description=None, labels=[], recurrence=[],
                related_uid=None, source_updated_at=None,
            )
            local_start = start
        else:
            end_d = end if isinstance(end, date) and not isinstance(end, datetime) else None
            if end_d is None or end_d <= start:
                end_d = start + timedelta(days=1)
            s = Schedule(
                timetree_uid=uid, calendar_code=calendar_code,
                title=_text(comp.get("SUMMARY")) or "(제목 없음)",
                all_day=True,
                start_at=None, end_at=None, start_date=start, end_date=end_d,
                timezone="Asia/Seoul",
                location=None, description=None, labels=[], recurrence=[],
                related_uid=None, source_updated_at=None,
            )
            local_start = start

        s.location = _text(comp.get("LOCATION"))
        s.description = _text(comp.get("DESCRIPTION"))
        s.labels = _labels(comp)
        s.recurrence = _recurrence_lines(comp)
        s.related_uid = _text(comp.get("RELATED-TO"))
        lm = comp.get("LAST-MODIFIED")
        if lm is not None and isinstance(lm.dt, datetime):
            s.source_updated_at = _as_aware(lm.dt).astimezone(UTC)
        s.raw_hash = hashlib.sha256(
            json.dumps(s.hash_payload(), sort_keys=True, ensure_ascii=False).encode("utf-8")
        ).hexdigest()
        s.occurrences = expand(comp, s, local_start)
        schedules[uid] = s  # 같은 UID가 두 번 나오면 뒤의 것으로
    return list(schedules.values())


# ---------------------------------------------------------------------------
# 반복 일정 펼치기
# ---------------------------------------------------------------------------
def _window_days() -> int:
    return int(os.environ.get("WINDOW_DAYS", "400"))


def _occurrence(s: Schedule, start_local) -> tuple:
    """펼친 시작값 하나 → (start_at, end_at, all_day, occurs_on)."""
    if s.all_day:
        d = start_local.date() if isinstance(start_local, datetime) else start_local
        span = s.end_date - s.start_date
        st = datetime.combine(d, time(0), KST)
        return (st.astimezone(UTC), (st + span).astimezone(UTC), True, d)
    span = s.end_at - s.start_at
    st = start_local.astimezone(UTC)
    return (st, st + span, False, st.astimezone(KST).date())


def expand(comp, s: Schedule, local_start) -> list[tuple]:
    rrule_prop = comp.get("RRULE")
    rdates = _date_list(comp, "RDATE")
    if rrule_prop is None and not rdates:
        return [_occurrence(s, local_start)]

    today = datetime.now(KST).date()
    lo_d = today - timedelta(days=_window_days())
    hi_d = today + timedelta(days=_window_days())

    starts: list = []
    if s.all_day:
        dtstart = datetime.combine(local_start, time(0))  # naive
        lo, hi = datetime.combine(lo_d, time(0)), datetime.combine(hi_d, time(0))
    else:
        dtstart = local_start  # 일정 시간대 기준 aware → 벽시계 시각 유지
        lo, hi = (datetime.combine(lo_d, time(0), KST), datetime.combine(hi_d, time(0), KST))

    rules = rrule_prop if isinstance(rrule_prop, list) else ([rrule_prop] if rrule_prop else [])
    for rp in rules:
        rule = vRecur.from_ical(rp.to_ical().decode("utf-8"))
        until = rule.get("UNTIL")
        if until:
            u = until[0]
            if s.all_day:
                if isinstance(u, datetime):
                    u = (u.astimezone(KST).replace(tzinfo=None) if u.tzinfo else u)
                else:
                    u = datetime.combine(u, time(23, 59, 59))
            else:
                if isinstance(u, datetime):
                    u = _as_aware(u).astimezone(UTC)
                else:
                    u = datetime.combine(u, time(23, 59, 59), dtstart.tzinfo).astimezone(UTC)
            rule["UNTIL"] = [u]
        r = rrulestr(rule.to_ical().decode("utf-8"), dtstart=dtstart)
        for i, occ in enumerate(r.xafter(lo, inc=True)):
            if occ > hi or i >= MAX_OCCURRENCES_PER_EVENT:
                break
            starts.append(occ)
        # DTSTART 자체는 규칙과 안 맞아도 첫 회차로 칩니다 (RFC 5545)
        if lo <= dtstart <= hi:
            starts.append(dtstart)

    for rd in rdates:
        if s.all_day:
            d = rd.date() if isinstance(rd, datetime) else rd
            starts.append(datetime.combine(d, time(0)))
        elif isinstance(rd, datetime):
            starts.append(_as_aware(rd).astimezone(dtstart.tzinfo))
        else:
            starts.append(datetime.combine(rd, dtstart.timetz()))

    if s.all_day:
        ex = {(e.date() if isinstance(e, datetime) else e) for e in _date_list(comp, "EXDATE")}
        keep = {st.date() for st in starts if st.date() not in ex}
        return sorted(_occurrence(s, d) for d in keep)

    ex = set()
    for e in _date_list(comp, "EXDATE"):
        if isinstance(e, datetime):
            ex.add(_as_aware(e).astimezone(UTC))
        else:  # 날짜만 있는 EXDATE → 그날의 같은 시각
            ex.add(datetime.combine(e, dtstart.timetz()).astimezone(UTC))
    keep = {st.astimezone(UTC) for st in starts} - ex
    return sorted(_occurrence(s, st) for st in keep)


# ---------------------------------------------------------------------------
# DB 반영
# ---------------------------------------------------------------------------
SCHEDULE_COLS = (
    "timetree_uid", "calendar_code", "title", "all_day", "start_at", "end_at",
    "start_date", "end_date", "timezone", "location", "description", "labels",
    "recurrence", "related_uid", "source_updated_at", "raw_hash",
)

UPSERT_SQL = f"""
insert into club.schedules ({", ".join(SCHEDULE_COLS)})
values ({", ".join(f"%({c})s" for c in SCHEDULE_COLS)})
on conflict (timetree_uid) do update set
    {", ".join(f"{c} = excluded.{c}" for c in SCHEDULE_COLS if c != "timetree_uid")},
    updated_at   = now(),
    last_seen_at = now(),
    deleted_at   = null
"""


@dataclass
class Result:
    calendar_code: str
    fetched: int = 0
    inserted: int = 0
    updated: int = 0
    unchanged: int = 0
    deleted: int = 0
    restored: int = 0
    occ_added: int = 0
    occ_changed: int = 0
    occ_removed: int = 0
    skipped_delete: bool = False


def sync_calendar(cur, code: str, schedules: list[Schedule], min_keep_ratio: float) -> Result:
    res = Result(code, fetched=len(schedules))

    cur.execute(
        "select timetree_uid, raw_hash, deleted_at is not null from club.schedules where calendar_code = %s",
        (code,),
    )
    existing = {uid: (h, deleted) for uid, h, deleted in cur.fetchall()}
    active_before = sum(1 for _, deleted in existing.values() if not deleted)

    # 1) 일정 upsert (바뀐 것만)
    to_write = []
    for s in schedules:
        prev = existing.get(s.timetree_uid)
        if prev is None:
            res.inserted += 1
        elif prev[1]:
            res.restored += 1
        elif prev[0] != s.raw_hash:
            res.updated += 1
        else:
            res.unchanged += 1
            continue
        to_write.append({c: getattr(s, c) for c in SCHEDULE_COLS})
    if to_write:
        cur.executemany(UPSERT_SQL, to_write)
    uids = [s.timetree_uid for s in schedules]
    cur.execute(
        "update club.schedules set last_seen_at = now() where timetree_uid = any(%s)", (uids,)
    )

    # 2) 날짜 목록 맞추기 (바뀐 것만 고쳐서 occurrence_id가 유지되게)
    cur.execute(
        "select timetree_uid, start_at, end_at, all_day, occurs_on"
        "  from club.schedule_occurrences where timetree_uid = any(%s)",
        (uids,),
    )
    have = {(u, st): (en, ad, on) for u, st, en, ad, on in cur.fetchall()}
    want = {}
    for s in schedules:
        for st, en, ad, on in s.occurrences:
            want[(s.timetree_uid, st)] = (en, ad, on)

    removed = [k for k in have if k not in want]
    added = [(k, v) for k, v in want.items() if k not in have]
    changed = [(k, v) for k, v in want.items() if k in have and have[k] != v]
    if removed:
        cur.executemany(
            "delete from club.schedule_occurrences where timetree_uid = %s and start_at = %s",
            removed,
        )
    if added:
        cur.executemany(
            "insert into club.schedule_occurrences (timetree_uid, start_at, end_at, all_day, occurs_on)"
            " values (%s, %s, %s, %s, %s)",
            [(u, st, en, ad, on) for (u, st), (en, ad, on) in added],
        )
    if changed:
        cur.executemany(
            "update club.schedule_occurrences set end_at = %s, all_day = %s, occurs_on = %s"
            " where timetree_uid = %s and start_at = %s",
            [(en, ad, on, u, st) for (u, st), (en, ad, on) in changed],
        )
    res.occ_added, res.occ_changed, res.occ_removed = len(added), len(changed), len(removed)

    # 3) 타임트리에서 사라진 일정 → deleted_at 표시 (갑자기 많이 줄면 건너뜀)
    gone = [u for u, (_, deleted) in existing.items() if not deleted and u not in set(uids)]
    if gone:
        if active_before and len(schedules) < active_before * min_keep_ratio:
            res.skipped_delete = True
        else:
            cur.execute(
                "update club.schedules set deleted_at = now(), updated_at = now()"
                " where timetree_uid = any(%s)",
                (gone,),
            )
            cur.execute(
                "delete from club.schedule_occurrences where timetree_uid = any(%s)", (gone,)
            )
            res.deleted = len(gone)
    return res


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("ics_dir", type=Path)
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args(argv)

    files = sorted(args.ics_dir.glob("*.ics"))
    if not files:
        print("ICS 파일이 없습니다. 내보내기 단계가 실패했는지 확인하세요.", file=sys.stderr)
        return 1

    parsed: dict[str, list[Schedule]] = {}
    for f in files:
        code = f.stem
        if not CODE_RE.match(code):
            print("캘린더 코드 형식이 잘못된 파일을 건너뜁니다.", file=sys.stderr)
            continue
        parsed[code] = parse_ics(f, code)

    failed = False
    empty = [c for c, s in parsed.items() if not s]
    for _ in empty:
        # 로그인 실패·스펙 변경으로 0건이 오면 기존 데이터를 지키려고 그 캘린더는 아예 건드리지 않음
        print("일정 0건인 캘린더가 있어 그 캘린더는 건너뜁니다.", file=sys.stderr)
        failed = True
    work = {c: s for c, s in parsed.items() if s}

    if args.dry_run:
        for i, (c, s) in enumerate(work.items(), 1):
            occ = sum(len(x.occurrences) for x in s)
            rec = sum(1 for x in s if x.recurrence)
            print(f"[캘린더 {i}] 일정 {len(s)}건 (반복 {rec}건), 날짜 {occ}건")
        return 1 if failed else 0

    import psycopg  # dry-run에서는 필요 없음

    ratio = float(os.environ.get("MIN_KEEP_RATIO", "0.5"))
    results = []
    with psycopg.connect(os.environ["SUPABASE_DB_URL"], prepare_threshold=None) as conn:
        with conn.cursor() as cur:
            cur.execute("set local statement_timeout = '120s'")
            for code, schedules in work.items():
                results.append(sync_calendar(cur, code, schedules, ratio))
        conn.commit()

        # 일요일 밤 8~10시 일정 → 온라인 프로그램 회차 · 출첵 항목 (일정 반영과 따로 커밋)
        online = None
        try:
            with conn.cursor() as cur:
                cur.execute("set local statement_timeout = '120s'")
                online, online_skipped = online_programs.sync(cur, ratio)
            conn.commit()
        except Exception as e:  # noqa: BLE001 - 일정 반영은 이미 끝났으니 실패로만 표시
            conn.rollback()
            print(f"온라인 프로그램 반영 실패: {type(e).__name__}", file=sys.stderr)
            failed = True

    for i, r in enumerate(results, 1):
        print(
            f"[캘린더 {i}] 받음 {r.fetched} · 새로 {r.inserted} · 바뀜 {r.updated} · 그대로 {r.unchanged}"
            f" · 되살림 {r.restored} · 삭제 {r.deleted}"
            f" | 날짜 +{r.occ_added} ~{r.occ_changed} -{r.occ_removed}"
        )
        if r.skipped_delete:
            print(
                "받은 일정이 평소보다 너무 적어서 삭제 처리는 건너뛰었습니다. 타임트리를 확인해 주세요.",
                file=sys.stderr,
            )
            failed = True
    if online is not None:
        print("[온라인 프로그램] " + " · ".join(f"{k} {v}" for k, v in online.items()))
        if online_skipped:
            print("일요일 밤 일정이 평소보다 너무 적어서 회차 삭제는 건너뛰었습니다.", file=sys.stderr)
            failed = True
        if online.get("출첵 항목 이름 겹침"):
            print("같은 달에 이름이 같은 출첵 항목이 있어 못 넣은 회차가 있습니다.", file=sys.stderr)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
