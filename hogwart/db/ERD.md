# 와글 공용 DB ERD

스키마 원본은 [`supabase/migrations`](../../supabase/migrations), 설명은 [`supabase/README.md`](../../supabase/README.md)에 있습니다.

- 표 형태 ERD: `erd.html`을 브라우저로 열기 (컬럼 설명은 DB 코멘트에서 가져옴)
- 스키마를 바꾼 뒤 `python3 erd_build.py "<DB 접속 문자열>"`로 `erd.html`을 다시 채울 수 있습니다 (psql 필요)

멤버·역할·권한은 이벤트보다 위에 있는 전역 테이블이고, 나머지는 모두 `event_id`로 이벤트별로 나뉩니다.

```mermaid
erDiagram
    roles ||--o{ role_permissions : role_code
    permissions ||--o{ role_permissions : perm_code
    roles ||--o{ members : role_code
    members ||--o| account_requests : "requested_member_id"

    events ||--o{ teams : event_id
    events ||--o{ event_options : event_id
    events ||--o{ activity_types : event_id
    events ||--o{ items : event_id
    events ||--o{ missions : event_id
    events ||--o{ board_cells : event_id

    members ||--o{ event_participants : member_id
    events ||--o{ event_participants : event_id
    teams ||--o{ event_participants : team_id
    event_participants ||--|| characters : "event_id, member_id"

    teams ||--o{ team_inventory : team_id
    items ||--o{ team_inventory : item_id
    team_inventory ||--o{ participant_effects : inventory_id

    teams ||--o{ activity_logs : team_id
    members ||--o{ activity_logs : member_id
    missions ||--o{ activity_logs : mission_id
    team_inventory ||--o{ activity_logs : inventory_id

    members ||--o{ checkins : member_id
    teams ||--o{ checkins : team_id

    missions ||--o{ board_cells : mission_id
    board_cells ||--o{ board_captures : coord
    teams ||--o{ board_captures : team_id
    missions ||--o{ board_captures : mission_id
```

| 테이블 | 역할 |
|---|---|
| `roles`, `permissions`, `role_permissions` | 모임 역할과 권한 코드 |
| `members` | 와글 멤버 (전역). `auth_user_id`로 Google 로그인과 연결 |
| `account_requests` | 로그인 계정 → 멤버 연결 신청과 승인 |
| `events` | 이벤트. 규칙은 `settings` JSON |
| `teams` | 이벤트별 팀 (기숙사) |
| `event_participants` | 참가자, 팀 배정, 팀 내 순번(학년), 이벤트 역할(player/manager) |
| `event_options` | 코드표: 능력치, 캐릭터 속성(목재·심재)과 능력 |
| `activity_types` | 활동 종류와 쿠폰 지급량 |
| `characters` | 참가자 캐릭터 (지팡이) |
| `items`, `team_inventory` | 아이템과 팀 공용 창고 |
| `missions` | 메인·서브·보드판 미션 |
| `activity_logs` | 쿠폰·능력치 장부 (잔액은 합계로 계산) |
| `checkins` | 시간대 참여 기록 (프리덤) |
| `board_cells`, `board_captures` | 보드판(체스판) 칸과 점령 기록 |
| `participant_effects` | 봉인·2배·석화 같은 상태 효과 |
