-- 멤버 3명 추가: 무난, 또랭, 코무 (노션 와글러 명단에 있고 DB에 없던 이름)
-- 다른 멤버와 같은 방식(name 에 닉네임, 역할 member, 상태 active). 여러 번 돌려도 안전.
insert into club.members (name)
select n from unnest(array['무난', '또랭', '코무']) as n
on conflict (name) do nothing;
