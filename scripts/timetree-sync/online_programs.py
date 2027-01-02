"""타임트리 일요일 밤 일정 → 2027년부터의 온라인 프로그램 회차 (club.programs / program_sessions / attendance_items).

규칙 (2027-01-02 JJ): 일요일 밤 8~10시(한국 시간)에 시작하는 일정은 모두 온라인 프로그램.

- 일정 제목 = 책 제목(회차 제목), 메모 첫 줄 = 프로그램 이름 (메모가 비면 첫 라벨).
- 메모에 "총대: 닉네임" 줄이 있으면 그 회차의 총대로 넣습니다 (없으면 DB 값 그대로).
- 회차는 program_sessions.timetree_uid 로 일정과 묶입니다. 묶인 뒤로는
  · 타임트리에서 제목을 바꾸면 회차 제목 · 출첵 항목 이름도 바뀌고 (처음 묶을 때는 DB 제목을 그대로 둠)
  · 날짜를 옮기면 회차 날짜 · 출첵 항목의 달도 바뀌고
  · 일정을 지우거나 일요일 밤 바깥으로 옮기면 회차와 출첵 항목을 지웁니다.
    단, 이미 출첵 기록이 있는 회차는 지우지 않고 그대로 둡니다 (로그에 개수만).
- 프로그램은 새 회차를 만들 때만 고릅니다: 같은 프로그램 이름(메모 첫 줄)으로 이미 묶인 회차의 프로그램
  → 이름이 같은 프로그램 → 없으면 새 프로그램. 묶인 회차를 다른 프로그램으로 옮기는 건 DB에서 직접.
- DB에 손으로 넣은 회차 중 아직 안 묶인 것은 같은 날짜 · 비슷한 제목인 일정과 처음 한 번 묶습니다.

plan() 은 DB 없이 돌아가는 순수 함수 (test_online_programs.py 가 확인), apply() 가 DB에 씁니다.
로그(공개)에는 개수만 찍습니다.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from datetime import date, datetime, time
from difflib import SequenceMatcher
from zoneinfo import ZoneInfo

KST = ZoneInfo("Asia/Seoul")
FROM_DATE = date(2027, 1, 1)  # 2026년은 노션 출첵이라 건드리지 않음
WINDOW_START, WINDOW_END = time(20, 0), time(22, 0)  # 20:00 이상 22:00 미만에 시작
MIN_KEEP_RATIO = 0.5
HOST_RE = re.compile(r"^\s*(?:총대|진행자?|호스트)\s*[:：]\s*(\S.*?)\s*$")


# ---------------------------------------------------------------------------
# 입력 / 결과 모양
# ---------------------------------------------------------------------------
@dataclass
class Occ:  # 일요일 밤 일정의 한 날짜
    uid: str
    on: date
    title: str
    description: str | None
    labels: list[str]

    @property
    def program_key(self) -> str:
        return program_key(self.description, self.labels, self.title)

    @property
    def host(self) -> str | None:
        return parse_host(self.description)


@dataclass
class Session:
    session_id: int
    program_id: int
    held_on: date
    title: str
    timetree_uid: str | None
    timetree_title: str | None
    host_name: str | None
    records: int = 0          # 출첵 기록 수
    item_id: int | None = None
    item_month: int | None = None
    item_name: str | None = None


@dataclass
class Program:
    program_id: int
    year: int
    name: str
    sort_order: int


@dataclass
class Plan:
    link: list[tuple[int, Occ]] = field(default_factory=list)            # (session_id, occ) 처음 묶기
    update: list[tuple[int, dict]] = field(default_factory=list)         # (session_id, 바꿀 칸)
    new_programs: list[tuple[str, int, str]] = field(default_factory=list)  # (임시키, year, name)
    create: list[tuple[object, Occ]] = field(default_factory=list)      # (program_id 또는 임시키, occ)
    add_items: list[int] = field(default_factory=list)                   # 출첵 항목이 없는 회차
    delete: list[int] = field(default_factory=list)                      # session_id
    kept_with_records: list[int] = field(default_factory=list)
    skipped_delete: bool = False

    def counts(self) -> dict:
        return {
            "묶음": len(self.link), "고침": len(self.update), "새 프로그램": len(self.new_programs),
            "새 회차": len(self.create), "출첵 항목 추가": len(self.add_items), "지움": len(self.delete),
            "기록 있어 남김": len(self.kept_with_records),
        }


# ---------------------------------------------------------------------------
# 규칙
# ---------------------------------------------------------------------------
def in_window(start_at: datetime) -> bool:
    local = start_at.astimezone(KST)
    return local.isoweekday() == 7 and WINDOW_START <= local.time() < WINDOW_END


def parse_host(description: str | None) -> str | None:
    for line in (description or "").splitlines():
        m = HOST_RE.match(line)
        if m:
            return m.group(1)
    return None


def program_key(description: str | None, labels: list[str], title: str) -> str:
    for line in (description or "").splitlines():
        line = line.strip()
        if line and not HOST_RE.match(line):
            return line
    for lb in labels or []:
        if lb.strip():
            return lb.strip()
    return title.strip()


def norm(s: str | None) -> str:
    return re.sub(r"[\s:：·,.!?~'\"()\[\]/\-_&]+", "", (s or "").lower())


def title_score(a: str, b: str) -> float:
    na, nb = norm(a), norm(b)
    if not na or not nb:
        return 0.0
    if na == nb:
        return 1.0
    if na in nb or nb in na:
        return 0.9
    return SequenceMatcher(None, na, nb).ratio()


# ---------------------------------------------------------------------------
# 계획
# ---------------------------------------------------------------------------
def plan(occs: list[Occ], sessions: list[Session], programs: list[Program],
         min_keep_ratio: float = MIN_KEEP_RATIO) -> Plan:
    p = Plan()
    occs = sorted(occs, key=lambda o: (o.on, o.uid))
    by_id = {s.session_id: s for s in sessions}
    linked = [s for s in sessions if s.timetree_uid]
    unlinked = [s for s in sessions if not s.timetree_uid and s.held_on >= FROM_DATE]

    # 1) 이미 묶인 회차 ↔ 일정: (uid, 날짜)가 같으면 그대로, uid가 한 날짜뿐이면 날짜를 옮긴 것
    matched: dict[int, Occ] = {}
    free_occs: list[Occ] = []
    by_uid: dict[str, list[Session]] = {}
    for s in linked:
        by_uid.setdefault(s.timetree_uid, []).append(s)
    occ_by_uid: dict[str, list[Occ]] = {}
    for o in occs:
        occ_by_uid.setdefault(o.uid, []).append(o)
    for uid, os_ in occ_by_uid.items():
        ss = by_uid.get(uid, [])
        rest_s = [s for s in ss if not any(o.on == s.held_on for o in os_)]
        for o in os_:
            hit = next((s for s in ss if s.held_on == o.on), None)
            if hit is None and len(os_) == 1 and len(rest_s) == 1:
                hit = rest_s[0]
            if hit is not None and hit.session_id not in matched:
                matched[hit.session_id] = o
            else:
                free_occs.append(o)

    # 2) 아직 안 묶인 회차를 같은 날짜 · 비슷한 제목의 일정과 묶기
    still_free: list[Occ] = []
    day_pool: dict[date, list[Session]] = {}
    for s in unlinked:
        day_pool.setdefault(s.held_on, []).append(s)
    for day in sorted({o.on for o in free_occs}):
        day_occs = [o for o in free_occs if o.on == day]
        pool = list(day_pool.get(day, []))
        pairs = sorted(((title_score(o.title, s.title), i, j) for i, o in enumerate(day_occs)
                        for j, s in enumerate(pool)), reverse=True)
        pick: dict[int, int] = {}
        for score, i, j in pairs:
            if score >= 0.5 and i not in pick and j not in pick.values():
                pick[i] = j
        left_o = [i for i in range(len(day_occs)) if i not in pick]
        left_s = [j for j in range(len(pool)) if j not in pick.values()]
        # 남은 게 그날 1:1 이면 제목이 달라도 같은 모임으로 봄
        if len(left_o) == 1 and len(left_s) == 1:
            pick[left_o[0]] = left_s[0]
        for i, j in pick.items():
            s = pool[j]
            p.link.append((s.session_id, day_occs[i]))
            matched[s.session_id] = day_occs[i]
        still_free.extend(day_occs[i] for i in range(len(day_occs)) if i not in pick)

    # 3) 묶인 회차 고치기
    for sid, o in matched.items():
        s = by_id[sid]
        first_link = not s.timetree_uid
        ch: dict = {}
        if first_link:
            ch["timetree_uid"] = o.uid
            ch["timetree_title"] = o.title
        elif (s.timetree_title or "") != o.title:
            ch["timetree_title"] = o.title
            if s.title != o.title:
                ch["title"] = o.title
        if s.held_on != o.on:
            ch["held_on"] = o.on
        host = o.host
        if host and host != (s.host_name or ""):
            ch["host_name"] = host
        if ch:
            p.update.append((sid, ch))
        if s.item_id is None:
            p.add_items.append(sid)

    # 4) 새 회차: 프로그램 고르기
    key_program: dict[tuple[int, str], int] = {}
    for sid, o in matched.items():
        key_program.setdefault((o.on.year, o.program_key), by_id[sid].program_id)
    name_program = {(pr.year, norm(pr.name)): pr.program_id for pr in programs}
    new_keys: dict[tuple[int, str], str] = {}
    for o in still_free:
        k = (o.on.year, o.program_key)
        pid = key_program.get(k) or name_program.get((o.on.year, norm(o.program_key)))
        if pid is None:
            if k not in new_keys:
                tmp = f"new:{len(new_keys) + 1}"
                new_keys[k] = tmp
                p.new_programs.append((tmp, o.on.year, o.program_key))
            pid = new_keys[k]
        p.create.append((pid, o))

    # 5) 일정이 없어진 묶인 회차 지우기 (기록 있으면 남김, 갑자기 많이 줄면 건너뜀)
    gone = [s for s in linked if s.session_id not in matched and s.held_on >= FROM_DATE]
    if gone:
        if linked and len(occs) < len(linked) * min_keep_ratio:
            p.skipped_delete = True
        else:
            for s in gone:
                (p.kept_with_records if s.records else p.delete).append(s.session_id)
    return p


# ---------------------------------------------------------------------------
# DB
# ---------------------------------------------------------------------------
def load(cur) -> tuple[list[Occ], list[Session], list[Program], dict[str, int]]:
    cur.execute(
        "select o.timetree_uid, o.start_at, s.title, s.description, s.labels"
        "  from club.schedule_occurrences o join club.schedules s using (timetree_uid)"
        " where s.deleted_at is null and not o.all_day and o.occurs_on >= %s",
        (FROM_DATE,),
    )
    occs = []
    for uid, start_at, title, desc, labels in cur.fetchall():
        if in_window(start_at):
            occs.append(Occ(uid, start_at.astimezone(KST).date(), title, desc, list(labels or [])))

    cur.execute(
        "select s.session_id, s.program_id, s.held_on, s.title, s.timetree_uid, s.timetree_title, s.host_name,"
        "       (select count(*) from club.attendance_records r join club.attendance_items i using (item_id)"
        "         where i.session_id = s.session_id),"
        "       i.item_id, i.month, i.name"
        "  from club.program_sessions s"
        "  join club.programs p using (program_id)"
        "  left join lateral (select item_id, month, name from club.attendance_items i"
        "                      where i.session_id = s.session_id order by item_id limit 1) i on true"
        " where p.year >= %s",
        (FROM_DATE.year,),
    )
    sessions = [Session(*row) for row in cur.fetchall()]
    cur.execute("select program_id, year, name, sort_order from club.programs where year >= %s",
                (FROM_DATE.year,))
    programs = [Program(*row) for row in cur.fetchall()]
    cur.execute("select member_id, name, nickname from club.members")
    members: dict[str, int] = {}
    for mid, name, nick in cur.fetchall():
        for n in (nick, name):
            if n and n.strip():
                members.setdefault(n.strip(), mid)
    return occs, sessions, programs, members


def _renumber(cur, months: set[tuple[int, int]]):
    for year, month in sorted(months):
        cur.execute(
            "update club.attendance_items i set sort_order = x.rn"
            "  from (select i2.item_id, row_number() over (order by s.held_on, p.sort_order, s.session_id) rn"
            "          from club.attendance_items i2"
            "          join club.program_sessions s on s.session_id = i2.session_id"
            "          join club.programs p on p.program_id = s.program_id"
            "         where i2.year = %s and i2.month = %s and i2.category = 'online') x"
            " where x.item_id = i.item_id and i.sort_order is distinct from x.rn",
            (year, month),
        )


def _add_item(cur, session_id: int) -> bool:
    cur.execute(
        "insert into club.attendance_items (year, month, category, name, session_id, sort_order, rule_code)"
        " select extract(year from s.held_on)::smallint, extract(month from s.held_on)::smallint,"
        "        'online', s.title, s.session_id, 0, 'online'"
        "   from club.program_sessions s where s.session_id = %s"
        " on conflict do nothing",
        (session_id,),
    )
    return cur.rowcount == 1


def apply(cur, p: Plan, sessions: list[Session], members: dict[str, int]) -> dict:
    by_id = {s.session_id: s for s in sessions}
    months: set[tuple[int, int]] = set()
    item_clash = 0

    for sid, ch in p.update:
        s = by_id[sid]
        cols = dict(ch)
        if "host_name" in cols:
            cols["host_member_id"] = members.get(cols["host_name"])
        sets = ", ".join(f"{c} = %({c})s" for c in cols)
        cur.execute(f"update club.program_sessions set {sets} where session_id = %(sid)s", {**cols, "sid": sid})
        if s.item_id is not None and ("title" in ch or "held_on" in ch):
            new_on = ch.get("held_on", s.held_on)
            cur.execute(
                "update club.attendance_items set name = %s, year = %s, month = %s where item_id = %s",
                (ch.get("title", s.title), new_on.year, new_on.month, s.item_id),
            )
            months.add((s.held_on.year, s.held_on.month))
            months.add((new_on.year, new_on.month))

    for sid in p.add_items:
        if _add_item(cur, sid):
            on = p_held_on(p, by_id[sid])
            months.add((on.year, on.month))
        else:
            item_clash += 1

    real_pid: dict[str, int] = {}
    for tmp, year, name in p.new_programs:
        cur.execute(
            "insert into club.programs (year, name, sort_order)"
            " select %s, %s, coalesce(max(sort_order), 0) + 1 from club.programs where year = %s"
            " returning program_id",
            (year, name, year),
        )
        real_pid[tmp] = cur.fetchone()[0]

    for pid, o in p.create:
        pid = real_pid.get(pid, pid)
        host = o.host
        cur.execute(
            "insert into club.program_sessions"
            "   (program_id, held_on, title, timetree_uid, timetree_title, host_name, host_member_id)"
            " values (%s, %s, %s, %s, %s, %s, %s)"
            " on conflict do nothing returning session_id",
            (pid, o.on, o.title, o.uid, o.title, host, members.get(host) if host else None),
        )
        row = cur.fetchone()
        if row is None:
            item_clash += 1
            continue
        if _add_item(cur, row[0]):
            months.add((o.on.year, o.on.month))
        else:
            item_clash += 1

    if p.delete:
        cur.execute(
            "select distinct extract(year from held_on)::int, extract(month from held_on)::int, program_id"
            "  from club.program_sessions where session_id = any(%s)",
            (p.delete,),
        )
        rows = cur.fetchall()
        # 기록이 없는 것만 지움 (apply 직전에 기록이 생겼을 때를 대비해 한 번 더 확인)
        cur.execute(
            "delete from club.program_sessions s where s.session_id = any(%s)"
            "   and not exists (select 1 from club.attendance_records r join club.attendance_items i using (item_id)"
            "                    where i.session_id = s.session_id)",
            (p.delete,),
        )
        months.update((y, m) for y, m, _ in rows)
        # 회차가 하나도 안 남은 프로그램도 지움 (공지에 빈 책장이 안 뜨게)
        cur.execute(
            "delete from club.programs p where p.program_id = any(%s)"
            "   and not exists (select 1 from club.program_sessions s where s.program_id = p.program_id)",
            (list({pid for _, _, pid in rows}),),
        )

    _renumber(cur, months)
    out = p.counts()
    out["출첵 항목 이름 겹침"] = item_clash
    return out


def p_held_on(p: Plan, s: Session) -> date:
    for sid, ch in p.update:
        if sid == s.session_id and "held_on" in ch:
            return ch["held_on"]
    return s.held_on


def sync(cur, min_keep_ratio: float = MIN_KEEP_RATIO) -> tuple[dict, bool]:
    occs, sessions, programs, members = load(cur)
    p = plan(occs, sessions, programs, min_keep_ratio)
    return apply(cur, p, sessions, members), p.skipped_delete
