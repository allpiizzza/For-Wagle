-- 2027 출첵 저장 규칙을 /api/attendance (TS) 로 옮기면서 DB 에는 제약만 둠
-- 포인트 면제권 이름은 "YYYY 포인트 면제권 N" 모양으로만. 번호가 정해진 모양이라
-- 동시에 두 번 저장돼도 같은 이름이 되고, 기존 unique(member_id, name) 가 두 번째를 막음
alter table club.exemptions
    add constraint exemptions_point_name_chk
    check (source <> 'point' or name ~ ('^' || year::text || ' 포인트 면제권 [1-9][0-9]*$'));
