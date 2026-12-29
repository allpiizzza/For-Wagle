-- =====================================================================
--  초기 데이터 : 2027 온라인 프로그램 + 출석체크 항목표
--  실행 순서 : migrations → seed/hogwart_2027.sql(멤버 명단) → 이 파일. 여러 번 실행해도 됨
--  프로그램 목록은 notice/2027program.html 의 PROGRAMS 에서 생성 (tools 없이 손으로 고쳐도 됨)
--  항목표는 2026 노션 출첵 DB 의 7~12월 옵션을 합친 것. 한 번만 쓴 장난 항목·특정 달 행사(캠프 등)는 뺌
--  점수는 맨 아래 "점수 규칙" (attendance_point_rules + rule_code). 2026-12-29 JJ가 정한 규칙
-- =====================================================================
begin;

insert into club.programs (year, name, host_name, host_member_id, sort_order)
select 2027, '그리스 고전', '임유월', (select member_id from club.members where name = '임유월'), 1
on conflict (year, name) do nothing;
insert into club.program_sessions (program_id, held_on, title, short_title, author, pages, publisher)
select p.program_id, v.held_on, v.title, v.short_title, v.author, v.pages, v.publisher
  from club.programs p cross join (values
    ('2027-01-10'::date, '일리아스 (~12권)', '일리아스 1', '호메로스', 424, '현대지성, 숲'),
    ('2027-02-14'::date, '일리아스 (~24권)', '일리아스 2', '호메로스', 424, '현대지성, 숲'),
    ('2027-04-11'::date, '오뒷세이아 (전반부 ~제12권)', '오뒷세이아 1', '호메로스', 336, '현대지성, 을유문화사, 숲'),
    ('2027-05-16'::date, '오뒷세이아 (후반부 ~제24권)', '오뒷세이아 2', '호메로스', 336, '현대지성, 을유문화사, 숲'),
    ('2027-10-10'::date, '오레스테이아 3부작', null, '아이스퀼로스', 272, '을유문화사')) v(held_on, title, short_title, author, pages, publisher)
 where p.year = 2027 and p.name = '그리스 고전'
on conflict (program_id, held_on, title) do nothing;
insert into club.programs (year, name, host_name, host_member_id, sort_order)
select 2027, '눈물을 마시는 새', '구마', (select member_id from club.members where name = '구마'), 2
on conflict (year, name) do nothing;
insert into club.program_sessions (program_id, held_on, title, short_title, author, pages, publisher)
select p.program_id, v.held_on, v.title, v.short_title, v.author, v.pages, v.publisher
  from club.programs p cross join (values
    ('2027-01-31'::date, '눈물을 마시는 새 1', null, '이영도', 581, '황금가지'),
    ('2027-02-28'::date, '눈물을 마시는 새 2', null, '이영도', 627, '황금가지'),
    ('2027-03-28'::date, '눈물을 마시는 새 3', null, '이영도', 474, '황금가지'),
    ('2027-04-25'::date, '눈물을 마시는 새 4', null, '이영도', 444, '황금가지')) v(held_on, title, short_title, author, pages, publisher)
 where p.year = 2027 and p.name = '눈물을 마시는 새'
on conflict (program_id, held_on, title) do nothing;
insert into club.programs (year, name, host_name, host_member_id, sort_order)
select 2027, '대하잡숴', '따란', (select member_id from club.members where name = '따란'), 3
on conflict (year, name) do nothing;
insert into club.program_sessions (program_id, held_on, title, short_title, author, pages, publisher)
select p.program_id, v.held_on, v.title, v.short_title, v.author, v.pages, v.publisher
  from club.programs p cross join (values
    ('2027-01-17'::date, '지리산 1', null, '이병주', 322, '한길사'),
    ('2027-02-21'::date, '지리산 2', null, '이병주', 343, '한길사'),
    ('2027-03-21'::date, '지리산 3', null, '이병주', 328, '한길사'),
    ('2027-04-18'::date, '지리산 4', null, '이병주', 358, '한길사'),
    ('2027-05-16'::date, '지리산 5', null, '이병주', 342, '한길사'),
    ('2027-06-20'::date, '지리산 6', null, '이병주', 339, '한길사'),
    ('2027-07-18'::date, '지리산 7', null, '이병주', 393, '한길사')) v(held_on, title, short_title, author, pages, publisher)
 where p.year = 2027 and p.name = '대하잡숴'
on conflict (program_id, held_on, title) do nothing;
insert into club.programs (year, name, host_name, host_member_id, sort_order)
select 2027, '롱롱죽겠지2027', '에스', (select member_id from club.members where name = '에스'), 4
on conflict (year, name) do nothing;
insert into club.program_sessions (program_id, held_on, title, short_title, author, pages, publisher)
select p.program_id, v.held_on, v.title, v.short_title, v.author, v.pages, v.publisher
  from club.programs p cross join (values
    ('2027-03-07'::date, '유리알 유희 1', null, '헤르만 헤세', 420, '민음사'),
    ('2027-03-21'::date, '유리알 유희 2', null, '헤르만 헤세', 353, '민음사'),
    ('2027-06-06'::date, '백년의 고독 1', null, '가브리엘 가르시아 마르케스', 297, '민음사'),
    ('2027-06-20'::date, '백년의 고독 2', null, '가브리엘 가르시아 마르케스', 331, '민음사'),
    ('2027-08-01'::date, '93년 (상)', null, '빅토르 위고', 288, '열린책들'),
    ('2027-08-15'::date, '93년 (하)', null, '빅토르 위고', 360, '열린책들'),
    ('2027-10-03'::date, '여인의 초상 (상)', null, '헨리 제임스', 520, '열린책들, 민음사'),
    ('2027-10-17'::date, '여인의 초상 (하)', null, '헨리 제임스', 544, '열린책들, 민음사')) v(held_on, title, short_title, author, pages, publisher)
 where p.year = 2027 and p.name = '롱롱죽겠지2027'
on conflict (program_id, held_on, title) do nothing;
insert into club.programs (year, name, host_name, host_member_id, sort_order)
select 2027, '벌거벗은한국사', '써니', (select member_id from club.members where name = '써니'), 5
on conflict (year, name) do nothing;
insert into club.program_sessions (program_id, held_on, title, short_title, author, pages, publisher)
select p.program_id, v.held_on, v.title, v.short_title, v.author, v.pages, v.publisher
  from club.programs p cross join (values
    ('2027-03-28'::date, '벌거벗은 한국사 : 고려편', '고려편', 'tvN STORY 〈벌거벗은 한국사〉 제작팀', 320, '프런트페이지'),
    ('2027-04-25'::date, '벌거벗은 한국사 : 조선편', '조선편', 'tvN STORY 〈벌거벗은 한국사〉 제작팀', 304, '프런트페이지'),
    ('2027-05-30'::date, '벌거벗은 한국사 : 근현대편', '근현대편', 'tvN STORY 〈벌거벗은 한국사〉 제작팀', 288, '프런트페이지'),
    ('2027-06-27'::date, '벌거벗은 한국사 : 인물편', '인물편', 'tvN STORY 〈벌거벗은 한국사〉 제작팀', 320, '프런트페이지'),
    ('2027-07-25'::date, '벌거벗은 한국사 : 사건편', '사건편', 'tvN STORY 〈벌거벗은 한국사〉 제작팀', 312, '프런트페이지'),
    ('2027-08-29'::date, '벌거벗은 한국사 : 권력편', '권력편', 'tvN STORY 〈벌거벗은 한국사〉 제작팀', 344, '프런트페이지'),
    ('2027-09-26'::date, '벌거벗은 한국사 : 영웅편', '영웅편', 'tvN STORY 〈벌거벗은 한국사〉 제작팀', 312, '프런트페이지')) v(held_on, title, short_title, author, pages, publisher)
 where p.year = 2027 and p.name = '벌거벗은한국사'
on conflict (program_id, held_on, title) do nothing;
insert into club.programs (year, name, host_name, host_member_id, sort_order)
select 2027, '사랑에빠진게죄는아니잖아', '수리', (select member_id from club.members where name = '수리'), 6
on conflict (year, name) do nothing;
insert into club.program_sessions (program_id, held_on, title, short_title, author, pages, publisher)
select p.program_id, v.held_on, v.title, v.short_title, v.author, v.pages, v.publisher
  from club.programs p cross join (values
    ('2027-02-14'::date, '데미지', null, '조세핀 하트', 268, '녹색광선'),
    ('2027-05-09'::date, '마담 보바리', null, '구스타브 플로베르', 557, '민음사, 문학동네, 열린책들'),
    ('2027-07-11'::date, '테레즈 라캥', null, '에밀 졸라', 360, '문학동네'),
    ('2027-09-12'::date, '위험한 관계', null, '쇼데를로 드 라클로', 560, '문학과지성사'),
    ('2027-12-12'::date, '피아노 치는 여자', null, '엘프리데 옐리네크', 400, '문학동네')) v(held_on, title, short_title, author, pages, publisher)
 where p.year = 2027 and p.name = '사랑에빠진게죄는아니잖아'
on conflict (program_id, held_on, title) do nothing;
insert into club.programs (year, name, host_name, host_member_id, sort_order)
select 2027, '오싹한 게 딱 좋아', '주니', (select member_id from club.members where name = '주니'), 7
on conflict (year, name) do nothing;
insert into club.program_sessions (program_id, held_on, title, short_title, author, pages, publisher)
select p.program_id, v.held_on, v.title, v.short_title, v.author, v.pages, v.publisher
  from club.programs p cross join (values
    ('2027-01-03'::date, '롱 워크', null, '스티븐 킹', 440, '황금가지'),
    ('2027-03-14'::date, '사일런트 페이션트', null, '알렉스 마이클리디스', 416, '해냄'),
    ('2027-04-18'::date, '히든 픽쳐스', null, '제이슨 르쿨락', 432, '문학수첩'),
    ('2027-08-01'::date, '우리는 언제나 성에 살았다', null, '셜리 잭슨', 324, '엘릭시르'),
    ('2027-11-14'::date, '폐허', null, '스콧 스미스', 532, '비채')) v(held_on, title, short_title, author, pages, publisher)
 where p.year = 2027 and p.name = '오싹한 게 딱 좋아'
on conflict (program_id, held_on, title) do nothing;
insert into club.programs (year, name, host_name, host_member_id, sort_order)
select 2027, '요즘 사회학', '모모', (select member_id from club.members where name = '모모'), 8
on conflict (year, name) do nothing;
insert into club.program_sessions (program_id, held_on, title, short_title, author, pages, publisher)
select p.program_id, v.held_on, v.title, v.short_title, v.author, v.pages, v.publisher
  from club.programs p cross join (values
    ('2027-02-21'::date, '무수면 사회', null, '김찬호', 300, '21세기북스'),
    ('2027-04-04'::date, '이 일에는 이름이 없다', null, '김희경', 256, '웨일북'),
    ('2027-08-22'::date, '혼자 죽는 사회', null, '송인주', 276, '김영사'),
    ('2027-11-21'::date, '예측된 미래', null, '모나 슬론', 320, '에코리브르')) v(held_on, title, short_title, author, pages, publisher)
 where p.year = 2027 and p.name = '요즘 사회학'
on conflict (program_id, held_on, title) do nothing;
insert into club.programs (year, name, host_name, host_member_id, sort_order)
select 2027, '은하수를여행하는히치하이커를위한 안내서', '난수', (select member_id from club.members where name = '난수'), 9
on conflict (year, name) do nothing;
insert into club.program_sessions (program_id, held_on, title, short_title, author, pages, publisher)
select p.program_id, v.held_on, v.title, v.short_title, v.author, v.pages, v.publisher
  from club.programs p cross join (values
    ('2027-05-30'::date, '은하수를 여행하는 히치하이커를 위한 안내서 1', '안내서 1', '더글러스 애덤스', 295, '책세상'),
    ('2027-06-27'::date, '은하수를 여행하는 히치하이커를 위한 안내서 2', '안내서 2', '더글러스 애덤스', 312, '책세상'),
    ('2027-07-25'::date, '은하수를 여행하는 히치하이커를 위한 안내서 3', '안내서 3', '더글러스 애덤스', 308, '책세상'),
    ('2027-08-29'::date, '은하수를 여행하는 히치하이커를 위한 안내서 4', '안내서 4', '더글러스 애덤스', 294, '책세상'),
    ('2027-09-26'::date, '은하수를 여행하는 히치하이커를 위한 안내서 5', '안내서 5', '더글러스 애덤스', 351, '책세상'),
    ('2027-10-31'::date, '은하수를 여행하는 히치하이커를 위한 안내서 6', '안내서 6', '더글러스 애덤스', 493, '책세상')) v(held_on, title, short_title, author, pages, publisher)
 where p.year = 2027 and p.name = '은하수를여행하는히치하이커를위한 안내서'
on conflict (program_id, held_on, title) do nothing;
insert into club.programs (year, name, host_name, host_member_id, sort_order)
select 2027, '이상한 사람들, 이상한 믿음들', '제임스', (select member_id from club.members where name = '제임스'), 10
on conflict (year, name) do nothing;
insert into club.program_sessions (program_id, held_on, title, short_title, author, pages, publisher)
select p.program_id, v.held_on, v.title, v.short_title, v.author, v.pages, v.publisher
  from club.programs p cross join (values
    ('2027-04-11'::date, '컬티시 : 광신의 언어학', null, '어맨다 몬텔', 344, '아르테'),
    ('2027-06-13'::date, '믿음의 탄생', null, '마이클 셔머', 501, '지식갤러리'),
    ('2027-08-15'::date, '과학이라는 헛소리', null, '박재용', 300, 'MID'),
    ('2027-10-24'::date, '그들의 생각을 바꾸는 방법', null, '데이비드 맥레이니', 444, '웅진지식하우스')) v(held_on, title, short_title, author, pages, publisher)
 where p.year = 2027 and p.name = '이상한 사람들, 이상한 믿음들'
on conflict (program_id, held_on, title) do nothing;
insert into club.programs (year, name, host_name, host_member_id, sort_order)
select 2027, '자연과학 맛보기: 300~400번대 책장 사이', '써니', (select member_id from club.members where name = '써니'), 11
on conflict (year, name) do nothing;
insert into club.program_sessions (program_id, held_on, title, short_title, author, pages, publisher)
select p.program_id, v.held_on, v.title, v.short_title, v.author, v.pages, v.publisher
  from club.programs p cross join (values
    ('2027-01-03'::date, '찬란한 멸종', null, '이정모', 352, '다산북스'),
    ('2027-04-04'::date, '수학이 생명의 언어라면', null, '김재경', 244, '동아시아'),
    ('2027-07-04'::date, '지능의 기원 1', null, '맥스 베넷', 536, '더퀘스트'),
    ('2027-07-18'::date, '지능의 기원 2', null, '맥스 베넷', 536, '더퀘스트'),
    ('2027-09-05'::date, '나는 풍요로웠고, 지구는 달라졌다', null, '호프 자런', 276, '김영사')) v(held_on, title, short_title, author, pages, publisher)
 where p.year = 2027 and p.name = '자연과학 맛보기: 300~400번대 책장 사이'
on conflict (program_id, held_on, title) do nothing;
insert into club.programs (year, name, host_name, host_member_id, sort_order)
select 2027, '중화권 첩보 추리 스릴러', '임유월', (select member_id from club.members where name = '임유월'), 12
on conflict (year, name) do nothing;
insert into club.program_sessions (program_id, held_on, title, short_title, author, pages, publisher)
select p.program_id, v.held_on, v.title, v.short_title, v.author, v.pages, v.publisher
  from club.programs p cross join (values
    ('2027-05-02'::date, '암호 해독자', null, '마이자', 424, '민음사'),
    ('2027-06-06'::date, '바츠먼의 변호인', null, '탕푸루이', 500, '글항아리'),
    ('2027-09-19'::date, '풍기농서', null, '마보융', 656, '알에이치코리아'),
    ('2027-12-19'::date, '마천대루', null, '천쉐', 484, '인플루엔셜')) v(held_on, title, short_title, author, pages, publisher)
 where p.year = 2027 and p.name = '중화권 첩보 추리 스릴러'
on conflict (program_id, held_on, title) do nothing;
insert into club.programs (year, name, host_name, host_member_id, sort_order)
select 2027, '해리포터', '동글', (select member_id from club.members where name = '동글'), 13
on conflict (year, name) do nothing;
insert into club.program_sessions (program_id, held_on, title, short_title, author, pages, publisher)
select p.program_id, v.held_on, v.title, v.short_title, v.author, v.pages, v.publisher
  from club.programs p cross join (values
    ('2027-01-31'::date, '해리포터와 불사조 기사단 3', null, 'J.K. 롤링', 288, '문학수첩'),
    ('2027-02-28'::date, '해리포터와 불사조 기사단 4', null, 'J.K. 롤링', 320, '문학수첩'),
    ('2027-03-28'::date, '해리포터와 불사조 기사단 5', null, 'J.K. 롤링', 288, '문학수첩'),
    ('2027-04-25'::date, '해리포터와 혼혈 왕자 1', null, 'J.K. 롤링', 256, '문학수첩'),
    ('2027-05-30'::date, '해리포터와 혼혈 왕자 2', null, 'J.K. 롤링', 272, '문학수첩'),
    ('2027-06-27'::date, '해리포터와 혼혈 왕자 3', null, 'J.K. 롤링', 248, '문학수첩'),
    ('2027-07-25'::date, '해리포터와 혼혈 왕자 4', null, 'J.K. 롤링', 224, '문학수첩'),
    ('2027-08-29'::date, '해리포터와 죽음의 성물 1', null, 'J.K. 롤링', 312, '문학수첩'),
    ('2027-09-26'::date, '해리포터와 죽음의 성물 2', null, 'J.K. 롤링', 288, '문학수첩'),
    ('2027-10-31'::date, '해리포터와 죽음의 성물 3', null, 'J.K. 롤링', 288, '문학수첩'),
    ('2027-11-28'::date, '해리포터와 죽음의 성물 4', null, 'J.K. 롤링', 296, '문학수첩'),
    ('2027-12-26'::date, '해리포터와 저주받은 아이 1, 2부', '저주받은 아이', 'J.K. 롤링', 496, '문학수첩')) v(held_on, title, short_title, author, pages, publisher)
 where p.year = 2027 and p.name = '해리포터'
on conflict (program_id, held_on, title) do nothing;
insert into club.programs (year, name, host_name, host_member_id, sort_order)
select 2027, '환대입문학', '영원', (select member_id from club.members where name = '영원'), 14
on conflict (year, name) do nothing;
insert into club.program_sessions (program_id, held_on, title, short_title, author, pages, publisher)
select p.program_id, v.held_on, v.title, v.short_title, v.author, v.pages, v.publisher
  from club.programs p cross join (values
    ('2027-01-17'::date, '손절사회', null, '이승연', 384, '어크로스'),
    ('2027-03-14'::date, '대성당', null, '레이먼드 카버', 348, '문학동네'),
    ('2027-05-02'::date, '타인의 고통', null, '수전 손택', 253, '이후'),
    ('2027-08-08'::date, '빌러비드', null, '토니 모리슨', 468, '문학동네'),
    ('2027-11-07'::date, '사람, 장소, 환대', null, '김현경', 297, '문학과지성사')) v(held_on, title, short_title, author, pages, publisher)
 where p.year = 2027 and p.name = '환대입문학'
on conflict (program_id, held_on, title) do nothing;

-- 온라인 프로 항목 = 그 달 회차 (이름은 책 제목)
insert into club.attendance_items (year, month, category, name, session_id, sort_order)
select 2027, extract(month from s.held_on)::smallint, 'online', s.title, s.session_id,
       row_number() over (partition by extract(month from s.held_on) order by s.held_on, p.sort_order)
  from club.program_sessions s join club.programs p on p.program_id = s.program_id
 where p.year = 2027
on conflict do nothing;

insert into club.attendance_items (year, month, category, name, sort_order)
select 2027, null, 'offline', v.name, v.ord from (values
    ('책밥1', 1), ('책밥2', 2), ('책밥3', 3), ('책밥4', 4), ('책밥5', 5), ('페이지', 6), ('일반토론', 7), ('와글시네마', 8), ('퇴책1', 9), ('퇴책2', 10), ('퇴책3', 11), ('퇴책4', 12), ('퇴책5', 13), ('비출첵모임1', 14), ('비출첵모임2', 15), ('비출첵모임3', 16), ('비출첵모임4', 17), ('온라인 책밥1', 18), ('온라인 책밥2', 19), ('온라인 책밥3', 20), ('온라인 책밥4', 21), ('온라인 퇴책1', 22), ('온라인 퇴책2', 23), ('온라인 퇴책3', 24), ('온라인 퇴책4', 25), ('체험판1', 26), ('휴식기', 27)) v(name, ord)
on conflict do nothing;
insert into club.attendance_items (year, month, category, name, sort_order)
select 2027, null, 'activity', v.name, v.ord from (values
    ('성실상', 1), ('ALL참석', 2), ('책추천 2명a', 3), ('책추천 2명b', 4), ('책추천 2명c', 5), ('책추천 3명a', 6), ('책추천 3명b', 7), ('책추천 3명c', 8), ('책추천 5명a', 9), ('책추천 5명b', 10), ('책추천 5명c', 11), ('책따봉 5개a', 12), ('책따봉 5개b', 13), ('책따봉 5개c', 14), ('책따봉 7개a', 15), ('책따봉 7개b', 16), ('책따봉 7개c', 17), ('책따봉 10개a', 18), ('책따봉 10개b', 19), ('책따봉 10개c', 20), ('독서기부 1등', 21), ('독서기부 2등', 22), ('독서기부 3등', 23), ('책 대여 지원 a', 24), ('책 대여 지원 b', 25), ('책 대여 지원 c', 26)) v(name, ord)
on conflict do nothing;
insert into club.attendance_items (year, month, category, name, sort_order)
select 2027, null, 'chongdae', v.name, v.ord from (values
    ('총대 1', 1), ('총대 2', 2), ('총대 3', 3)) v(name, ord)
on conflict do nothing;
insert into club.attendance_items (year, month, category, name, sort_order)
select 2027, null, 'penalty', v.name, v.ord from (values
    ('온라인프로 지각/결석 1', 1), ('온라인프로 지각/결석 2', 2), ('온라인프로 지각/결석 3', 3), ('오프라인 지각/결석 1', 4), ('오프라인 지각/결석 2', 5), ('오프라인 지각/결석 3', 6), ('두달에1회 오프 활동 미달', 7), ('두달에1회 온라인 활동 미달', 8), ('책목록 안올림', 9), ('책권수/책후기 미달', 10)) v(name, ord)
on conflict do nothing;

commit;


-- ---------------------------------------------------------------------
-- 점수 규칙 (migrations/20261229001800 과 같은 내용. 새 프로젝트에선 항목이 시드에서 들어오므로 여기서도 연결)
-- ---------------------------------------------------------------------
insert into club.attendance_point_rules (year, code, label, points, per_count, max_points, sort_order) values
    (2027, 'sincere',  '성실상',                             1, 1, null, 1),
    (2027, 'all',      '한 달 일정 ALL참석',                  3, 1, null, 2),
    (2027, 'rec2',     '책추천 2명',                          1, 1, null, 3),
    (2027, 'rec3',     '책추천 3명',                          2, 1, null, 4),
    (2027, 'rec5',     '책추천 5명',                          3, 1, null, 5),
    (2027, 'like5',    '책후기 따봉 5개',                     1, 1, null, 6),
    (2027, 'like7',    '책후기 따봉 7개',                     2, 1, null, 7),
    (2027, 'like10',   '책후기 따봉 10개',                    3, 1, null, 8),
    (2027, 'online',   '온라인 프로그램 1개',                 1, 1, 3,    9),
    (2027, 'insta',    '인스타그램 피드 5회 이상',            1, 1, 2,    10),
    (2027, 'sarak',    '와글 사락 피드 업로드',               1, 1, 3,    11),
    (2027, 'lend',     '책 대여 지원 2회',                    1, 2, 2,    12),
    (2027, 'offline',  '오프라인 모임 1개',                   1, 1, 3,    13),
    (2027, 'idea',     '모임·책밥 아이디어, 새 장소 채택',    2, 1, 4,    14)
on conflict (year, code) do update
    set label = excluded.label, points = excluded.points, per_count = excluded.per_count,
        max_points = excluded.max_points, sort_order = excluded.sort_order;

-- 새 항목 (활동, 매달). 이름 끝의 a/b/c 는 화면에서 한 줄로 묶임
insert into club.attendance_items (year, month, category, name, sort_order, rule_code) values
    (2027, null, 'activity', '인스타 피드 5회 a',      27, 'insta'),
    (2027, null, 'activity', '인스타 피드 5회 b',      28, 'insta'),
    (2027, null, 'activity', '와글 사락 피드 a',       29, 'sarak'),
    (2027, null, 'activity', '와글 사락 피드 b',       30, 'sarak'),
    (2027, null, 'activity', '와글 사락 피드 c',       31, 'sarak'),
    (2027, null, 'activity', '아이디어·장소 채택 a',   32, 'idea'),
    (2027, null, 'activity', '아이디어·장소 채택 b',   33, 'idea')
on conflict do nothing;

-- 기존 항목을 규칙에 연결
update club.attendance_items set rule_code = case
        when category = 'online' then 'online'
        when category = 'offline' and name !~ '^(체험판|휴식기)' then 'offline'
        when name = '성실상' then 'sincere'
        when name = 'ALL참석' then 'all'
        when name ~ '^책추천 2명' then 'rec2'
        when name ~ '^책추천 3명' then 'rec3'
        when name ~ '^책추천 5명' then 'rec5'
        when name ~ '^책따봉 5개' then 'like5'
        when name ~ '^책따봉 7개' then 'like7'
        when name ~ '^책따봉 10개' then 'like10'
        when name ~ '^책 대여 지원' then 'lend'
        when name ~ '^인스타 피드' then 'insta'
        when name ~ '^와글 사락 피드' then 'sarak'
        when name ~ '^아이디어·장소 채택' then 'idea'
        else null   -- 총대, 패널티, 독서기부, 체험판, 휴식기 = 0점
    end
 where year = 2027;

-- 점수 규칙 보완 (migrations/20261229001850 과 같은 내용)
insert into club.attendance_point_rules (year, code, label, points, per_count, max_points, sort_order) values
    (2027, 'pick', '토론 책 선정',   1,  1, null, 15),
    (2027, 'don1', '독서기부 1등',  10,  1, null, 16),
    (2027, 'don2', '독서기부 2등',   5,  1, null, 17),
    (2027, 'don3', '독서기부 3등',   3,  1, null, 18)
on conflict (year, code) do update
    set label = excluded.label, points = excluded.points, per_count = excluded.per_count,
        max_points = excluded.max_points, sort_order = excluded.sort_order;

insert into club.attendance_items (year, month, category, name, sort_order, rule_code) values
    (2027, null, 'activity', '책 대여 지원 d', 26, 'lend'),
    (2027, null, 'activity', '토론 책 선정',   34, 'pick')
on conflict do nothing;

update club.attendance_items set rule_code = case
        when name = '독서기부 1등' then 'don1'
        when name = '독서기부 2등' then 'don2'
        when name = '독서기부 3등' then 'don3'
        when name = '토론 책 선정' then 'pick'
        when name ~ '^책 대여 지원' then 'lend'
        else null   -- 퇴책, 온라인 퇴책, 온라인 책밥 = 0점
    end
 where year = 2027
   and (name ~ '^(독서기부|토론 책 선정|책 대여 지원)' or name ~ '^(퇴책|온라인 퇴책|온라인 책밥)');
