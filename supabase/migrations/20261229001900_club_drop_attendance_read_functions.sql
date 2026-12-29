-- 2027 출첵 보기도 /api/attendance (TS) 로 옮김 → SQL 보기 함수와 안 쓰는 점수 칸 삭제
-- ※ 이 PR 이 머지돼 새 /api/attendance 가 배포된 다음에 적용 (먼저 지우면 배포 전 출첵 페이지가 안 열림)
drop function if exists club.attendance_board(int);
drop function if exists club.attendance_member(int, text);
drop function if exists club.attendance_names();
drop function if exists club.attendance_point(bigint, smallint);
alter table club.attendance_items drop column if exists points;   -- 점수는 attendance_point_rules 로
