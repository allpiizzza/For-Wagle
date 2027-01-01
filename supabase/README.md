# 와글 공용 DB (Supabase)

한 번 쓰고 버리는 DB가 아니라 **이후 이벤트에도 그대로 재사용**하는 구조입니다.

- 이벤트보다 위에 **멤버 · 역할 · 권한**이 있습니다 (`members`, `roles`, `permissions`, `role_permissions`, `account_requests`).
- 이벤트마다 달라지는 것(팀 이름, 능력치 종류, 쿠폰 지급량, 상점 요일, 레벨 조건 …)은 **테이블 이름이 아니라 데이터**로 넣습니다
  (`events.settings` JSON, `event_options`, `activity_types`, `items`, `missions`).
- 해리포터 용어는 화면 표시용 라벨일 뿐입니다. 팀 = 기숙사, `team_seq` = 학년, `characters` = 지팡이, `trait_a`/`trait_b` = 목재/심재, 쿠폰 = 버터맥주.

ERD: [`hogwart/db/erd.html`](../hogwart/db/erd.html) (브라우저로 열기), Mermaid 버전은 [`hogwart/db/ERD.md`](../hogwart/db/ERD.md)

## 폴더

| 경로 | 내용 |
|---|---|
| `migrations/` | 스키마 · RLS · 서버 함수. 파일 이름 순서대로 실행 |
| `seed/club_attendance_2027.sql` | 2027 온라인 프로그램 14개 · 회차 80개, 출첵 항목표 (포인트 값은 아직 비어 있음) |
| `seed/hogwart_2027.sql` | 해리포터 이벤트 초기 데이터 (기숙사, 지팡이 재료, 활동 종류, 아이템 18종, 미션 64개, 멤버 28명, 체스판 64칸). 여러 번 실행해도 중복으로 쌓이지 않음 |
| `tests/run_all.sql` | 케이스 테스트 170건. 실행 후 전부 롤백되어 DB에 흔적이 남지 않음 |

## 스키마

| 스키마 | 들어 있는 것 |
|---|---|
| `club` | 독서모임 공통: 멤버 · 역할 · 권한 · 로그인 연결 신청, 연도별 온라인 프로그램(`programs`, `program_sessions`), 출석체크(`attendance_items`, `attendance_records`, `exemptions`). 앞으로 일정 · 책후기 등 모임 테이블도 여기 |
| `event` | 이벤트(호그와트 등) 전용: 이벤트 · 팀 · 참가자 · 지팡이 · 아이템 · 미션 · 장부 · 프리덤 · 체스판 · 효과 |
| `public` | 앱 테이블은 두지 않음 (임시 · 개발용). 예전 비밀게시판 `posts`/`comments`만 남아 있음 |
| `yearly` | 연말결산 페이지(`yearly/goodbye2026.html`)용 `book_of_the_year` (이번 작업과 무관, 그대로) |

- 브라우저에서는 `sb.schema('club')` / `sb.schema('event')` 로 부릅니다. 호그와트는 `hogwart/js/data.js` 가 테이블 · 함수 이름으로 스키마를 골라 줍니다.
- `event` 테이블은 `club.members` 를 외래키로 참조합니다. 같은 DB 라 조인 · 외래키 · 함수는 스키마를 넘어도 그대로 됩니다.
  다만 PostgREST(브라우저 API)의 embed(`select('*, members(*)')`)는 다른 스키마 테이블로는 안 되므로, 필요하면 따로 불러서 합치거나 RPC 로 묶습니다.
- 대시보드 **Settings → API → Exposed schemas** 에 `club`, `event` 가 들어 있어야 브라우저에서 부를 수 있습니다.

## 지금 쓰는 프로젝트

2026-12-29부터 james 계정의 Supabase 프로젝트 `for_wagle` (`skpmxrgewpdmlvckzekh`)를 씁니다. 비밀게시판 · 연말결산 페이지와 같은 프로젝트입니다.
마이그레이션 · `seed/hogwart_2027.sql` · `seed/club_attendance_2027.sql` 은 적용돼 있고, `hogwart/js/config.js` 도 이 프로젝트를 가리킵니다.
예전 프로젝트(`dutjivcufmeofejiwfqo`)의 기록은 테스트 데이터라 옮기지 않았습니다. 백룸(`backrooms/`)은 여전히 예전 프로젝트를 씁니다.
호그와트 페이지의 로그인 정보는 브라우저에 `wagle-hogwart-auth` 키로 따로 저장됩니다.

남은 일은 아래 2·3·5·6번입니다 (Google 로그인 켜기, 리다이렉트 주소, 첫 관리자, 배정) + Exposed schemas 에 `club`, `event` 추가.

### 2027 출석체크 (서버 전용 키)

- 보기·저장 모두 `api/attendance.js` (Vercel 서버 함수)만 합니다. 브라우저는 DB 에 직접 닿지 않습니다.
  - `GET /api/attendance?year=2027` 명단, `&list=1` 전체 현황, `&name=` 한 사람 기록
  - `POST /api/attendance` 한 달 저장 / `{ action: 'useExemption' }` 면제권 사용
- 점수는 `club.attendance_point_rules` (연도별 규칙 표)로 서버 코드가 계산합니다. 항목은 `attendance_items.rule_code` 로 규칙에 연결되고, 없으면 0점(총대·패널티 등).
  - 한 달에 묶음별로 `floor(고른 수 / per_count) × points`, `max_points` 가 있으면 그 이상 안 줌
  - 그해 포인트 = **전년에서 넘어온 시작 잔액**(`club.attendance_carryover`, `year`=그해) + 합계 - 30 × 포인트 면제권 수. 30점마다 `YYYY 포인트 면제권 N` 발급
  - 2026 마무리 포인트(나머지 0~29)는 `data/2026_points_carryover.sql` 로 `(member, 2027)` 시작 잔액에 넣었습니다. 면제권은 `data/2026_exemptions_carryover.sql` 로 `source='carried'` 이관 (포인트 계산엔 안 들어감). 주니만 노션 40점이라 면제권 1장(carried) 빼고 10점으로 승계
- DB 에는 테이블·제약·권한만 둡니다. 면제권이 두 번 나가는 건 `exemptions` 의 `unique(member_id, name)` 와 이름 모양 제약(`20261229001600`)이 막습니다.
- Vercel 프로젝트 → Settings → Environment Variables 에 `SUPABASE_SECRET_KEY` (Supabase → Project Settings → API Keys 의 Secret key, `sb_secret_...`)를 넣어야 동작합니다. 이 키는 코드나 브라우저에 절대 넣지 않습니다. `SUPABASE_URL` 은 없으면 for_wagle 주소를 씁니다.
- `20261229001900` (SQL 보기 함수 삭제)은 새 `/api/attendance` 가 배포된 다음에 적용합니다.

## 처음 세팅 (새 Supabase 프로젝트에 올릴 때)

1. SQL Editor에서 `migrations/*.sql`을 이름 순서대로 실행 → `seed/hogwart_2027.sql` → `seed/club_attendance_2027.sql` 실행
   → (멤버가 들어간 뒤) `data/2026_exemptions_carryover.sql` · `data/2026_points_carryover.sql` 로 2026 면제권·포인트 승계
   (`tests/run_all.sql` 은 실행 전에 `set search_path = club, event, public;` 가 맨 위에 들어 있어야 함)
2. **Authentication → Providers → Google** 켜기 (Google Cloud에서 OAuth 클라이언트 ID/Secret 발급)
3. **Authentication → URL Configuration**에 페이지 주소 추가 (예: `https://<GitHub Pages 주소>/hogwart/`, 로컬 테스트 주소)
4. `hogwart/js/config.js`의 `SUPABASE_URL`, `SUPABASE_KEY`(publishable key)를 그 프로젝트 값으로 바꾸기
   - publishable key는 공개해도 되는 키입니다. **service_role / secret key는 절대 코드에 넣지 마세요.**
5. 첫 관리자 연결: 본인이 Google로 한 번 로그인해서 "계정 연결 신청"을 누른 뒤 SQL Editor에서

   ```sql
   -- 신청 목록에서 내 auth_user_id 확인
   select auth_user_id, email, display_name from club.account_requests;

   -- 내 멤버에 연결 + 관리자 지정 (명단에 없으면 먼저 insert)
   update club.members
      set auth_user_id = '<위에서 확인한 auth_user_id>', role_code = 'admin'
    where name = '<내 이름>';
   update club.account_requests set status = 'approved', decided_at = now()
    where auth_user_id = '<위에서 확인한 auth_user_id>';
   ```

   그 다음부터는 관리실 → 멤버·승인 탭에서 다른 사람 신청을 승인하면 됩니다.
6. 관리실 → 배정 탭에서 기숙사·학년·지팡이(목재/심재) 배정, 이벤트 관리자 지정

## 권한 구조

| 역할 (`roles`) | rank | 권한 |
|---|---|---|
| admin 운영진 | 0 | member.manage · role.manage · event.create · event.manage_all |
| staff 스태프 | 1 | event.create · event.manage_all |
| member 멤버 | 2 | (기본) |
| newbie 새내기 | 3 | (기본) |

- 화면과 DB 함수는 **역할이 아니라 권한 코드**로 검사합니다 (`has_perm('member.manage')`). 새 역할이 생겨도 `role_permissions`만 고치면 됩니다.
- 이벤트 하나만 관리하는 사람은 `event_participants.event_role = 'manager'`로 지정합니다. `event.manage_all` 권한이 있으면 모든 이벤트의 관리자로 취급합니다.
- 로그인 흐름: Google 로그인 → 와글 닉네임 직접 입력 → 관리자 승인 → `members.auth_user_id` 연결. 승인 전에는 아무 데이터도 읽을 수 없습니다.
  - 가입 화면에는 멤버 명단을 보여주지 않습니다. 적은 닉네임이 명단에 있는 미연결 멤버와 같으면 승인할 때 그 멤버에 연결되고, 없으면 새 멤버가 만들어집니다.
  - 승인된 멤버는 로비의 "닉네임 바꾸기"로 자기 닉네임(`members.name`)을 바꿀 수 있습니다 (`update_my_name`).
  - 닉네임 규칙: 앞뒤 공백 제거, 1~20자, 제어문자와 `< >` 불가, 다른 멤버와 중복 불가.
- `status = 'inactive'` 멤버는 로그인은 되지만 권한이 없습니다.

## 데이터 쓰기 규칙

- **읽기**는 RLS가 막습니다. 예: 준비 중(draft) 이벤트는 관리자만, 다른 팀 창고·구매 기록은 숨김(영구 증표 badge는 공개).
- **게임 기록**(쿠폰 장부, 창고, 출석, 점령, 상태 효과)은 테이블에 직접 쓰지 못하고 서버 함수로만 씁니다. 쿠폰 지급량·가격·한도는 서버가 DB 값으로 계산하므로 브라우저에서 조작할 수 없습니다.
- **설정 테이블**(미션, 아이템, 배정, 지팡이 등)은 이벤트 관리자가 직접 수정할 수 있습니다 (RLS 정책으로 관리자만).
- 취소는 삭제가 아니라 `canceled_at`을 채우는 방식이라 기록이 남습니다.

### 서버 함수 (RPC)

| 누구 | 함수 |
|---|---|
| 로그인 사용자 | `my_account`, `request_account`, `update_my_name`(승인된 멤버) |
| 참가자 | `team_balances`, `submit_activity`, `check_in`, `cancel_checkin`, `buy_item`, `use_item`, `claim_mission`, `claim_ability`, `capture_cell` |
| 이벤트 관리자 | `award_mission`, `resolve_item_use`, `adjust_coupons`, `grant_item`, `grant_stat`, `cancel_log`, `cancel_capture`, `set_effect`, `clear_effect` |
| 멤버 관리 권한 | `decide_account`, `upsert_member`, `unlink_member_account`, `set_member_role` |

## `events.settings` 키

| 키 | 뜻 (해리포터 값) |
|---|---|
| `timezone` | 하루·한 달 경계 기준 (`Asia/Seoul`) |
| `labels` | 화면 용어 (team=기숙사, team_seq=학년, character=지팡이, coupon=버터맥주 …) |
| `shop.open_days` | 상점 여는 요일, 0=일 … 6=토 (`[0, 2]` 일·화) |
| `shop.force_open` | 관리자가 임시로 상점 열기 |
| `shop.low_seq_max`, `shop.low_seq_monthly_limit` | `team_seq` 이하 참가자의 월 구매 횟수 제한 (1·2학년 월 1회) |
| `checkin.slot_minutes` | 출석 시간 단위 (60분) |
| `checkin.backfill_hours` | 지난 시간 인증 허용 범위 (48시간) |
| `checkin.solo` | 혼자 참여를 짝 참여로 인정하는 조건 (불사조 심재, 월 3회) |
| `stats.ability_monthly_cap` | 지팡이 능력으로 한 달에 받을 수 있는 능력치 상한 (8) |
| `character.base_stats` | 캐릭터 기본 능력치 |
| `levels` | 레벨업 조건(활동 횟수)과 보너스 |
| `level_overrides` | 특정 속성의 레벨 조건 예외 (드래곤 심재) |
| `attack_success_bonus` | 방해 아이템 성공 시 보너스 (슬리데린 마력 +1) |
| `board` | 보드판 크기와 중앙 칸 |

지팡이 능력은 `event_options.config.abilities` 배열에 들어 있고 `claim_ability`가 읽습니다.
지원하는 키: `points`, `points_by_month`, `dice`, `coupon`, `monthly_max`, `borrow`. 숫자로 계산할 수 없는 능력(면역, 자가해제 등)은 운영진이 처리합니다.

아이템 자동 효과는 `items.effect` JSON입니다. 예: `{"effect": "checkin_block", "target": "other_teams", "minutes": 60}`.

## 보안 메모 (2026-12-19 점검)

- 외부 스크립트는 버전을 고정하고 무결성 해시(SRI)를 붙였습니다: supabase-js 2.120.1, canvas-confetti 1.6.0, leaflet 1.9.4. 세 버전 모두 npm 보안 권고(GitHub Advisory) 기준 알려진 취약점이 없습니다. 버전을 올릴 때는 해시도 같이 바꿔야 합니다.
- 화면에 넣는 이름·제목·아이콘·색상은 모두 `HW.esc`로 이스케이프합니다. 새 화면을 만들 때도 DB 값은 꼭 감싸 주세요.
- 이미지 주소(`items.image_url`, `characters.image_url`, `members.avatar_url`)는 `https://` 또는 `assets/`로 시작하고 따옴표·공백이 없는 값만 저장됩니다.
- 기록(장부·창고·출석·점령)이 남은 팀·아이템·보드판 칸은 이벤트 관리자도 지울 수 없습니다.
- 직접 신고하는 활동은 `activity_types.daily_limit`(하루 최대 횟수)로 막습니다. 관리실 → 쿠폰 탭의 '활동별 하루 한도'에서 바꿀 수 있고, 비우면 제한 없음입니다. 관리자가 다른 사람 기록을 대신 넣을 때는 한도가 적용되지 않습니다(정정용).
- Supabase 보안 점검 도구의 남은 경고(로그인 사용자가 SECURITY DEFINER 함수를 호출 가능)는 의도된 것입니다. 각 함수가 안에서 권한을 검사하고, 테이블 직접 쓰기는 막혀 있습니다. `rls_auto_enable`은 Supabase가 만든 이벤트 트리거라 API로 호출할 수 없습니다.
- 운영 전 Supabase 대시보드에서 할 것: Authentication → Providers에서 Google만 켜고 Email 가입은 끄기, URL Configuration의 리다이렉트 주소는 와일드카드 없이 실제 페이지 주소만 등록.

## 다음 이벤트 만들기

1. `events`에 새 행 (`status = 'draft'`로 시작하면 관리자에게만 보임)
2. `teams`, `event_options`, `activity_types`, `items`, `missions`, (필요하면) `board_cells` 채우기. `seed/hogwart_2027.sql`을 복사해서 값만 바꾸면 됩니다.
3. `event_participants`로 멤버 배정 → `status = 'active'`
4. 페이지는 `config.js`의 `EVENT_CODE`만 바꾸면 같은 화면을 쓸 수 있습니다.

## 테스트

`tests/run_all.sql`을 SQL Editor에 **통째로** 붙여넣고 실행합니다.

- 결과는 일부러 에러로 나옵니다: `TEST_RESULTS {"total":170,"failed":0,...}` → `failed`가 0이면 통과
- 에러로 끝나기 때문에 테스트 중 만든 계정·기록·도우미 함수가 모두 롤백됩니다
- 시드가 들어가 있고, 아직 아무도 로그인 연결하지 않은 DB에서 실행하세요 (연결된 계정이 있으면 일부 케이스 결과가 달라질 수 있음)
- 요일·월에 따라 달라지는 케이스(상점 휴무, 버드나무 A)는 실행 시점에 맞춰 기대값이 바뀝니다

다루는 케이스: 로그인·승인·권한(비로그인/승인 전/휴면/다른 이벤트 사람), 역할 변경 제한, 직접 쓰기 차단, 활동 신고와 일일 한도, 중복 지급 방지, 출석(짝·혼자·미래/48시간 초과·봉인·2배), 상점(요일·강제 오픈·잔액·한정 수량·판매 기간·저학년 월 한도), 아이템 사용과 대상 검증, 미션 보상·횟수 제한, 지팡이 능력 종류별 계산과 월 상한, 레벨업, 보드판 점령(인접·기지·미션 재사용 금지)과 취소, 쿠폰 조정·로그 취소 환불, 다른 팀 데이터 숨김.

동시에 여러 명이 같은 칸·같은 수량을 누르는 경우는 서버에서 잠금(advisory lock)으로 막도록 작성했지만, 실제 동시 접속으로 시험하지는 않았습니다.
