-- 멤버 '이리' 삭제 (노션 와글러 명단에 없음, 2026-12-29 JJ 요청)
-- 연결된 로그인 계정이 없고 출첵·이벤트 기록도 없음을 확인한 뒤 삭제. 여러 번 돌려도 안전.
delete from club.members where name = '이리' and auth_user_id is null;
