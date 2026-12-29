"""DB 없이 파싱·반복 전개만 확인:  python scripts/timetree-sync/test_sync.py"""
import os
import sys
import tempfile
from datetime import date
from pathlib import Path

os.environ["WINDOW_DAYS"] = "5000"  # 날짜가 지나도 테스트가 깨지지 않게
sys.path.insert(0, str(Path(__file__).resolve().parent))
import make_test_ics  # noqa: E402
import sync  # noqa: E402


def dates(s):
    return [o[3] for o in s.occurrences]


with tempfile.TemporaryDirectory() as d:
    make_test_ics.main(d, "v1")
    got = {s.timetree_uid: s for s in sync.parse_ics(Path(d) / "abcDEF123.ics", "abcDEF123")}

assert "u-memo" not in got and "u-bday" not in got, "메모·생일은 빠져야 함"
assert len(got) == 7
assert dates(got["u-single"]) == [date(2027, 1, 9)]
assert got["u-single"].timezone == "Asia/Seoul"
assert got["u-allday"].all_day and got["u-allday"].end_date == date(2027, 2, 8)
# 매주 화요일, 1/19(TZID)·1/26(UTC 표기) 제외
assert dates(got["u-weekly"]) == [date(2027, 1, 5), date(2027, 1, 12), date(2027, 2, 2), date(2027, 2, 9),
                                   date(2027, 2, 16), date(2027, 2, 23), date(2027, 3, 2)], dates(got["u-weekly"])
assert got["u-weekly-edit"].related_uid == "u-weekly"
# 매달 말일 종일 (1~6월)
assert dates(got["u-monthly-allday"]) == [date(2027, m, d) for m, d in
                                          [(1, 31), (2, 28), (3, 31), (4, 30), (5, 31), (6, 30)]]
print("ok")
