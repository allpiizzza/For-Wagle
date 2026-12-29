-- =====================================================================
--  와글 공용 DB 케이스 테스트
--  전부 한 DO 블록 안에서 돌고, 마지막에 결과를 담아 일부러 에러를 낸다
--  → 테스트 데이터는 전부 롤백되어 DB 에 남지 않는다.
--  결과: 에러 메시지의 JSON (total, failed, fails[t=테스트 이름, err])
--  실행: Supabase SQL Editor 에 통째로 붙여넣기 → 'TEST_RESULTS {...}' 에러가 나오면 정상 (failed 0 이면 통과)
--  주의: 시드(seed/hogwart_2027.sql)가 들어간 DB, 테스트용 로그인 연결 전 상태에서 실행
--        (요일·월에 따라 달라지는 케이스는 실행 시점에 맞춰 기대값을 바꿈)
-- 테스트 도우미 (DO 블록이 끝에 에러를 내므로 이 함수들도 함께 롤백됨)
set search_path = club, event, public, extensions;
create function public._t_as(who text) returns void language plpgsql as $f$
declare u text := case who when 'admin' then '00000000-0000-4000-8000-00000000000a' when 'stranger' then '00000000-0000-4000-8000-00000000000b' when 'g1' then '00000000-0000-4000-8000-0000000000c1' when 'g2' then '00000000-0000-4000-8000-0000000000c2' when 'g3' then '00000000-0000-4000-8000-0000000000c3' when 's1' then '00000000-0000-4000-8000-0000000000d1' when 's2' then '00000000-0000-4000-8000-0000000000d2' when 'r1' then '00000000-0000-4000-8000-0000000000e1' when 'h7' then '00000000-0000-4000-8000-0000000000f7' when 'outsider' then '00000000-0000-4000-8000-0000000000aa' when 'newbie' then '00000000-0000-4000-8000-0000000000bb' end;
begin
  perform set_config('role', 'postgres', true);
  if who is null then perform set_config('request.jwt.claims', '', true); return; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated', 'email', who || '@test.local')::text, true);
  perform set_config('role', 'authenticated', true);
end $f$;
create function public._t_ok(t text) returns jsonb language sql as $f$ select jsonb_build_array(jsonb_build_object('t', t, 'ok', true)) $f$;
create function public._t_no(t text, e text) returns jsonb language sql as $f$ select jsonb_build_array(jsonb_build_object('t', t, 'ok', false, 'err', e)) $f$;
create function public._t_ex(t text, e text, p text) returns jsonb language sql as $f$ select jsonb_build_array(jsonb_build_object('t', t, 'ok', e like p, 'err', case when e like p then null else e end)) $f$;
create function public._t_ck(t text, c boolean, d text) returns jsonb language sql as $f$ select jsonb_build_array(jsonb_build_object('t', t, 'ok', coalesce(c, false), 'err', case when coalesce(c, false) then null else d end)) $f$;
grant execute on function public._t_as(text), public._t_ok(text), public._t_no(text, text), public._t_ex(text, text, text), public._t_ck(text, boolean, text) to authenticated, anon;

do $test$
declare
    res jsonb := '[]'::jsonb;
    ev bigint; tg bigint; ts bigint; tr bigint; th bigint;
    m_admin bigint; m_g1 bigint; m_g2 bigint; m_g3 bigint; m_s1 bigint; m_s2 bigint; m_r1 bigint; m_h7 bigint; m_out bigint; m_momo bigint;
    inv bigint; inv2 bigint; x int; y int; j jsonb; sl timestamptz; mid bigint; mid2 bigint; lid bigint; i int; cap bigint;
    it_dark bigint; it_stu bigint; it_lumos bigint; it_compass bigint; it_cloak bigint; it_socks bigint; it_patronus bigint; it_mandrake bigint;
begin
    -- ---------------- 준비 (DB 관리자 권한) ----------------
    insert into auth.users (id, email, aud, role, instance_id)
    select u::uuid, n || '@test.local', 'authenticated', 'authenticated', '00000000-0000-0000-0000-000000000000'
      from (values ('00000000-0000-4000-8000-00000000000a','admin'),('00000000-0000-4000-8000-00000000000b','stranger'),('00000000-0000-4000-8000-0000000000c1','g1'),('00000000-0000-4000-8000-0000000000c2','g2'),('00000000-0000-4000-8000-0000000000c3','g3'),
                   ('00000000-0000-4000-8000-0000000000d1','s1'),('00000000-0000-4000-8000-0000000000d2','s2'),('00000000-0000-4000-8000-0000000000e1','r1'),('00000000-0000-4000-8000-0000000000f7','h7'),('00000000-0000-4000-8000-0000000000aa','outsider'),('00000000-0000-4000-8000-0000000000bb','newbie')) v(u, n);
    update members set auth_user_id = '00000000-0000-4000-8000-00000000000a', role_code = 'admin' where name = '유재' returning member_id into m_admin;
    update members set auth_user_id = '00000000-0000-4000-8000-0000000000c1' where name = '최미노' returning member_id into m_g1;
    update members set auth_user_id = '00000000-0000-4000-8000-0000000000c2' where name = '밍보' returning member_id into m_g2;
    update members set auth_user_id = '00000000-0000-4000-8000-0000000000c3' where name = '고래' returning member_id into m_g3;
    update members set auth_user_id = '00000000-0000-4000-8000-0000000000d1' where name = '구마' returning member_id into m_s1;
    update members set auth_user_id = '00000000-0000-4000-8000-0000000000d2' where name = '난수' returning member_id into m_s2;
    update members set auth_user_id = '00000000-0000-4000-8000-0000000000e1' where name = '당근' returning member_id into m_r1;
    update members set auth_user_id = '00000000-0000-4000-8000-0000000000f7' where name = '동글' returning member_id into m_h7;
    update members set auth_user_id = '00000000-0000-4000-8000-0000000000aa' where name = '따란' returning member_id into m_out;
    select member_id into m_momo from members where name = '모모';
    select event_id into ev from events where code = 'hogwart-2027';
    select team_id into tg from teams where event_id = ev and code = 'gryffindor';
    select team_id into ts from teams where event_id = ev and code = 'slytherin';
    select team_id into tr from teams where event_id = ev and code = 'ravenclaw';
    select team_id into th from teams where event_id = ev and code = 'hufflepuff';
    select item_id into it_dark from items where event_id = ev and name = '어둠의 가루';
    select item_id into it_stu from items where event_id = ev and name = '스투페파이';
    select item_id into it_lumos from items where event_id = ev and name = '루모스 맥시마';
    select item_id into it_compass from items where event_id = ev and name = '추적 나침반';
    select item_id into it_socks from items where event_id = ev and name = '도비의 자유 양말';
    select item_id into it_patronus from items where event_id = ev and name = '엑스펙토 패트로눔';
    select item_id into it_mandrake from items where event_id = ev and name = '맨드레이크 특효 회복약';
    sl := date_trunc('hour', now()) - interval '1 hour';

    -- ================= A. 로그인 · 계정 연결 · 역할 =================
    perform _t_as('stranger');
    res:=res||_t_ck('A1 미연결 로그인은 멤버 명단을 못 본다', (select count(*) from members) = 0, ((select count(*) from members))::text);
    res:=res||_t_ck('A2 가입 화면용 멤버 명단 함수는 없다', to_regprocedure('club.list_claimable_members()') is null, 'list_claimable_members 가 남아 있음');
    begin perform submit_activity(ev, 'transcribe'); res:=res||_t_no('A3 미연결 로그인은 활동 입력 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('A3 미연결 로그인은 활동 입력 불가',sqlerrm,'%승인된 멤버만%'); end;
    begin perform request_account('최미노'); res:=res||_t_no('A4 이미 연결된 멤버의 닉네임(최미노)으로는 신청 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('A4 이미 연결된 멤버의 닉네임(최미노)으로는 신청 불가',sqlerrm,'%이미 다른 멤버가 쓰는 닉네임%'); end;
    begin perform request_account('   '); res:=res||_t_no('N1 빈 닉네임 신청 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('N1 빈 닉네임 신청 불가',sqlerrm,'%닉네임을 적어주세요%'); end;
    begin perform request_account(repeat('가', 21)); res:=res||_t_no('N2 21자 닉네임 신청 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('N2 21자 닉네임 신청 불가',sqlerrm,'%20자까지%'); end;
    begin perform request_account('<b>모모</b>'); res:=res||_t_no('N3 꺾쇠가 든 닉네임 신청 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('N3 꺾쇠가 든 닉네임 신청 불가',sqlerrm,'%쓸 수 없는 문자%'); end;
    begin perform request_account(' 모모 ', null, '테스트'); res:=res||_t_ok('A5 닉네임 모모로 신청'); exception when others then res:=res||_t_no('A5 닉네임 모모로 신청',sqlerrm); end;
    res:=res||_t_ck('A6 내 계정 상태 = 대기', (my_account() -> 'request' ->> 'status') = 'pending' and my_account() -> 'member' = 'null'::jsonb, (my_account())::text);
    res:=res||_t_ck('N4 명단에 같은 이름이 있으면 관리자 화면용 힌트로 연결', (my_account() -> 'request' ->> 'requested_member_id')::bigint = m_momo and (my_account() -> 'request' ->> 'display_name') = '모모', (my_account())::text);
    begin perform update_my_name('모모2'); res:=res||_t_no('N5 승인 전에는 닉네임 수정 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('N5 승인 전에는 닉네임 수정 불가',sqlerrm,'%승인된 멤버만%'); end;
    perform _t_as('g1');
    begin perform decide_account('00000000-0000-4000-8000-00000000000b', true); res:=res||_t_no('A7 일반 멤버는 승인 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('A7 일반 멤버는 승인 불가',sqlerrm,'%member.manage%'); end;
    res:=res||_t_ck('A8 일반 멤버는 남의 신청을 못 본다', (select count(*) from account_requests) = 0, ((select count(*) from account_requests))::text);
    begin perform set_member_role(m_g2, 'admin'); res:=res||_t_no('A9 일반 멤버는 역할 변경 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('A9 일반 멤버는 역할 변경 불가',sqlerrm,'%role.manage%'); end;
    begin update members set role_code = 'admin' where member_id = m_g1; res:=res||_t_no('A10 멤버 테이블 직접 수정 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('A10 멤버 테이블 직접 수정 불가',sqlerrm,'%permission denied%'); end;
    perform _t_as('admin');
    begin perform decide_account('00000000-0000-4000-8000-00000000000b', true); res:=res||_t_ok('A11 관리자 승인 → 모모와 연결'); exception when others then res:=res||_t_no('A11 관리자 승인 → 모모와 연결',sqlerrm); end;
    begin perform set_member_role(m_admin, 'member'); res:=res||_t_no('A12 관리자 본인 역할 변경 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('A12 관리자 본인 역할 변경 불가',sqlerrm,'%본인 역할%'); end;
    begin perform set_member_role(m_h7, 'staff'); res:=res||_t_ok('A13 관리자가 동글을 운영진으로'); exception when others then res:=res||_t_no('A13 관리자가 동글을 운영진으로',sqlerrm); end;
    begin perform set_member_role(m_h7, 'member'); res:=res||_t_ok('A13b 운영진은 다시 멤버로'); exception when others then res:=res||_t_no('A13b 운영진은 다시 멤버로',sqlerrm); end;
    perform _t_as('stranger');
    res:=res||_t_ck('A14 승인 후 내 계정에 멤버 연결', (my_account() -> 'member' ->> 'name') = '모모', (my_account())::text);
    res:=res||_t_ck('A15 승인 후 멤버 명단 보임', (select count(*) from members) = 28, ((select count(*) from members))::text);
    begin perform request_account('누구'); res:=res||_t_no('A16 이미 연결된 계정은 다시 신청 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('A16 이미 연결된 계정은 다시 신청 불가',sqlerrm,'%이미 멤버와 연결%'); end;
    -- 닉네임 직접 입력 · 수정
    perform _t_as('newbie');
    begin perform request_account('  새   친구  '); res:=res||_t_ok('N6 명단에 없는 닉네임으로 신청'); exception when others then res:=res||_t_no('N6 명단에 없는 닉네임으로 신청',sqlerrm); end;
    res:=res||_t_ck('N7 닉네임 공백 정리 · 힌트 없음', (my_account() -> 'request' ->> 'display_name') = '새 친구' and (my_account() -> 'request' -> 'requested_member_id') = 'null'::jsonb, (my_account())::text);
    perform _t_as('admin');
    begin perform decide_account('00000000-0000-4000-8000-0000000000bb', true); res:=res||_t_ok('N8 관리자 승인 → 새 멤버 생성'); exception when others then res:=res||_t_no('N8 관리자 승인 → 새 멤버 생성',sqlerrm); end;
    res:=res||_t_ck('N9 새 멤버 이름 = 신청 닉네임', exists (select 1 from members where auth_user_id = '00000000-0000-4000-8000-0000000000bb' and name = '새 친구' and role_code = 'member'), 'members 에 새 친구 없음');
    begin perform upsert_member(m_g2, '최미노'); res:=res||_t_no('N10 관리자도 겹치는 닉네임으로 수정 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('N10 관리자도 겹치는 닉네임으로 수정 불가',sqlerrm,'%이미 다른 멤버가 쓰는 닉네임%'); end;
    perform _t_as('newbie');
    begin perform update_my_name('모모'); res:=res||_t_no('N11 남이 쓰는 닉네임으로 수정 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('N11 남이 쓰는 닉네임으로 수정 불가',sqlerrm,'%이미 다른 멤버가 쓰는 닉네임%'); end;
    begin perform update_my_name('<script>'); res:=res||_t_no('N12 꺾쇠가 든 닉네임으로 수정 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('N12 꺾쇠가 든 닉네임으로 수정 불가',sqlerrm,'%쓸 수 없는 문자%'); end;
    begin perform update_my_name(' 새친구2 '); res:=res||_t_ok('N13 내 닉네임 수정'); exception when others then res:=res||_t_no('N13 내 닉네임 수정',sqlerrm); end;
    res:=res||_t_ck('N13b 바뀐 닉네임이 내 계정에 보임', (my_account() -> 'member' ->> 'name') = '새친구2', (my_account())::text);
    perform _t_as('stranger');
    begin perform update_my_name('모모'); res:=res||_t_ok('N14 지금 쓰는 내 닉네임 그대로 저장 가능'); exception when others then res:=res||_t_no('N14 지금 쓰는 내 닉네임 그대로 저장 가능',sqlerrm); end;
    begin perform clean_member_name('x'); res:=res||_t_no('N15 닉네임 정리 함수는 직접 호출 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('N15 닉네임 정리 함수는 직접 호출 불가',sqlerrm,'%permission denied%'); end;
    perform _t_as(null);
    perform set_config('role', 'anon', true);
    begin perform update_my_name('누구'); res:=res||_t_no('N16 로그인 안 하면 닉네임 수정 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('N16 로그인 안 하면 닉네임 수정 불가',sqlerrm,'%permission denied%'); end;
    perform _t_as(null);

    -- ================= B. 참가자 · 캐릭터 설정 (관리자 직접 쓰기) =================
    perform _t_as('g1');
    begin insert into event_participants (event_id, member_id, team_id, team_seq) values (ev, m_g1, tg, 1); res:=res||_t_no('B1 일반 멤버는 참가자 추가 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('B1 일반 멤버는 참가자 추가 불가',sqlerrm,'%row-level security%'); end;
    perform _t_as('admin');
    begin insert into event_participants (event_id, member_id, team_id, team_seq, event_role) values (ev, m_g1, tg, 1, 'player'), (ev, m_g2, tg, 2, 'player'), (ev, m_g3, tg, 3, 'player'), (ev, m_s1, ts, 3, 'player'), (ev, m_s2, ts, 4, 'player'), (ev, m_r1, tr, 3, 'player'), (ev, m_h7, th, 7, 'manager'); res:=res||_t_ok('B2 관리자가 참가자 7명 배정'); exception when others then res:=res||_t_no('B2 관리자가 참가자 7명 배정',sqlerrm); end;
    res:=res||_t_ck('B3 참가자마다 지팡이 자동 생성', (select count(*) from characters where event_id = ev) = 7, ((select count(*) from characters where event_id = ev))::text);
    begin insert into event_participants (event_id, member_id, team_id, team_seq) values (ev, m_out, tg, 1); res:=res||_t_no('B4 같은 기숙사 같은 학년 중복 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('B4 같은 기숙사 같은 학년 중복 불가',sqlerrm,'%duplicate key%'); end;
    begin update characters set trait_a = 'mugunghwa', trait_b = 'unicorn' where event_id = ev and member_id = m_g3; update characters set trait_a = 'ash', trait_b = 'phoenix' where event_id = ev and member_id = m_s1; update characters set trait_a = 'willow', trait_b = 'dragon' where event_id = ev and member_id = m_g2; update characters set trait_b = 'veela' where event_id = ev and member_id = m_r1; update characters set trait_a = 'holly', trait_b = 'thestral' where event_id = ev and member_id = m_g1; res:=res||_t_ok('B5 지팡이 목재·심재 지정'); exception when others then res:=res||_t_no('B5 지팡이 목재·심재 지정',sqlerrm); end;
    begin perform adjust_coupons(ev, tg, 20, '테스트'); perform adjust_coupons(ev, ts, 20, '테스트'); perform adjust_coupons(ev, tr, 20, '테스트'); perform adjust_coupons(ev, th, 20, '테스트'); res:=res||_t_ok('B6 기숙사마다 쿠폰 +20 (관리자 조정)'); exception when others then res:=res||_t_no('B6 기숙사마다 쿠폰 +20 (관리자 조정)',sqlerrm); end;
    perform _t_as('h7');
    begin update event_participants set event_role = 'player' where event_id = ev and member_id = m_h7; res:=res||_t_no('B7 이벤트 관리자도 본인 이벤트 역할은 못 바꿈','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('B7 이벤트 관리자도 본인 이벤트 역할은 못 바꿈',sqlerrm,'%본인 이벤트 역할%'); end;
    begin update items set price = 7 where event_id = ev and item_id = it_socks; res:=res||_t_ok('B8 이벤트 관리자(동글)는 아이템 가격 수정 가능'); exception when others then res:=res||_t_no('B8 이벤트 관리자(동글)는 아이템 가격 수정 가능',sqlerrm); end;
    perform _t_as('outsider');
    begin perform submit_activity(ev, 'transcribe'); res:=res||_t_no('B9 참가자가 아닌 멤버는 활동 입력 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('B9 참가자가 아닌 멤버는 활동 입력 불가',sqlerrm,'%참가자가 아니에요%'); end;
    res:=res||_t_ck('B10 참가자가 아니어도 진행 중 이벤트는 볼 수 있음', (select count(*) from teams where event_id = ev) = 4, ((select count(*) from teams where event_id = ev))::text);

    -- ================= C. 활동 입력 (쿠폰) =================
    perform _t_as('g3');
    begin perform submit_activity(ev, 'transcribe', '테스트 필사'); res:=res||_t_ok('C1 필사 입력 +1'); exception when others then res:=res||_t_no('C1 필사 입력 +1',sqlerrm); end;
    res:=res||_t_ck('C2 그리핀도르 잔액 21', (select coupons from team_balances(ev) where team_id = tg) = 21, ((select coupons from team_balances(ev) where team_id = tg))::text);
    begin perform submit_activity(ev, 'transcribe'); res:=res||_t_no('C2b 필사는 하루 1번 (본인 입력)','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('C2b 필사는 하루 1번 (본인 입력)',sqlerrm,'%하루 1번%'); end;
    perform _t_as(null);
    update activity_types set daily_limit = null where event_id = ev and code = 'transcribe';  -- 아래 레벨업 테스트용
    perform _t_as('g3');
    begin perform submit_activity(ev, 'penalty_cup'); res:=res||_t_no('C3 참가자는 감점 직접 입력 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('C3 참가자는 감점 직접 입력 불가',sqlerrm,'%관리자만%'); end;
    begin perform submit_activity(ev, 'checkin'); res:=res||_t_no('C4 시스템 활동(프리덤) 직접 입력 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('C4 시스템 활동(프리덤) 직접 입력 불가',sqlerrm,'%입력할 수 없는%'); end;
    begin perform submit_activity(ev, 'hack_1000'); res:=res||_t_no('C5 없는 활동 코드','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('C5 없는 활동 코드',sqlerrm,'%입력할 수 없는%'); end;
    begin perform submit_activity(ev, 'transcribe', null, m_g1); res:=res||_t_no('C6 다른 사람 기록 대리 입력 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('C6 다른 사람 기록 대리 입력 불가',sqlerrm,'%관리자만%'); end;
    begin perform submit_activity(ev, 'bookbap'); res:=res||_t_ok('C7 책밥 첫 번째'); exception when others then res:=res||_t_no('C7 책밥 첫 번째',sqlerrm); end;
    begin perform submit_activity(ev, 'bookbap'); res:=res||_t_no('C8 책밥은 하루 1번','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('C8 책밥은 하루 1번',sqlerrm,'%하루 1번%'); end;
    begin insert into activity_logs (event_id, team_id, activity_code, coupon_delta) values (ev, tg, 'hack', 999); res:=res||_t_no('C9 장부 직접 insert 불가 (금액 위조 방지)','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('C9 장부 직접 insert 불가 (금액 위조 방지)',sqlerrm,'%permission denied%'); end;
    perform _t_as('h7');
    begin perform submit_activity(ev, 'penalty_cup', '컵', m_g1); res:=res||_t_ok('C10 이벤트 관리자가 감점 대리 입력 -5'); exception when others then res:=res||_t_no('C10 이벤트 관리자가 감점 대리 입력 -5',sqlerrm); end;
    res:=res||_t_ck('C11 감점 반영: 그리핀도르 21+2-5 = 18', (select coupons from team_balances(ev) where team_id = tg) = 18, ((select coupons from team_balances(ev) where team_id = tg))::text);

    -- ================= D. 상점 =================
    perform _t_as(null);
    update events set settings = jsonb_set(settings, '{shop,open_days}', to_jsonb(array[(extract(dow from now() at time zone 'Asia/Seoul')::int + 1) % 7])) where event_id = ev;
    perform _t_as('g3');
    begin perform buy_item(ev, it_socks); res:=res||_t_no('D1 여는 요일이 아니면 가게 휴무','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('D1 여는 요일이 아니면 가게 휴무',sqlerrm,'%쉬는 날%'); end;
    perform _t_as(null);
    update events set settings = jsonb_set(settings, '{shop,force_open}', 'true') where event_id = ev;
    perform _t_as('g3');
    begin inv := buy_item(ev, it_socks); res:=res||_t_ok('D2 강제 오픈 후 도비 양말 구매 (7)'); exception when others then res:=res||_t_no('D2 강제 오픈 후 도비 양말 구매 (7)',sqlerrm); end;
    res:=res||_t_ck('D3 잔액 18-7 = 11', (select coupons from team_balances(ev) where team_id = tg) = 11, ((select coupons from team_balances(ev) where team_id = tg))::text);
    begin perform buy_item(ev, it_patronus); res:=res||_t_ok('D4 3학년은 같은 달 여러 번 구매 가능'); exception when others then res:=res||_t_no('D4 3학년은 같은 달 여러 번 구매 가능',sqlerrm); end;
    begin perform buy_item(ev, (select item_id from items where event_id = ev and name = '속기 깃펜 군단')); res:=res||_t_no('D5 쿠폰 부족','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('D5 쿠폰 부족',sqlerrm,'%쿠폰이 부족%'); end;
    begin perform buy_item(ev, it_compass); res:=res||_t_no('D6 준비중 아이템 구매 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('D6 준비중 아이템 구매 불가',sqlerrm,'%판매 중이 아니%'); end;
    perform _t_as('g1');
    begin perform buy_item(ev, (select item_id from items where event_id = ev and name = '비명 지르는 요요')); res:=res||_t_ok('D7 1학년 첫 구매'); exception when others then res:=res||_t_no('D7 1학년 첫 구매',sqlerrm); end;
    begin perform buy_item(ev, (select item_id from items where event_id = ev and name = '비명 지르는 요요')); res:=res||_t_no('D8 1학년은 한 달 1번 (부모님 서명)','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('D8 1학년은 한 달 1번 (부모님 서명)',sqlerrm,'%한 달에 1번%'); end;
    perform _t_as('h7');
    begin update items set on_sale = true, price = 1 where event_id = ev and item_id = it_compass; res:=res||_t_ok('D9 관리자가 나침반 판매 시작 (가격 1, 1개 한정)'); exception when others then res:=res||_t_no('D9 관리자가 나침반 판매 시작 (가격 1, 1개 한정)',sqlerrm); end;
    perform _t_as('s1');
    begin perform buy_item(ev, it_compass); res:=res||_t_ok('D10 슬리데린이 나침반 구매'); exception when others then res:=res||_t_no('D10 슬리데린이 나침반 구매',sqlerrm); end;
    perform _t_as('r1');
    begin perform buy_item(ev, it_compass); res:=res||_t_no('D11 래번클로는 품절','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('D11 래번클로는 품절',sqlerrm,'%품절%'); end;
    perform _t_as('s1');
    res:=res||_t_ck('D12 슬리데린은 그리핀도르 구매 기록을 못 봄', (select count(*) from activity_logs where event_id = ev and team_id = tg and activity_code = 'purchase') = 0, ((select count(*) from activity_logs where event_id = ev and team_id = tg and activity_code = 'purchase'))::text);
    res:=res||_t_ck('D13 슬리데린은 그리핀도르 창고 소모품을 못 봄', (select count(*) from team_inventory where event_id = ev and team_id = tg) = 0, ((select count(*) from team_inventory where event_id = ev and team_id = tg))::text);
    res:=res||_t_ck('D14 그래도 잔액은 정확 (그리핀도르 11-3-1 = 7)', (select coupons from team_balances(ev) where team_id = tg) = 7, ((select coupons from team_balances(ev) where team_id = tg))::text);
    perform _t_as('g2');
    res:=res||_t_ck('D15 같은 기숙사원은 우리 창고가 보임 (3개)', (select count(*) from team_inventory where event_id = ev and team_id = tg) = 3, ((select count(*) from team_inventory where event_id = ev and team_id = tg))::text);
    begin insert into team_inventory (event_id, team_id, item_id) values (ev, tg, it_socks); res:=res||_t_no('D16 창고 직접 insert 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('D16 창고 직접 insert 불가',sqlerrm,'%permission denied%'); end;

    -- ================= E. 아이템 사용 · 효과 =================
    perform _t_as('s1');
    begin perform use_item(inv); res:=res||_t_no('E1 남의 기숙사 아이템 사용 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('E1 남의 기숙사 아이템 사용 불가',sqlerrm,'%우리 팀 아이템만%'); end;
    perform _t_as('s2');
    begin inv2 := buy_item(ev, it_dark); res:=res||_t_ok('E2 슬리데린 어둠의 가루 구매'); exception when others then res:=res||_t_no('E2 슬리데린 어둠의 가루 구매',sqlerrm); end;
    begin j := use_item(inv2); if (j ->> 'effects')::int <> 3 then raise exception 'effects=%', j; end if; res:=res||_t_ok('E3 어둠의 가루 사용 → 다른 3개 기숙사 1시간 봉인'); exception when others then res:=res||_t_no('E3 어둠의 가루 사용 → 다른 3개 기숙사 1시간 봉인',sqlerrm); end;
    begin perform use_item(inv2); res:=res||_t_no('E4 이미 쓴 아이템 재사용 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('E4 이미 쓴 아이템 재사용 불가',sqlerrm,'%이미 사용%'); end;
    perform _t_as('g1');
    res:=res||_t_ck('E5 그리핀도르 프리덤이 봉인됨', (check_in(ev, array[sl]) -> 0 ->> 'reason') like '%봉인%', (check_in(ev, array[sl]))::text);
    perform _t_as('h7');
    begin x := resolve_item_use(inv2, 'success'); if x <> 2 then raise exception 'bonus rows=%', x; end if; res:=res||_t_ok('E6 관리자 판정: 공격 성공 → 슬리데린 전원 기본마력 +1'); exception when others then res:=res||_t_no('E6 관리자 판정: 공격 성공 → 슬리데린 전원 기본마력 +1',sqlerrm); end;
    begin perform resolve_item_use(inv2, 'failed'); res:=res||_t_ok('E7 판정 변경(실패) → 보너스 취소'); exception when others then res:=res||_t_no('E7 판정 변경(실패) → 보너스 취소',sqlerrm); end;
    res:=res||_t_ck('E8 보너스 취소 확인', (select count(*) from activity_logs where inventory_id = inv2 and activity_code = 'bonus' and canceled_at is null) = 0, ((select count(*) from activity_logs where inventory_id = inv2 and activity_code = 'bonus' and canceled_at is null))::text);
    begin perform clear_effect(id) from participant_effects where event_id = ev and inventory_id = inv2; res:=res||_t_ok('E9 관리자가 봉인 효과 해제'); exception when others then res:=res||_t_no('E9 관리자가 봉인 효과 해제',sqlerrm); end;
    perform _t_as('s2');
    begin inv2 := buy_item(ev, it_stu); res:=res||_t_ok('E10 스투페파이 구매'); exception when others then res:=res||_t_no('E10 스투페파이 구매',sqlerrm); end;
    begin perform use_item(inv2, null, m_s1); res:=res||_t_no('E11 스투페파이는 우리 기숙사원에게 못 씀','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('E11 스투페파이는 우리 기숙사원에게 못 씀',sqlerrm,'%다른 팀 멤버%'); end;
    begin perform use_item(inv2, null, m_r1, '테스트'); res:=res||_t_ok('E12 스투페파이를 래번클로 당근에게'); exception when others then res:=res||_t_no('E12 스투페파이를 래번클로 당근에게',sqlerrm); end;
    perform _t_as('r1');
    res:=res||_t_ck('E13 래번클로는 자기를 겨냥한 아이템 기록을 봄', (select count(*) from team_inventory where id = inv2) = 1, ((select count(*) from team_inventory where id = inv2))::text);
    res:=res||_t_ck('E14 당근 프리덤 봉인', (check_in(ev, array[sl]) -> 0 ->> 'reason') like '%봉인%', (check_in(ev, array[sl]))::text);
    perform _t_as(null);
    update participant_effects set cleared_at = now() where event_id = ev;

    -- ================= F. 프리덤 =================
    perform _t_as('g1');
    res:=res||_t_ck('F1 혼자 참여 → 쿠폰 없음', (check_in(ev, array[sl]) -> 0 ->> 'rewarded')::int = 0, ('-')::text);
    perform _t_as('g3');
    res:=res||_t_ck('F2 같은 시간 2번째 → 쿠폰 +1', (check_in(ev, array[sl]) -> 0 ->> 'rewarded')::int = 1, ('-')::text);
    perform _t_as('g2');
    res:=res||_t_ck('F3 3번째는 추가 쿠폰 없음 (1번만)', (check_in(ev, array[sl]) -> 0 ->> 'rewarded')::int = 0, ('-')::text);
    res:=res||_t_ck('F4 같은 시간 다시 입력 → 이미 참여', (check_in(ev, array[sl]) -> 0 ->> 'reason') like '%이미%', ('-')::text);
    res:=res||_t_ck('F5 미래 시간 거부', (check_in(ev, array[date_trunc('hour', now()) + interval '1 hour']) -> 0 ->> 'reason') like '%오지 않은%', ('-')::text);
    res:=res||_t_ck('F6 정각이 아닌 시간 거부', (check_in(ev, array[sl + interval '17 minutes']) -> 0 ->> 'reason') like '%단위%', ('-')::text);
    res:=res||_t_ck('F7 48시간 지난 시간 거부', (check_in(ev, array[sl - interval '3 days']) -> 0 ->> 'reason') like '%지난 시간%', ('-')::text);
    begin perform check_in(ev, array[sl - interval '1 hour'], true); res:=res||_t_no('F8 불사조가 아니면 혼자 인정 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('F8 불사조가 아니면 혼자 인정 불가',sqlerrm,'%속성 보유자만%'); end;
    res:=res||_t_ck('F9 여러 시간 한 번에', jsonb_array_length(check_in(ev, array[sl - interval '2 hours', sl - interval '3 hours'])) = 2, ('-')::text);
    perform _t_as('s1');
    res:=res||_t_ck('F10 불사조 혼자 인정 1', (check_in(ev, array[sl], true) -> 0 ->> 'rewarded')::int = 1, ('-')::text);
    res:=res||_t_ck('F11 불사조 혼자 인정 2·3', (select count(*) from jsonb_array_elements(check_in(ev, array[sl - interval '1 hour', sl - interval '2 hours'], true)) e where (e ->> 'rewarded')::int = 1) = 2, ('-')::text);
    res:=res||_t_ck('F12 불사조 4번째는 거부 (월 3회)', (check_in(ev, array[sl - interval '3 hours'], true) -> 0 ->> 'reason') like '%모두 썼어요%', ('-')::text);
    perform _t_as('r1');
    begin inv2 := buy_item(ev, it_lumos); perform use_item(inv2); res:=res||_t_ok('F13 래번클로 루모스 맥시마 구매·사용'); exception when others then res:=res||_t_no('F13 래번클로 루모스 맥시마 구매·사용',sqlerrm); end;
    res:=res||_t_ck('F14 래번클로 1명 → 쿠폰 없음', (check_in(ev, array[sl - interval '4 hours']) -> 0 ->> 'rewarded')::int = 0, ('-')::text);
    perform _t_as(null);
    insert into event_participants (event_id, member_id, team_id, team_seq) values (ev, m_momo, tr, 4);
    perform _t_as('stranger');
    res:=res||_t_ck('F15 루모스 효과: 2명 모이면 쿠폰 2배(+2)', (check_in(ev, array[sl - interval '4 hours']) -> 0 ->> 'rewarded')::int = 2, ('-')::text);
    perform _t_as('g2');
    begin perform cancel_checkin((select id from checkins where event_id = ev and member_id = m_g2 and slot = sl)); res:=res||_t_ok('F16 본인 프리덤 30분 안 취소'); exception when others then res:=res||_t_no('F16 본인 프리덤 30분 안 취소',sqlerrm); end;
    perform _t_as('g3');
    begin perform cancel_checkin((select id from checkins where event_id = ev and member_id = m_g3 and slot = sl)); res:=res||_t_ok('F17 2명 아래로 떨어지면 쿠폰도 취소'); exception when others then res:=res||_t_no('F17 2명 아래로 떨어지면 쿠폰도 취소',sqlerrm); end;
    res:=res||_t_ck('F18 그 시간대 프리덤 쿠폰 취소 확인', (select count(*) from activity_logs where event_id = ev and team_id = tg and activity_code = 'checkin' and ref_key like '%:team:%' and canceled_at is null and ref_key like to_char(sl at time zone 'Asia/Seoul', 'YYYY-MM-DD"T"HH24:MI') || '%') = 0, ('-')::text);
    perform _t_as('g1');
    begin perform cancel_checkin((select id from checkins where event_id = ev and member_id = m_s1 limit 1)); res:=res||_t_no('F19 남의 프리덤 취소 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('F19 남의 프리덤 취소 불가',sqlerrm,'%본인 기록%'); end;

    -- ================= G. 미션 =================
    select mission_id into mid from missions where event_id = ev and type = 'sub' and code = 'twin-wand';
    perform _t_as('g3');
    begin perform claim_mission(ev, mid, null); res:=res||_t_no('G1 비활성 서브미션은 못 받음','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('G1 비활성 서브미션은 못 받음',sqlerrm,'%받을 수 없는%'); end;
    perform _t_as('h7');
    begin update missions set is_active = true where mission_id = mid; res:=res||_t_ok('G2 관리자가 쌍둥이 지팡이 활성화'); exception when others then res:=res||_t_no('G2 관리자가 쌍둥이 지팡이 활성화',sqlerrm); end;
    perform _t_as('g3');
    begin perform claim_mission(ev, mid, null, '테스트 책'); res:=res||_t_ok('G3 서브미션 보상: 기본마력 +2'); exception when others then res:=res||_t_no('G3 서브미션 보상: 기본마력 +2',sqlerrm); end;
    res:=res||_t_ck('G4 지팡이 기본마력 2', (select value from v_character_stats where event_id = ev and member_id = m_g3 and stat_code = 'mana') = 2, ((select value from v_character_stats where event_id = ev and member_id = m_g3 and stat_code = 'mana'))::text);
    select mission_id into mid2 from missions where event_id = ev and type = 'sub' and code = '44';
    perform _t_as('h7');
    begin update missions set is_active = true where mission_id = mid2; res:=res||_t_ok('G5 3월 서브미션 44 활성화 (능력치 직접 고름, 1번)'); exception when others then res:=res||_t_no('G5 3월 서브미션 44 활성화 (능력치 직접 고름, 1번)',sqlerrm); end;
    perform _t_as('g3');
    begin perform claim_mission(ev, mid2, null); res:=res||_t_no('G6 능력치를 안 고르면 거부','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('G6 능력치를 안 고르면 거부',sqlerrm,'%능력치를 골라%'); end;
    begin perform claim_mission(ev, mid2, 'speed'); res:=res||_t_ok('G7 영창 속도로 받기'); exception when others then res:=res||_t_no('G7 영창 속도로 받기',sqlerrm); end;
    begin perform claim_mission(ev, mid2, 'speed'); res:=res||_t_no('G8 같은 미션 두 번 불가 (1번)','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('G8 같은 미션 두 번 불가 (1번)',sqlerrm,'%이미 받은%'); end;
    select mission_id into mid from missions where event_id = ev and type = 'main' and code = 'main-01';
    begin perform claim_mission(ev, mid, null); res:=res||_t_no('G9 메인 미션은 참가자가 직접 못 받음','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('G9 메인 미션은 참가자가 직접 못 받음',sqlerrm,'%관리자가 지급%'); end;
    perform _t_as('h7');
    begin x := (select coupons from team_balances(ev) where team_id = tg); perform award_mission(ev, mid, tg); y := (select coupons from team_balances(ev) where team_id = tg); if y - x <> 10 then raise exception 'coupon diff=%', y - x; end if; res:=res||_t_ok('G10 관리자 메인 미션 지급 → 그리핀도르 쿠폰 +10'); exception when others then res:=res||_t_no('G10 관리자 메인 미션 지급 → 그리핀도르 쿠폰 +10',sqlerrm); end;
    begin perform award_mission(ev, mid, tg); res:=res||_t_no('G11 메인 미션 중복 지급 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('G11 메인 미션 중복 지급 불가',sqlerrm,'%이미 지급%'); end;
    begin insert into items (event_id, kind, name, effect_type) values (ev, 'badge', '테스트 증표', 'reward') returning item_id into it_cloak; perform grant_item(ev, tg, it_cloak, '테스트'); res:=res||_t_ok('G11b 관리자가 증표 지급'); exception when others then res:=res||_t_no('G11b 관리자가 증표 지급',sqlerrm); end;
    perform _t_as('s1');
    res:=res||_t_ck('G12 증표는 다른 기숙사도 봄', (select count(*) from team_inventory ti join items i on i.item_id = ti.item_id where ti.event_id = ev and ti.team_id = tg and i.kind = 'badge') = 1, ('-')::text);

    -- ================= H. 지팡이 능력 =================
    perform _t_as('g3');
    begin perform claim_ability(ev, 'trait_a', 'mugunghwa', 'A', 'mana'); res:=res||_t_ok('H1 무궁화 A (필사) +1'); exception when others then res:=res||_t_no('H1 무궁화 A (필사) +1',sqlerrm); end;
    begin perform claim_ability(ev, 'trait_a', 'mugunghwa', 'A', 'mana'); res:=res||_t_ok('H2 무궁화 A 두 번째'); exception when others then res:=res||_t_no('H2 무궁화 A 두 번째',sqlerrm); end;
    begin perform claim_ability(ev, 'trait_a', 'mugunghwa', 'A', 'mana'); res:=res||_t_no('H3 무궁화 A 세 번째는 월 2번 초과','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('H3 무궁화 A 세 번째는 월 2번 초과',sqlerrm,'%모두 받았어요%'); end;
    begin perform claim_ability(ev, 'trait_a', 'yew', 'B', 'mana'); res:=res||_t_no('H4 내 지팡이가 아닌 능력 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('H4 내 지팡이가 아닌 능력 불가',sqlerrm,'%내 지팡이 능력이 아니%'); end;
    begin perform claim_ability(ev, 'trait_b', 'unicorn', 'X', 'mana'); res:=res||_t_no('H5 운영진 처리 능력(면역 등)은 직접 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('H5 운영진 처리 능력(면역 등)은 직접 불가',sqlerrm,'%없는 능력%'); end;
    begin perform claim_ability(ev, 'trait_b', 'unicorn', 'A', 'curse'); perform claim_ability(ev, 'trait_b', 'unicorn', 'B', 'curse'); res:=res||_t_ok('H6 유니콘 A +2, B +2'); exception when others then res:=res||_t_no('H6 유니콘 A +2, B +2',sqlerrm); end;
    begin perform claim_ability(ev, 'trait_a', 'mugunghwa', 'B', 'luck'); res:=res||_t_ok('H7 무궁화 B +1 (합계 7)'); exception when others then res:=res||_t_no('H7 무궁화 B +1 (합계 7)',sqlerrm); end;
    begin perform claim_ability(ev, 'trait_a', 'mugunghwa', 'C', 'luck'); res:=res||_t_ok('H8 무궁화 C +1 (합계 8 = 상한)'); exception when others then res:=res||_t_no('H8 무궁화 C +1 (합계 8 = 상한)',sqlerrm); end;
    begin perform claim_ability(ev, 'trait_a', 'mugunghwa', 'B', 'luck'); res:=res||_t_no('H9 월 8점 상한 초과','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('H9 월 8점 상한 초과',sqlerrm,'%한 달 8점%'); end;
    res:=res||_t_ck('H10 서브미션 점수는 상한과 별개 (기본마력 2+1+1=4)', (select value from v_character_stats where event_id = ev and member_id = m_g3 and stat_code = 'mana') = 4, ((select value from v_character_stats where event_id = ev and member_id = m_g3 and stat_code = 'mana'))::text);
    perform _t_as('s1');
    begin perform claim_ability(ev, 'trait_a', 'mugunghwa', 'A', 'mana'); res:=res||_t_ok('H11 불사조 C 능력 빌리기: 무궁화 A'); exception when others then res:=res||_t_no('H11 불사조 C 능력 빌리기: 무궁화 A',sqlerrm); end;
    begin perform claim_ability(ev, 'trait_b', 'veela', 'A', 'mana'); res:=res||_t_no('H12 능력 빌리기는 월 1번','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('H12 능력 빌리기는 월 1번',sqlerrm,'%이미 썼어요%'); end;
    begin perform claim_ability(ev, 'trait_a', 'holly', 'B', 'mana'); res:=res||_t_no('H13 빌릴 수 없는 능력(호랑가시 B) 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('H13 빌릴 수 없는 능력(호랑가시 B) 불가',sqlerrm,'%내 지팡이 능력이 아니%'); end;
    perform _t_as('r1');
    begin perform claim_ability(ev, 'trait_b', 'veela', 'B', 'luck'); res:=res||_t_ok('H14 벨라 B 주사위 (0~3점)'); exception when others then res:=res||_t_no('H14 벨라 B 주사위 (0~3점)',sqlerrm); end;
    res:=res||_t_ck('H15 주사위 결과 0~3', (select (meta ->> 'dice')::int from activity_logs where event_id = ev and member_id = m_r1 and activity_code = 'ability' order by id desc limit 1) between 0 and 3, ('-')::text);
    perform _t_as('g2');
    begin x := (select coupons from team_balances(ev) where team_id = tg); perform claim_ability(ev, 'trait_b', 'dragon', 'A', null); y := (select coupons from team_balances(ev) where team_id = tg); if y - x <> 2 then raise exception 'coupon diff=%', y - x; end if; res:=res||_t_ok('H16 용 A: 기숙사 쿠폰 +2 (능력치 아님)'); exception when others then res:=res||_t_no('H16 용 A: 기숙사 쿠폰 +2 (능력치 아님)',sqlerrm); end;
    if extract(month from now() at time zone 'Asia/Seoul') between 1 and 5 then
        begin perform claim_ability(ev, 'trait_a', 'willow', 'A', 'mana'); res:=res||_t_ok('H17 버드나무 A는 1~5월에 점수 받음'); exception when others then res:=res||_t_no('H17 버드나무 A는 1~5월에 점수 받음',sqlerrm); end;
    else
        begin perform claim_ability(ev, 'trait_a', 'willow', 'A', 'mana'); res:=res||_t_no('H17 버드나무 A는 12월 점수 없음 (1~5월만)','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('H17 버드나무 A는 12월 점수 없음 (1~5월만)',sqlerrm,'%직접 받는 능력이 아니%'); end;
    end if;

    -- ================= I. 레벨업 =================
    perform _t_as('g3');
    begin for i in 1..9 loop perform submit_activity(ev, 'transcribe'); end loop; res:=res||_t_ok('I1 필사 9번 더 (총 10번)'); exception when others then res:=res||_t_no('I1 필사 9번 더 (총 10번)',sqlerrm); end;
    res:=res||_t_ck('I2 필사 10번 → Lv2 자동', (select level from characters where event_id = ev and member_id = m_g3) = 2, ((select level from characters where event_id = ev and member_id = m_g3))::text);
    res:=res||_t_ck('I3 레벨업 보너스 기본마력 +2 한 번만', (select count(*) from activity_logs where event_id = ev and member_id = m_g3 and activity_code = 'levelup') = 1, ('-')::text);
    perform _t_as('g2');
    begin for i in 1..8 loop perform submit_activity(ev, 'transcribe'); end loop; res:=res||_t_ok('I4 용의 심금: 필사 8번'); exception when others then res:=res||_t_no('I4 용의 심금: 필사 8번',sqlerrm); end;
    res:=res||_t_ck('I5 용의 심금은 8번에 Lv2', (select level from characters where event_id = ev and member_id = m_g2) = 2, ((select level from characters where event_id = ev and member_id = m_g2))::text);

    -- ================= J. 보드판 (체스판) =================
    perform _t_as('g1');
    begin perform capture_cell(ev, 'D4', (select mission_id from missions where event_id = ev and type = 'board' and code = '2')); res:=res||_t_no('J1 맞닿지 않은 칸 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('J1 맞닿지 않은 칸 불가',sqlerrm,'%맞닿은 칸만%'); end;
    begin perform capture_cell(ev, 'H8', (select mission_id from missions where event_id = ev and type = 'board' and code = '2')); res:=res||_t_no('J2 본진 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('J2 본진 불가',sqlerrm,'%본진%'); end;
    begin perform capture_cell(ev, 'C1'); res:=res||_t_no('J3 미션 없이 점령 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('J3 미션 없이 점령 불가',sqlerrm,'%미션을 골라%'); end;
    begin cap := capture_cell(ev, 'C1', (select mission_id from missions where event_id = ev and type = 'board' and code = '2'), '《테스트》'); res:=res||_t_ok('J4 C1 점령 (미션 2)'); exception when others then res:=res||_t_no('J4 C1 점령 (미션 2)',sqlerrm); end;
    begin perform capture_cell(ev, 'D1', (select mission_id from missions where event_id = ev and type = 'board' and code = '2')); res:=res||_t_no('J5 같은 미션 재사용 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('J5 같은 미션 재사용 불가',sqlerrm,'%이미 쓴 미션%'); end;
    begin perform capture_cell(ev, 'D2', (select mission_id from missions where event_id = ev and type = 'board' and code = '3')); res:=res||_t_ok('J6 C1을 발판으로 D2 점령 (미션 3)'); exception when others then res:=res||_t_no('J6 C1을 발판으로 D2 점령 (미션 3)',sqlerrm); end;
    begin perform capture_cell(ev, 'C1', (select mission_id from missions where event_id = ev and type = 'board' and code = '4')); res:=res||_t_no('J7 이미 우리 칸','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('J7 이미 우리 칸',sqlerrm,'%이미 우리 팀%'); end;
    begin perform capture_cell(ev, 'C2', mid2); res:=res||_t_no('J8 서브미션으로 점령 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('J8 서브미션으로 점령 불가',sqlerrm,'%보드판 미션이 아니%'); end;
    begin update board_cells set owner_team_id = tg where event_id = ev and coord = 'E5'; if not found then raise exception 'row-level security: 0 rows'; end if; res:=res||_t_no('J9 칸 직접 수정 불가 (참가자)','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('J9 칸 직접 수정 불가 (참가자)',sqlerrm,'%row-level security%'); end;
    perform _t_as('h7');
    begin perform cancel_capture((select id from board_captures where event_id = ev and coord = 'D2' and canceled_at is null)); res:=res||_t_ok('J11 관리자 점령 취소 → 원래 주인으로'); exception when others then res:=res||_t_no('J11 관리자 점령 취소 → 원래 주인으로',sqlerrm); end;
    res:=res||_t_ck('J12 D2 다시 빈칸', (select owner_team_id from board_cells where event_id = ev and coord = 'D2') is null, ('-')::text);

    -- ================= K. 장부 취소 =================
    perform _t_as('g3');
    begin perform cancel_log((select max(id) from activity_logs where event_id = ev and member_id = m_g3 and activity_code = 'transcribe')); res:=res||_t_ok('K1 본인 입력 30분 안 취소'); exception when others then res:=res||_t_no('K1 본인 입력 30분 안 취소',sqlerrm); end;
    begin perform cancel_log((select max(id) from activity_logs where event_id = ev and member_id = m_g2 and activity_code = 'transcribe')); res:=res||_t_no('K2 남의 기록 취소 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('K2 남의 기록 취소 불가',sqlerrm,'%본인이 입력한%'); end;
    begin perform cancel_log((select max(id) from activity_logs where event_id = ev and member_id = m_g3 and activity_code = 'purchase')); res:=res||_t_no('K3 구매는 본인이 취소 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('K3 구매는 본인이 취소 불가',sqlerrm,'%본인이 입력한%'); end;
    perform _t_as('h7');
    begin x := (select coupons from team_balances(ev) where team_id = tg); perform cancel_log((select max(id) from activity_logs where event_id = ev and member_id = m_g3 and activity_code = 'purchase')); y := (select coupons from team_balances(ev) where team_id = tg); if y - x <> 3 then raise exception 'refund=%', y - x; end if; res:=res||_t_ok('K4 관리자가 안 쓴 구매 취소 → 환불·창고에서 빠짐'); exception when others then res:=res||_t_no('K4 관리자가 안 쓴 구매 취소 → 환불·창고에서 빠짐',sqlerrm); end;
    begin perform cancel_log((select max(id) from activity_logs where event_id = ev and activity_code = 'purchase' and inventory_id = (select id from team_inventory where event_id = ev and item_id = it_dark limit 1))); res:=res||_t_no('K5 쓴 아이템 구매는 취소 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('K5 쓴 아이템 구매는 취소 불가',sqlerrm,'%이미 사용%'); end;

    -- ================= M. 보안 보강 =================
    perform _t_as('h7');
    begin delete from teams where event_id = ev and team_id = tg; if not found then raise exception 'blocked: 0 rows'; end if; res:=res||_t_no('M1 기록 있는 기숙사는 관리자도 삭제 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('M1 기록 있는 기숙사는 관리자도 삭제 불가',sqlerrm,'blocked%'); end;
    begin delete from items where event_id = ev and item_id = it_dark; if not found then raise exception 'blocked: 0 rows'; end if; res:=res||_t_no('M2 팔린 아이템은 삭제 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('M2 팔린 아이템은 삭제 불가',sqlerrm,'blocked%'); end;
    begin update items set image_url = 'javascript:alert(1)' where event_id = ev and item_id = it_dark; res:=res||_t_no('M3 이상한 이미지 주소 거부','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('M3 이상한 이미지 주소 거부',sqlerrm,'%items_image_url_safe%'); end;
    begin update items set image_url = 'https://example.com/a.png' where event_id = ev and item_id = it_dark; res:=res||_t_ok('M4 https 이미지 주소는 허용'); exception when others then res:=res||_t_no('M4 https 이미지 주소는 허용',sqlerrm); end;
    begin perform submit_activity(ev, 'bookbap', '대리 입력', m_g3); res:=res||_t_ok('M6 관리자 대리 입력은 하루 한도 밖'); exception when others then res:=res||_t_no('M6 관리자 대리 입력은 하루 한도 밖',sqlerrm); end;
    perform _t_as('g3');
    begin perform event_tz(ev); res:=res||_t_no('M5 내부 계산 함수 직접 호출 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('M5 내부 계산 함수 직접 호출 불가',sqlerrm,'%permission denied%'); end;

    -- ================= L. 이벤트 상태 · 익명 =================
    perform _t_as(null);
    update events set status = 'closed' where event_id = ev;
    perform _t_as('g3');
    begin perform submit_activity(ev, 'transcribe'); res:=res||_t_no('L1 종료된 이벤트는 입력 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('L1 종료된 이벤트는 입력 불가',sqlerrm,'%종료된 이벤트%'); end;
    res:=res||_t_ck('L2 종료돼도 기록은 보임', (select count(*) from activity_logs where event_id = ev) > 0, ('-')::text);
    perform _t_as(null);
    update events set status = 'draft' where event_id = ev;
    perform _t_as('g3');
    res:=res||_t_ck('L3 준비중(draft) 이벤트는 일반 멤버에게 안 보임', (select count(*) from events where event_id = ev) = 0, ('-')::text);
    perform _t_as('admin');
    res:=res||_t_ck('L4 관리자는 준비중 이벤트도 보임', (select count(*) from events where event_id = ev) = 1, ('-')::text);
    begin insert into events (code, name) values ('test-next', '다음 이벤트'); res:=res||_t_ok('L5 관리자는 새 이벤트를 만들 수 있음 (다음 이벤트 재사용)'); exception when others then res:=res||_t_no('L5 관리자는 새 이벤트를 만들 수 있음 (다음 이벤트 재사용)',sqlerrm); end;
    perform _t_as('g3');
    begin insert into events (code, name) values ('test-x', 'x'); res:=res||_t_no('L6 일반 멤버는 이벤트 생성 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('L6 일반 멤버는 이벤트 생성 불가',sqlerrm,'%row-level security%'); end;
    perform _t_as(null);
    perform set_config('request.jwt.claims', '', true);
    perform set_config('role', 'anon', true);
    begin perform count(*) from members; res:=res||_t_no('L7 비로그인(anon)은 테이블 접근 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('L7 비로그인(anon)은 테이블 접근 불가',sqlerrm,'%permission denied%'); end;
    begin perform team_balances(1); res:=res||_t_no('L8 비로그인(anon)은 함수 실행 불가','에러가 나야 하는데 성공'); exception when others then res:=res||_t_ex('L8 비로그인(anon)은 함수 실행 불가',sqlerrm,'%permission denied%'); end;
    perform _t_as(null);

    raise exception 'TEST_RESULTS %', jsonb_build_object(
        'total', jsonb_array_length(res),
        'failed', (select count(*) from jsonb_array_elements(res) e where not (e ->> 'ok')::boolean),
        'fails', (select coalesce(jsonb_agg(e), '[]'::jsonb) from jsonb_array_elements(res) e where not (e ->> 'ok')::boolean));
end $test$;

