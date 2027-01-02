-- =====================================================================
--  온라인 프로그램 회차 ↔ 타임트리 일정 (2027-01-02 JJ)
--
--  · 규칙: 일요일 밤 8~10시(한국 시간)에 시작하는 타임트리 일정은 모두 온라인 프로그램.
--    타임트리 배치(scripts/timetree-sync/online_programs.py)가 회차 · 출첵 항목을 만들고 고칩니다.
--  · 회차마다 총대가 다를 수 있어 회차에도 총대 칸을 둡니다 (비면 프로그램 총대).
--  · 로직은 배치 코드에 있고, 여기에는 칸 · 제약 · 권한만 있습니다.
-- =====================================================================

alter table club.program_sessions
    add column host_member_id bigint references club.members(member_id) on delete set null,
    add column host_name      text,
    add column timetree_uid   text references club.schedules(timetree_uid) on delete set null,
    add column timetree_title text;
comment on column club.program_sessions.host_member_id is '이 회차 총대 (비면 프로그램 총대)';
comment on column club.program_sessions.host_name is '이 회차 총대 닉네임 (타임트리 메모 "총대: 닉네임" 줄에서, 멤버와 연결 전에도 표시용)';
comment on column club.program_sessions.timetree_uid is '이 회차를 만든 타임트리 일정 (null = 손으로 넣은 회차)';
comment on column club.program_sessions.timetree_title is '마지막으로 본 타임트리 일정 제목 (제목을 타임트리에서 바꿨는지 알려고)';
create unique index program_sessions_timetree on club.program_sessions (timetree_uid, held_on)
    where timetree_uid is not null;

-- 1/24 자유돕서: 프로그램 이름이 "자유돕서", 이번 책이 "아저씨의 꿈", 총대 최미노 (JJ 2027-01-02)
-- (처음에 프로그램 "아저씨의꿈", 회차 "자유돕서"로 거꾸로 들어갔던 것을 바로잡음)
update club.programs
   set name = '자유돕서', host_member_id = null, host_name = null
 where year = 2027 and name = '아저씨의꿈'
   and not exists (select 1 from club.programs where year = 2027 and name = '자유돕서');
update club.program_sessions s
   set title = '아저씨의 꿈', host_name = '최미노',
       host_member_id = (select m.member_id from club.members m where m.nickname = '최미노' or m.name = '최미노' order by m.member_id limit 1)
  from club.programs p
 where p.program_id = s.program_id and p.year = 2027 and p.name = '자유돕서'
   and s.held_on = '2027-01-24' and s.title = '자유돕서';
update club.attendance_items i
   set name = '아저씨의 꿈'
  from club.program_sessions s
 where s.session_id = i.session_id and s.held_on = '2027-01-24' and s.title = '아저씨의 꿈' and i.name = '자유돕서';

-- ---------------------------------------------------------------------
-- 동기화 계정: 온라인 프로그램 회차 · 출첵 항목도 쓰게 (출첵 기록은 읽기만)
-- ---------------------------------------------------------------------
grant select, insert, update, delete on club.programs, club.program_sessions, club.attendance_items to timetree_sync;
grant select on club.attendance_records, club.members to timetree_sync;

create policy programs_sync_all on club.programs
    for all to timetree_sync using (true) with check (true);
create policy program_sessions_sync_all on club.program_sessions
    for all to timetree_sync using (true) with check (true);
create policy attendance_items_sync_all on club.attendance_items
    for all to timetree_sync using (true) with check (true);
create policy attendance_records_sync_read on club.attendance_records
    for select to timetree_sync using (true);
create policy members_sync_read on club.members
    for select to timetree_sync using (true);
