-- 면제권 출처에 'carried'(이전 해에서 넘어온 면제권) 추가
-- 2027 포인트 계산(memberPoint)은 그해 source='point' 만 세므로, 넘어온 면제권은 포인트에 영향 없음
alter table club.exemptions drop constraint if exists exemptions_source_check;
alter table club.exemptions add constraint exemptions_source_check
    check (source in ('point', 'received', 'carried'));
comment on table club.exemptions is '면제권. point=포인트 30점마다 자동 발급 / received=받은 면제권(생일 등) / carried=이전 해(노션)에서 넘어온 면제권. used_at 있으면 사용함';
