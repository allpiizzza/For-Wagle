-- =====================================================================
--  보안 점검 후 보강 (2026-12-19)
--   1. 내부 계산용 함수는 로그인 사용자가 직접 호출하지 못하게
--   2. 관리자 직접 삭제가 장부·창고·점령 기록을 같이 지우지 못하게
--   3. 새 멤버 승인 시 권한 있는 역할 부여는 role.manage 필요 (역할 이름 하드코딩 제거)
--   4. 이미지 주소는 https:// 또는 assets/ 로 시작하고 따옴표·공백 없는 값만
--   5. RLS 정책의 auth.uid() 를 행마다 다시 계산하지 않게 (성능)
-- =====================================================================

-- 1. 내부 계산용 함수 (RLS 정책에서 쓰지 않음, SECURITY DEFINER 함수 안에서만 사용)
revoke execute on function public.effect_active(bigint, text, bigint, bigint, timestamptz) from authenticated, public;
revoke execute on function public.event_tz(bigint) from authenticated, public;
revoke execute on function public.event_day_start(bigint, timestamptz) from authenticated, public;
revoke execute on function public.event_month_start(bigint, timestamptz) from authenticated, public;
revoke execute on function public.is_stat(bigint, text) from authenticated, public;

-- 2. 삭제 정책: 기록이 남아 있으면 삭제 불가 (이벤트 전체 삭제는 event.manage_all 이 events 에서)
drop policy if exists teams_mgr_delete on public.teams;
create policy teams_mgr_delete on public.teams for delete to authenticated
using (public.is_event_manager(event_id)
       and not exists (select 1 from public.activity_logs l where l.event_id = teams.event_id and l.team_id = teams.team_id)
       and not exists (select 1 from public.team_inventory i where i.event_id = teams.event_id and i.team_id = teams.team_id)
       and not exists (select 1 from public.checkins c where c.event_id = teams.event_id and c.team_id = teams.team_id)
       and not exists (select 1 from public.board_captures b where b.event_id = teams.event_id and b.team_id = teams.team_id));

drop policy if exists items_mgr_delete on public.items;
create policy items_mgr_delete on public.items for delete to authenticated
using (public.is_event_manager(event_id)
       and not exists (select 1 from public.team_inventory i where i.event_id = items.event_id and i.item_id = items.item_id));

drop policy if exists board_cells_mgr_delete on public.board_cells;
create policy board_cells_mgr_delete on public.board_cells for delete to authenticated
using (public.is_event_manager(event_id)
       and not exists (select 1 from public.board_captures b where b.event_id = board_cells.event_id and b.coord = board_cells.coord));

-- 3. 새 멤버 승인 시 역할 부여 검사
create or replace function public.decide_account(p_auth_user_id uuid, p_approve boolean,
                                      p_member_id bigint default null, p_new_name text default null,
                                      p_role_code text default 'member')
returns bigint
language plpgsql security definer set search_path = public as $$
declare
    req public.account_requests%rowtype;
    target bigint;
begin
    if not public.has_perm('member.manage') then raise exception '권한이 없어요 (member.manage)'; end if;
    select * into req from public.account_requests where auth_user_id = p_auth_user_id for update;
    if not found then raise exception '신청이 없어요'; end if;

    if not p_approve then
        update public.account_requests set status = 'rejected', decided_by = public.my_member_id(), decided_at = now()
         where auth_user_id = p_auth_user_id;
        return null;
    end if;

    if exists (select 1 from public.members where auth_user_id = p_auth_user_id) then
        raise exception '이미 다른 멤버와 연결된 계정이에요';
    end if;

    target := coalesce(p_member_id, req.requested_member_id);
    if target is not null then
        update public.members set auth_user_id = p_auth_user_id, updated_at = now()
         where member_id = target and auth_user_id is null
        returning member_id into target;
        if target is null then raise exception '그 멤버는 이미 다른 계정과 연결돼 있어요'; end if;
    else
        if coalesce(btrim(coalesce(p_new_name, req.display_name)), '') = '' then raise exception '새 멤버 이름이 필요해요'; end if;
        -- 권한이 하나라도 붙은 역할을 주려면 role.manage 필요
        if exists (select 1 from public.role_permissions rp where rp.role_code = coalesce(p_role_code, 'member'))
           and not public.has_perm('role.manage') then
            raise exception '권한이 없어요 (role.manage)';
        end if;
        insert into public.members (auth_user_id, name, role_code)
        values (p_auth_user_id, btrim(coalesce(p_new_name, req.display_name)), coalesce(p_role_code, 'member'))
        returning member_id into target;
    end if;

    update public.account_requests set status = 'approved', decided_by = public.my_member_id(), decided_at = now()
     where auth_user_id = p_auth_user_id;
    return target;
end $$;
revoke execute on function public.decide_account(uuid, boolean, bigint, text, text) from public, anon;
grant execute on function public.decide_account(uuid, boolean, bigint, text, text) to authenticated;

-- 4. 이미지 주소 형식
alter table public.items      add constraint items_image_url_safe      check (image_url  is null or image_url  ~ '^(https://|assets/)[^[:space:]''"\\<>()]*$');
alter table public.characters add constraint characters_image_url_safe check (image_url  is null or image_url  ~ '^(https://|assets/)[^[:space:]''"\\<>()]*$');
alter table public.members    add constraint members_avatar_url_safe   check (avatar_url is null or avatar_url ~ '^(https://|assets/)[^[:space:]''"\\<>()]*$');

-- 5. RLS 정책 성능
drop policy if exists members_read on public.members;
create policy members_read on public.members for select to authenticated
using (public.is_member() or auth_user_id = (select auth.uid()));

drop policy if exists account_requests_read on public.account_requests;
create policy account_requests_read on public.account_requests for select to authenticated
using (auth_user_id = (select auth.uid()) or public.has_perm('member.manage'));
