-- 2027 출석체크 쓰기를 서버(/api/attendance)로만
-- 브라우저 공개 키(anon)·로그인 사용자(authenticated)는 저장·면제권 사용 함수를 못 부르게 하고,
-- 서버 전용 키(service_role)만 부를 수 있게 함. 보기 함수(board/member/names)는 그대로 공개
-- ※ /api/attendance 가 실제로 저장되는 걸 확인한 다음에 적용

revoke execute on function club.attendance_save(int, text, int, text[], text[], text[], text[], boolean[])
    from public, anon, authenticated;
revoke execute on function club.attendance_use_exemption(text, text)
    from public, anon, authenticated;

grant execute on function club.attendance_save(int, text, int, text[], text[], text[], text[], boolean[])
    to service_role;
grant execute on function club.attendance_use_exemption(text, text)
    to service_role;
