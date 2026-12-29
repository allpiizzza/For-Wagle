-- =====================================================================
--  와글 공용 DB · 0. 스키마 (2026-12-29, james 계정 for_wagle 프로젝트로 이전하며 추가)
--
--  club  : 독서모임 공통 (멤버 · 역할 · 권한 · 로그인 연결) + 모임 상시 활동 (출석체크 등)
--  event : 이벤트(호그와트 등) 전용 테이블 · 함수
--  public: 앱 테이블은 두지 않음 (임시 · 개발용). 예전부터 있던 비밀게시판(posts/comments)만 남아 있음
--
--  Supabase 는 public 스키마에만 anon/authenticated 기본 권한을 걸어 두므로,
--  새 스키마에도 똑같이 걸어 두고 이후 마이그레이션의 revoke/grant 가 public 때와 같은 결과를 내게 한다.
--  ※ 브라우저(supabase-js)에서 쓰려면 대시보드 Settings > API > Exposed schemas 에 club, event 를 추가해야 함
-- =====================================================================
create schema if not exists club;
create schema if not exists event;
comment on schema club  is '와글 독서모임 공통: 멤버·역할·권한, 출석체크 등 상시 활동';
comment on schema event is '와글 이벤트(호그와트 등) 전용';

grant usage on schema club, event to anon, authenticated, service_role;

do $$
declare s text;
begin
    foreach s in array array['club', 'event'] loop
        execute format('alter default privileges for role postgres in schema %I grant all on tables    to anon, authenticated, service_role', s);
        execute format('alter default privileges for role postgres in schema %I grant all on sequences to anon, authenticated, service_role', s);
        execute format('alter default privileges for role postgres in schema %I grant all on functions to anon, authenticated, service_role', s);
    end loop;
end $$;
