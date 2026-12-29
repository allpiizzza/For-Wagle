"""테스트용 ICS 만들기: timetree-exporter의 실제 변환기로 가짜 일정을 ICS로 만듭니다."""
import sys
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

from timetree_exporter.event import TimeTreeEvent
from timetree_exporter.exporter import create_calendar
from timetree_exporter.formatter import ICalEventFormatter

KST = ZoneInfo("Asia/Seoul")


def ms(y, m, d, h=0, mi=0):
    return int(datetime(y, m, d, h, mi, tzinfo=KST).timestamp() * 1000)


def ev(uuid, title, start, end, all_day=False, rec=None, recurring_uuid=None, category=1, etype=0, note=""):
    return {
        "uuid": uuid, "title": title, "created_at": ms(2026, 12, 1), "updated_at": ms(2026, 12, 2),
        "note": note, "location": "합정 카페", "location_lat": None, "location_lon": None, "url": "",
        "start_at": start, "start_timezone": "Asia/Seoul", "end_at": end, "end_timezone": "Asia/Seoul",
        "all_day": all_day, "alerts": [], "recurrences": rec, "parent_id": "", "recurring_uuid": recurring_uuid,
        "type": etype, "category": category,
    }


def events(variant):
    base = [
        ev("u-single", "1월 정기모임", ms(2027, 1, 9, 19), ms(2027, 1, 9, 21)),
        ev("u-allday", "북스테이", ms(2027, 2, 6), ms(2027, 2, 7), all_day=True),
        ev("u-weekly", "온라인 토론", ms(2027, 1, 5, 21), ms(2027, 1, 5, 22),
           rec=["RRULE:FREQ=WEEKLY;BYDAY=TU;UNTIL=20270302",
                "EXDATE;TZID=Asia/Seoul:20270119T210000",
                "EXDATE:20270126T120000Z"]),
        ev("u-weekly-edit", "온라인 토론 (장소 변경)", ms(2027, 1, 13, 21), ms(2027, 1, 13, 22),
           recurring_uuid="u-weekly"),
        ev("u-monthly-allday", "책 목록 올리는 날", ms(2027, 1, 31), ms(2027, 1, 31), all_day=True,
           rec=["RRULE:FREQ=MONTHLY;BYMONTHDAY=-1;UNTIL=20270630"]),
        ev("u-memo", "메모", ms(2027, 1, 1), ms(2027, 1, 1), category=2),
        ev("u-bday", "생일", ms(2027, 3, 1), ms(2027, 3, 1), all_day=True, etype=1),
        ev("u-a", "기타1", ms(2027, 3, 1, 10), ms(2027, 3, 1, 11)),
        ev("u-b", "기타2", ms(2027, 3, 2, 10), ms(2027, 3, 2, 11)),
    ]
    if variant == "v2":  # 하나 수정, 하나 삭제
        base[0]["title"] = "1월 정기모임 (시간 변경)"
        base[0]["start_at"], base[0]["end_at"] = ms(2027, 1, 9, 18), ms(2027, 1, 9, 20)
        base = [e for e in base if e["uuid"] != "u-b"]
    if variant == "few":  # 갑자기 거의 사라짐
        base = base[:1]
    if variant == "empty":
        base = []
    return base


def main(out_dir, variant):
    cal = create_calendar()
    for data in events(variant):
        ical = ICalEventFormatter(TimeTreeEvent.from_dict(data)).to_ical()
        if ical is not None:
            cal.add_component(ical)
    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    for f in out.glob("*.ics"):
        f.unlink()
    (out / "abcDEF123.ics").write_bytes(cal.to_ical())


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
