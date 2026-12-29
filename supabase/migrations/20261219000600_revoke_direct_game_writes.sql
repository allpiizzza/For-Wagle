-- =====================================================================
--  와글 공용 DB · 6. 게임 기록 테이블 직접 쓰기 권한 회수
--  (RLS 정책이 없어 이미 막혀 있지만, Supabase 기본 권한까지 확실히 걷어냄)
--  activity_logs · team_inventory · checkins · board_captures · participant_effects 는 RPC 로만 바뀐다
-- =====================================================================
revoke insert, update, delete, truncate on event.activity_logs, event.team_inventory, event.checkins,
    event.board_captures, event.participant_effects from authenticated, anon;
revoke insert, update, delete, truncate on event.v_character_stats from authenticated, anon;
revoke truncate, references, trigger on all tables in schema club from authenticated, anon;
revoke truncate, references, trigger on all tables in schema event from authenticated, anon;
