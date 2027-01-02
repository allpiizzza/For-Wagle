"""DB 없이 일요일 밤 일정 → 온라인 프로그램 회차 계획만 확인:  python scripts/timetree-sync/test_online_programs.py"""
import sys
from datetime import date, datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from online_programs import Occ, Program, Session, in_window, parse_host, plan, program_key  # noqa: E402

UTC = timezone.utc

# 시간 규칙: 일요일 20:00 이상 22:00 미만 (한국 시간)
assert in_window(datetime(2027, 1, 3, 11, 0, tzinfo=UTC))       # 일 20:00
assert in_window(datetime(2027, 1, 3, 12, 59, tzinfo=UTC))      # 일 21:59
assert not in_window(datetime(2027, 1, 3, 13, 0, tzinfo=UTC))   # 일 22:00
assert not in_window(datetime(2027, 1, 3, 10, 59, tzinfo=UTC))  # 일 19:59
assert not in_window(datetime(2027, 1, 3, 1, 30, tzinfo=UTC))   # 일 오전 책밥
assert not in_window(datetime(2027, 1, 9, 11, 0, tzinfo=UTC))   # 토 20:00

# 메모 → 프로그램 이름 · 총대
assert program_key("자유돕서", ["기타/장기프로젝트"], "아저씨의꿈") == "자유돕서"
assert program_key(None, ["사빠죄"], "데미지") == "사빠죄"
assert program_key("총대: 최미노\n자유돕서", [], "x") == "자유돕서"
assert parse_host("자유돕서\n총대: 최미노") == "최미노"
assert parse_host("자유돕서\n진행 : 에스 ") == "에스"
assert parse_host("자유돕서") is None


def S(sid, pid, on, title, uid=None, tt=None, host=None, records=0, item=True):
    return Session(sid, pid, date.fromisoformat(on), title, uid, tt, host, records,
                   item_id=sid + 1000 if item else None, item_month=int(on[5:7]), item_name=title)


def O(uid, on, title, desc=None, label="시리즈"):
    return Occ(uid, date.fromisoformat(on), title, desc, [label])


programs = [Program(1, 2027, "그리스 고전", 1), Program(3, 2027, "대하잡숴", 3), Program(6, 2027, "사랑에빠진게죄는아니잖아", 6),
            Program(10, 2027, "이상한 사람들, 이상한 믿음들", 10), Program(15, 2027, "자유돕서", 15)]

# --- 처음 실행: 손으로 넣은 회차를 제목이 달라도 같은 날짜 일정과 묶음
sessions = [
    S(2, 1, "2027-02-14", "일리아스 (~24권)"), S(32, 6, "2027-02-14", "데미지"),
    S(3, 1, "2027-04-11", "오뒷세이아 (전반부 ~제12권)"), S(52, 10, "2027-04-11", "컬티시 : 광신의 언어학"),
    S(4, 1, "2027-05-16", "오뒷세이아 (후반부 ~제24권)"), S(14, 3, "2027-05-16", "지리산 5"),
    S(82, 15, "2027-01-24", "아저씨의 꿈", item=False),
    S(2026, 3, "2026-12-27", "작년 회차"),  # 2026은 안 건드림
]
occs = [
    O("a", "2027-02-14", "데미지", None, "사빠죄"), O("b", "2027-02-14", "일리아스 2/2", "고전을 면치 못하는 그리스 고전"),
    O("c", "2027-04-11", "컬티시:광신의 언어학", "이상한사람들"), O("d", "2027-04-11", "오뒷세이아 1/2", "고전을 면치 못하는 그리스 고전"),
    O("e", "2027-05-16", "지리산 5", "대하잡숴"), O("f", "2027-05-16", "오뒷세이아 2/2", "고전을 면치 못하는 그리스 고전"),
    O("g", "2027-01-24", "아저씨의꿈", "자유돕서\n총대: 최미노", "기타/장기프로젝트"),
    # 새로 생긴 일정: 기존 프로그램(메모가 같은 묶인 회차) / 이름이 같은 프로그램 / 새 프로그램
    O("h", "2027-06-20", "오디세이아 해설", "고전을 면치 못하는 그리스 고전"),
    O("i", "2027-02-07", "가난한 사람들", "자유돕서\n총대: 에스", "기타/장기프로젝트"),
    O("j", "2027-03-07", "새 책 1", "새로운 프로"), O("k", "2027-04-04", "새 책 2", "새로운 프로"),
]
p = plan(occs, sessions, programs)
links = {sid: o.uid for sid, o in p.link}
assert links == {2: "b", 32: "a", 3: "d", 52: "c", 4: "f", 14: "e", 82: "g"}, links
upd = dict(p.update)
assert "title" not in upd[2], "처음 묶을 때는 DB 제목 유지"
assert upd[82]["host_name"] == "최미노" and upd[82]["timetree_uid"] == "g"
assert p.add_items == [82], p.add_items
creates = {o.uid: pid for pid, o in p.create}
assert creates["h"] == 1, "같은 메모로 묶인 회차의 프로그램"
assert creates["i"] == 15, "이름이 같은 프로그램"
assert creates["j"] == creates["k"] and str(creates["j"]).startswith("new:"), creates
assert p.new_programs == [(creates["j"], 2027, "새로운 프로")]
assert not p.delete and not p.skipped_delete

# --- 그 다음 실행: 묶인 뒤 제목 · 날짜 변경, 삭제
linked = [
    S(2, 1, "2027-02-14", "일리아스 (~24권)", "b", "일리아스 2/2"),
    S(32, 6, "2027-02-14", "데미지", "a", "데미지"),
    S(82, 15, "2027-01-24", "아저씨의 꿈", "g", "아저씨의꿈", "최미노"),
    S(90, 15, "2027-02-07", "가난한 사람들", "i", "가난한 사람들", "에스"),
    S(91, 3, "2027-03-07", "지울 회차", "x", "지울 회차"),
    S(92, 3, "2027-03-14", "기록 있는 회차", "y", "기록 있는 회차", records=3),
]
occs2 = [
    O("b", "2027-02-14", "일리아스 2/2", "고전을 면치 못하는 그리스 고전"),   # 그대로
    O("a", "2027-02-21", "데미지", None, "사빠죄"),                           # 날짜 옮김
    O("g", "2027-01-24", "아저씨의 꿈", "자유돕서\n총대: 최미노"),             # 타임트리 제목 수정
    O("i", "2027-02-07", "가난한 사람들", "자유돕서"),                         # 총대 줄 지움 → DB 값 유지
]
p2 = plan(occs2, linked, programs)
u2 = dict(p2.update)
assert 2 not in u2, u2.get(2)
assert u2[32] == {"held_on": date(2027, 2, 21)}, u2[32]
assert u2[82] == {"timetree_title": "아저씨의 꿈"}, u2[82]  # DB 제목이 이미 같음
assert 90 not in u2
assert p2.delete == [91] and p2.kept_with_records == [92], (p2.delete, p2.kept_with_records)
assert not p2.create and not p2.link

# --- 일정이 갑자기 절반 밑으로 줄면 지우지 않음
p3 = plan(occs2[:1], linked, programs)
assert p3.skipped_delete and not p3.delete
print("ok")
