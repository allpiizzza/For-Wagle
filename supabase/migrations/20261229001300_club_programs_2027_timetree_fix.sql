-- 2027 온라인 프로그램을 타임트리 일정에 맞춤 (2026-12-29 JJ 확인)
-- 1) 4/18 오싹한 게 딱 좋아: 제목 "히든 픽처스" → "히든 픽쳐스"
-- 2) 자연과학 맛보기: 지능의 기원을 7/4, 7/18 두 번으로 ("지능의 기원 1", "지능의 기원 2")
-- 이미 seed 가 들어간 DB용. 새 DB는 seed/club_attendance_2027.sql 에 같은 내용이 반영돼 있어 여기서는 바뀌는 게 없음

-- 1) 제목
update club.program_sessions s set title = '히든 픽쳐스'
  from club.programs p
 where p.program_id = s.program_id and p.year = 2027
   and s.held_on = '2027-04-18' and s.title = '히든 픽처스';
update club.attendance_items set name = '히든 픽쳐스'
 where year = 2027 and month = 4 and category = 'online' and name = '히든 픽처스';

-- 2) 지능의 기원 1 (7/4) + 2 (7/18)
update club.program_sessions s set title = '지능의 기원 1'
  from club.programs p
 where p.program_id = s.program_id and p.year = 2027 and p.name = '자연과학 맛보기: 300~400번대 책장 사이'
   and s.held_on = '2027-07-04' and s.title = '지능의 기원';
update club.attendance_items set name = '지능의 기원 1'
 where year = 2027 and month = 7 and category = 'online' and name = '지능의 기원';

insert into club.program_sessions (program_id, held_on, title, short_title, author, pages, publisher)
select p.program_id, '2027-07-18', '지능의 기원 2', null, '맥스 베넷', 536, '더퀘스트'
  from club.programs p
 where p.year = 2027 and p.name = '자연과학 맛보기: 300~400번대 책장 사이'
on conflict (program_id, held_on, title) do nothing;

-- 새 회차의 온라인 프로 출첵 항목 (다른 회차와 같은 규칙: 그 달, 책 제목 그대로)
insert into club.attendance_items (year, month, category, name, session_id, sort_order)
select 2027, 7, 'online', s.title, s.session_id, 0
  from club.program_sessions s join club.programs p on p.program_id = s.program_id
 where p.year = 2027 and s.held_on = '2027-07-18' and s.title = '지능의 기원 2'
on conflict do nothing;

-- 7월 온라인 프로 항목 순서를 날짜순으로 다시 매김 (seed 와 같은 규칙)
update club.attendance_items i set sort_order = x.rn
  from (select i2.item_id,
               row_number() over (order by s.held_on, p.sort_order) as rn
          from club.attendance_items i2
          join club.program_sessions s on s.session_id = i2.session_id
          join club.programs p on p.program_id = s.program_id
         where i2.year = 2027 and i2.month = 7 and i2.category = 'online') x
 where x.item_id = i.item_id;
