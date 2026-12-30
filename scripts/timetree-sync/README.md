# 타임트리 → Supabase 일정 동기화

타임트리(정본)의 와글 캘린더 일정을 3시간마다 Supabase `club` 스키마로 가져옵니다. 방향은 한쪽뿐입니다 (DB에서 고쳐도 타임트리에는 안 바뀜).

```
TimeTree ──(timetree-exporter, 비공식 웹 API)──▶ <캘린더코드>.ics
        ──(sync.py)──▶ club.schedules / club.schedule_occurrences
```

- 실행: GitHub Actions `.github/workflows/timetree-sync.yml` (3시간마다 + Actions 탭에서 수동 실행)
- 테이블: `supabase/migrations/20261229120000_club_schedules_timetree.sql`

## 테이블

| 이름 | 내용 |
|---|---|
| `club.schedules` | 타임트리 일정 1건 = 1행. 반복 규칙(RRULE·EXDATE·RDATE)은 `recurrence`에 원문 그대로 |
| `club.schedule_occurrences` | 실제로 잡힌 날짜들. 반복 일정은 오늘 기준 앞뒤 약 400일치를 펼쳐 둠 |
| `club.schedule_calendar` (뷰) | 살아 있는 일정의 날짜별 목록. 화면은 이걸 쓰면 됩니다 |

```js
// 예: 1월 일정
const { data } = await supabase.schema('club').from('schedule_calendar')
  .select('*').gte('occurs_on', '2027-01-01').lt('occurs_on', '2027-02-01').order('start_at')
```

- 읽기: 승인된 멤버(`club.is_member()`)만. 쓰기: 동기화 전용 계정 `timetree_sync`만 (이 두 테이블 말고는 아무 권한 없음).
- 타임트리에서 지운 일정은 행을 지우지 않고 `deleted_at`만 찍습니다. 다시 생기면 되살아납니다.
- 반복 일정 중 하루만 고친 일정은 타임트리가 따로 만든 일정으로 들어오고, `related_uid`에 원래 일정 uid가 있습니다. 원래 일정 쪽은 그날이 EXDATE로 빠집니다.
- 시간은 `timestamptz`(UTC 저장)이고, `occurs_on`은 한국 날짜입니다. 종일 일정은 `start_date`~`end_date`(다음 날, 미포함).

## 안전장치

- 어떤 캘린더에서 0건이 오면 (로그인 실패, 타임트리 쪽 변경 등) 그 캘린더는 아예 건드리지 않고 실행을 실패로 끝냅니다.
- 받은 일정 수가 DB의 살아 있는 일정 수의 절반보다 적으면, 내용 갱신은 하되 삭제 표시는 건너뛰고 실패로 끝냅니다 (`MIN_KEEP_RATIO`).
- 실패하면 GitHub가 알림 메일을 보냅니다 (GitHub 알림 설정에서 Actions 알림이 켜져 있어야 함).
- 레포가 공개라 Actions 로그도 공개입니다. 로그에는 개수만 나오고 일정 내용·캘린더 이름은 나오지 않습니다.

## 처음 세팅

1. 마이그레이션 적용 (club 스키마 마이그레이션 다음에).
2. Supabase **SQL Editor**에서 동기화 계정 비밀번호 정하기 (비밀번호 관리 앱에서 길게 새로 만든 값):
   ```sql
   alter role timetree_sync with password '여기에-새-비밀번호';
   ```
3. Supabase **Connect → Session pooler** 주소를 복사해서 사용자 이름과 비밀번호만 바꿉니다.
   `postgresql://timetree_sync.skpmxrgewpdmlvckzekh:<2번 비밀번호>@<pooler 호스트>:5432/postgres`
   (Direct 주소는 GitHub Actions에서 IPv6 문제로 안 붙습니다.)
4. 타임트리 캘린더 코드: 웹(timetreeapp.com)에서 와글 캘린더를 열면 주소 `/calendars/` 뒤에 있는 값.
5. GitHub 레포 **Settings → Secrets and variables → Actions → New repository secret** 에 4개:
   | 이름 | 값 |
   |---|---|
   | `TIMETREE_EMAIL` | 타임트리 로그인 이메일 |
   | `TIMETREE_PASSWORD` | 타임트리 비밀번호 |
   | `TIMETREE_CALENDAR_CODES` | 4번 코드 (여러 개면 쉼표로) |
   | `SUPABASE_DB_URL` | 3번 주소 |
6. main에 머지된 뒤 **Actions → 타임트리 일정 동기화 → Run workflow** 로 한 번 돌려 보고 테이블 확인.

## 알아둘 점

- `timetree-exporter`는 타임트리 공식 도구가 아니라 비공개 웹 API를 쓰는 오픈소스입니다 (MIT). 타임트리 공개 API는 2023년 12월에 종료됐습니다. 타임트리가 바꾸면 갑자기 깨질 수 있고, 그때는 `requirements.txt`의 버전을 올려 봅니다.
- 타임트리 이용약관(AUP 8조)에 자동 수집을 콕 집어 금지하는 조항은 없지만 "시스템에 과도한 부담", "회사가 부적절하다고 판단하는 행위" 같은 포괄 조항이 있습니다. 하루 8번, 내 계정으로 내 캘린더만 읽는 정도로 맞춰 두었습니다.
- 타임트리에 구글·애플·LINE으로만 로그인한다면 비밀번호가 없어서 이 방식이 안 됩니다. 앱 설정에서 이메일 로그인을 추가해야 합니다.
- 공개 레포에서는 60일 동안 커밋이 없으면 GitHub가 예약 실행을 자동으로 끕니다. 메일이 오면 Actions 탭에서 다시 켜면 됩니다.

## 로컬 점검

```bash
pip install -r scripts/timetree-sync/requirements.txt
python scripts/timetree-sync/test_sync.py          # DB 없이 파싱·반복 전개 확인
python scripts/timetree-sync/sync.py <ICS 폴더> --dry-run
```
