-- 2027 출첵 저장·면제권 사용은 /api/attendance (TS) 가 테이블에 직접 씀 → PL/pgSQL 쓰기 함수 삭제
-- ※ 이 PR 이 머지돼 새 /api/attendance 가 배포된 다음에 적용 (먼저 지우면 배포 전 저장이 실패함)
-- 보기 함수(attendance_board / attendance_member / attendance_names / attendance_point)는 그대로 둠
drop function if exists club.attendance_save(int, text, int, text[], text[], text[], text[], boolean[]);
drop function if exists club.attendance_use_exemption(text, text);
