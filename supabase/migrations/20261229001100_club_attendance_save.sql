-- =====================================================================
--  와글 공용 DB · 11. 출석체크 저장 (2027년부터, 이름 골라 입력)
--
--  2026-12-29 JJ 결정: 2027 출첵도 지금(노션)처럼 로그인 없이 이름을 골라 입력한다.
--  → 저장 · 면제권 사용 함수를 anon 에게도 연다. 누구나 아무 이름으로 고칠 수 있는 건 노션 때와 같다
--    (테이블 직접 쓰기는 막혀 있고, 이 함수들만 항목표에 있는 값으로 쓸 수 있음)
--
--  attendance_save           : 한 사람의 한 달 기록을 보낸 상태 그대로 덮어씀 (끄면 삭제). 노션 API 의 POST 와 같음
--                              저장 후 포인트가 30점 이상이면 30점마다 "YYYY 포인트 면제권 N" 자동 발급
--  attendance_use_exemption  : 면제권 사용 (used_at 기록 = 노션의 "사용했어요 면제권"으로 옮김)
-- =====================================================================

create function club.attendance_save(p_year int, p_name text, p_month int,
                                     p_offline text[], p_online text[], p_activity text[], p_penalty text[],
                                     p_chongdae boolean[])
returns jsonb
language plpgsql security definer set search_path = club, extensions as $$
declare
    mid     bigint;
    cat     text;
    vals    text[];
    bad     text[];
    pt      numeric;
    cnt     int;
    have    int;
    maxno   int;
    issued  text[] := '{}';
    i       int;
begin
    select member_id into mid from club.members where name = btrim(p_name) and status = 'active';
    if mid is null then raise exception '출석체크 명단에 없는 이름이에요'; end if;
    if p_year < 2027 then raise exception '2026년 기록은 노션에서 저장해요'; end if;
    if p_month is null or p_month not between 1 and 12 then raise exception '1~12월 중에서 골라주세요'; end if;
    if not exists (select 1 from club.attendance_items where year = p_year and (month = p_month or month is null)) then
        raise exception '%년 %월은 아직 기록할 수 없어요', p_year, p_month;
    end if;

    perform pg_advisory_xact_lock(hashtextextended('attendance:' || mid || ':' || p_year, 0));

    foreach cat in array array['offline', 'online', 'activity', 'penalty'] loop
        vals := case cat when 'offline' then p_offline when 'online' then p_online
                         when 'activity' then p_activity else p_penalty end;
        continue when vals is null;   -- 보내지 않은 칸은 그대로 둠
        select array_agg(v) into bad from unnest(vals) v
         where not exists (select 1 from club.attendance_items i
                            where i.year = p_year and i.category = cat and i.name = v and i.is_active
                              and (i.month = p_month or i.month is null));
        if bad is not null then raise exception '항목표에 없는 값이에요: %', array_to_string(bad, ', '); end if;

        delete from club.attendance_records r using club.attendance_items i
         where r.item_id = i.item_id and r.member_id = mid and r.year = p_year and r.month = p_month and i.category = cat;
        insert into club.attendance_records (member_id, item_id, year, month)
        select distinct mid, i.item_id, p_year, p_month
          from club.attendance_items i
         where i.year = p_year and i.category = cat and i.name = any (vals) and (i.month = p_month or i.month is null)
        on conflict do nothing;
    end loop;

    if p_chongdae is not null then
        delete from club.attendance_records r using club.attendance_items i
         where r.item_id = i.item_id and r.member_id = mid and r.year = p_year and r.month = p_month and i.category = 'chongdae';
        insert into club.attendance_records (member_id, item_id, year, month)
        select mid, x.item_id, p_year, p_month
          from (select i.item_id, row_number() over (order by i.sort_order, i.name) as n
                  from club.attendance_items i
                 where i.year = p_year and i.category = 'chongdae' and i.is_active and (i.month = p_month or i.month is null)) x
         where coalesce(p_chongdae[x.n], false);
    end if;

    -- 30점마다 포인트 면제권 자동 발급 (포인트 = 합계 - 30 × 발급 수 이므로 발급하면 다시 30점 아래로)
    pt := club.attendance_point(mid, p_year::smallint);
    cnt := floor(pt / 30)::int;
    if cnt > 0 then
        select coalesce(max((regexp_match(name, '^' || p_year || ' 포인트 면제권 (\d+)$'))[1]::int), 0) into maxno
          from club.exemptions where member_id = mid and year = p_year and source = 'point';
        for i in 1..cnt loop
            insert into club.exemptions (member_id, year, name, source)
            values (mid, p_year, p_year || ' 포인트 면제권 ' || (maxno + i), 'point');
            issued := issued || (p_year || ' 포인트 면제권 ' || (maxno + i));
        end loop;
    end if;

    return club.attendance_member(p_year, p_name) || jsonb_build_object('month', p_month, 'issued', to_jsonb(issued));
end $$;

create function club.attendance_use_exemption(p_name text, p_ticket text)
returns jsonb
language plpgsql security definer set search_path = club, extensions as $$
declare
    mid bigint;
    yr  smallint;
begin
    select member_id into mid from club.members where name = btrim(p_name) and status = 'active';
    if mid is null then raise exception '출석체크 명단에 없는 이름이에요'; end if;
    update club.exemptions set used_at = now()
     where member_id = mid and name = p_ticket and used_at is null
    returning year into yr;
    if yr is null then raise exception '''%''은(는) 이미 사용했거나 없는 면제권이에요. 새로고침해주세요', p_ticket; end if;
    return club.attendance_member(greatest(yr, 2027), p_name);
end $$;

-- 보기 함수는 이제 저장도 되는 화면이라 readonly=false 로 돌려줌
create or replace function club.attendance_member(p_year int, p_name text) returns jsonb
language plpgsql stable security definer set search_path = club, extensions as $$
declare
    mid  bigint;
    ms   smallint[];
    out  jsonb := '{}'::jsonb;
    mo   smallint;
    cat  text;
    month_j jsonb;
begin
    select member_id into mid from club.members where name = btrim(p_name);
    if mid is null then raise exception '출석체크 명단에 없는 이름이에요'; end if;
    select coalesce(array_agg(distinct month order by month), '{}') into ms
      from club.attendance_items where year = p_year and month is not null;
    foreach mo in array ms loop
        month_j := '{}'::jsonb;
        foreach cat in array array['offline', 'online', 'activity', 'penalty'] loop
            month_j := month_j || jsonb_build_object(cat, (
                select case when count(*) = 0 then null else jsonb_build_object(
                    'options',  jsonb_agg(i.name order by i.sort_order, i.name),
                    'selected', coalesce(jsonb_agg(i.name order by i.sort_order, i.name)
                                         filter (where exists (select 1 from club.attendance_records r where r.item_id = i.item_id
                                                                 and r.member_id = mid and r.year = p_year and r.month = mo)), '[]')) end
                  from club.attendance_items i
                 where i.year = p_year and i.category = cat and i.is_active and (i.month = mo or i.month is null)));
        end loop;
        month_j := month_j || jsonb_build_object('chongdae', (
            select coalesce(jsonb_agg(exists (select 1 from club.attendance_records r where r.item_id = i.item_id
                                               and r.member_id = mid and r.year = p_year and r.month = mo) order by i.sort_order, i.name), '[]')
              from club.attendance_items i
             where i.year = p_year and i.category = 'chongdae' and i.is_active and (i.month = mo or i.month is null)));
        out := out || jsonb_build_object(mo::text, month_j);
    end loop;
    return jsonb_build_object(
        'year', p_year, 'name', btrim(p_name), 'readonly', false,
        'point', club.attendance_point(mid, p_year::smallint),
        'months', out,
        'exemptions', jsonb_build_object(
            'owned', coalesce((select jsonb_agg(jsonb_build_object('name', e.name, 'from', e.source) order by e.year, e.name)
                                 from club.exemptions e where e.member_id = mid and e.used_at is null), '[]'),
            'used',  coalesce((select jsonb_agg(e.name order by e.used_at) from club.exemptions e
                                where e.member_id = mid and e.used_at is not null), '[]')));
end $$;

revoke execute on function club.attendance_save(int, text, int, text[], text[], text[], text[], boolean[]),
    club.attendance_use_exemption(text, text) from public;
grant execute on function club.attendance_save(int, text, int, text[], text[], text[], text[], boolean[]),
    club.attendance_use_exemption(text, text) to anon, authenticated;
