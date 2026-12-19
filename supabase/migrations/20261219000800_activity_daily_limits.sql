-- =====================================================================
--  활동별 하루 한도 (2026-12-19, JJ 요청)
--   - 한도 값은 activity_types.daily_limit (null = 제한 없음), 관리실에서 바꿀 수 있음
--   - 본인이 직접 신고할 때만 한도 적용. 관리자가 다른 사람 기록을 대신 넣는 건 정정용이라 한도 밖
--   - 같은 사람이 동시에 여러 번 눌러도 한도를 넘지 않게 사람·활동 단위 잠금
-- =====================================================================
create or replace function public.submit_activity(p_event bigint, p_activity text, p_memo text default null, p_member bigint default null)
returns bigint
language plpgsql security definer set search_path = public as $$
declare
    me   bigint := public.my_member_id();
    who  bigint := coalesce(p_member, public.my_member_id());
    p    public.event_participants;
    a    public.activity_types%rowtype;
    used int;
    id   bigint;
begin
    if who is distinct from me and not public.is_event_manager(p_event) then
        raise exception '다른 사람 기록은 관리자만 입력할 수 있어요';
    end if;
    p := public.assert_player(p_event, who);

    select * into a from public.activity_types where event_id = p_event and code = p_activity;
    if not found or a.is_system then raise exception '입력할 수 없는 활동이에요'; end if;
    if not a.self_report and not public.is_event_manager(p_event) then raise exception '관리자만 입력하는 항목이에요'; end if;

    if a.daily_limit is not null and who = me then
        perform pg_advisory_xact_lock(hashtextextended('activity:' || p_event || ':' || who || ':' || p_activity, 0));
        select count(*) into used from public.activity_logs
         where event_id = p_event and member_id = who and activity_code = p_activity and canceled_at is null
           and created_at >= public.event_day_start(p_event);
        if used >= a.daily_limit then raise exception '「%」은(는) 하루 %번까지예요', a.label, a.daily_limit; end if;
    end if;

    insert into public.activity_logs (event_id, team_id, member_id, activity_code, coupon_delta, memo, created_by)
    values (p_event, p.team_id, who, p_activity, a.coupon_delta, nullif(btrim(p_memo), ''), me)
    returning activity_logs.id into id;

    perform public.refresh_level(p_event, who);
    return id;
end $$;
revoke execute on function public.submit_activity(bigint, text, text, bigint) from public, anon;
grant execute on function public.submit_activity(bigint, text, text, bigint) to authenticated;

-- 해리포터 이벤트 기본값 (아직 한도가 비어 있는 직접 신고 활동만)
update public.activity_types t
   set daily_limit = v.lim
  from public.events e,
       (values ('online_pro', 1), ('offline_pro', 1), ('review_short', 2), ('review_long', 2),
               ('photo', 1), ('transcribe', 1)) as v(code, lim)
 where e.code = 'hogwart-2027' and t.event_id = e.event_id and t.code = v.code and t.daily_limit is null;
