# 와글 팀 대항 이벤트 DB ERD

`schema.sql` 기준. `members`만 전역 테이블이고, 나머지는 모두 `event_id`로 이벤트별로 나뉜다.

![ERD](ERD.png)

> 이미지 원본: `erd.html`. 컬럼·코멘트는 DB에서 읽어 채운다 — 스키마 변경 후 `python3 erd_build.py "<DB 접속 문자열>"` 실행 → `erd.html`을 브라우저로 열어 캡처

<details><summary>Mermaid 버전</summary>


```mermaid
erDiagram
    events ||--o{ teams : "event_id"
    events ||--o{ teams_members : "event_id"
    events ||--o{ items : "event_id"
    events ||--o{ quests : "event_id"
    events ||--o{ chesspan : "event_id"

    members ||--o{ teams_members : "member_id"
    teams ||--o{ teams_members : "team_id"

    teams_members ||--o| wands : "event_id, member_id"
    teams_members ||--o{ members_freedom : "event_id, member_id, team_id"
    teams_members |o--o{ teams_activity_history : "event_id, member_id, team_id"

    teams ||--o{ teams_items : "team_id"
    items ||--o{ teams_items : "item_id"
    teams ||--o{ teams_activity_history : "team_id"
    quests |o--o{ teams_activity_history : "quest_id"
    teams_items |o--o{ teams_activity_history : "teams_item_id"
    items |o--o{ quests : "reward_item_id"

    teams |o--o{ chesspan : "owner_team_id"
    quests |o--o{ chesspan : "quest_id"

    members |o--o{ teams_items : "bought_by"
    members |o--o{ teams_activity_history : "created_by"

    events {
        bigint event_id PK
        text code UK
        text name
        date starts_on
        date ends_on
        bool is_active
    }
    members {
        bigint member_id PK
        text name UK
        text nickname
        text role "super_admin | event_admin | member (모임 권한)"
        bool is_active
    }
    teams {
        bigint team_id PK
        bigint event_id FK
        text code
        text name
        text icon
        text color
    }
    teams_members {
        bigint event_id PK,FK
        bigint member_id PK,FK
        bigint team_id FK
        smallint grade "팀 내 순번 1~7, 중복 불가"
        text role "member | admin (이벤트별)"
    }
    items {
        bigint item_id PK
        bigint event_id FK
        text kind "toy(소모·비공개) | badge(영구·공개)"
        text name
        int price "쿠폰 개수"
        bool on_sale
        int stock_limit
        timestamptz sale_from
        timestamptz sale_to
    }
    teams_items {
        bigint id PK
        bigint event_id FK
        bigint team_id FK
        bigint item_id FK
        text source "purchase | admin | reward"
        bigint bought_by FK
        timestamptz acquired_at
        timestamptz used_at "사용·삭제 시"
    }
    quests {
        bigint quest_id PK
        bigint event_id FK
        text type "main | sub | wand"
        smallint month
        text title
        text reward_kind "coupon | stat | item | none"
        text reward_stat
        int reward_value
        bigint reward_item_id FK
    }
    wands {
        bigint event_id PK,FK
        bigint member_id PK,FK
        text wood "속성 A"
        text core "속성 B"
        smallint level "1~3"
        int base_mana
        int base_curse
        int base_defense
        int base_speed
        int base_luck
    }
    teams_activity_history {
        bigint id PK
        bigint event_id FK
        bigint team_id FK
        bigint member_id FK "null = 팀 단위"
        text activity "출석·후기·프리덤·구매 등"
        bigint quest_id FK
        bigint teams_item_id FK
        int coupon_delta "팀 쿠폰 증감"
        text stat
        int stat_delta "개인 캐릭터 스탯 증감"
        text freedom_key "프리덤 중복 지급 방지"
        bigint created_by FK
    }
    members_freedom {
        bigint id PK
        bigint event_id FK
        bigint member_id FK
        bigint team_id FK
        timestamptz slot "같은 시간대 단위"
        bool is_phoenix "혼자 참여 인정"
    }
    chesspan {
        bigint event_id PK,FK
        text coord PK "A1~H8"
        bigint owner_team_id FK
        bigint quest_id FK
        bool is_base
    }
```

</details>

## 계산 뷰 · 자동 처리

| 이름 | 종류 | 내용 |
|---|---|---|
| `v_team_coupons` | 뷰 | 팀 쿠폰 잔액 = `teams_activity_history.coupon_delta` 합계 |
| `v_wand_stats` | 뷰 | 개인 캐릭터 최종 스탯 = `wands.base_*` + `stat_delta` 합계 |
| `trg_freedom_coupon` | 트리거 | `members_freedom` 입력 시 같은 slot·같은 팀 2명↑(또는 혼자 인정)이면 쿠폰 +1, 1회만 |
| `buy_item()` | 함수 | 잔액·판매기간·한정수량 확인 → `teams_items` 입고 + 쿠폰 차감 |

## 권한

- `members.role` : 모임 권한 — `super_admin`(전체관리자) · `event_admin`(이벤트 관리자) · `member`(팀원)
- `teams_members.role = admin` : 특정 이벤트 안의 관리자
