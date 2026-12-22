-- =====================================================================
--  가입은 닉네임 직접 입력 · 본인 닉네임 수정
--   - 가입 화면에서 멤버 명단을 보여주지 않는다 (list_claimable_members 삭제)
--   - request_account: 닉네임만 받는다. 명단에 같은 이름의 미연결 멤버가 있으면
--     관리자 화면에서 그 멤버가 미리 골라지도록 requested_member_id 에 힌트로 넣는다
--   - decide_account: 새 멤버로 승인할 때 같은 이름의 미연결 멤버가 있으면 그 멤버에 연결
--   - update_my_name: 승인된 멤버가 자기 닉네임(members.name)을 바꾼다
--   - 닉네임 규칙(clean_member_name): 앞뒤 공백 제거·연속 공백 1칸, 1~20자, 제어문자·< > 금지
-- =====================================================================

create or replace function public.clean_member_name(p text)
returns text
language plpgsql immutable set search_path = public as $$
declare v text := regexp_replace(btrim(coalesce(p, '')), '[[:space:]]+', ' ', 'g');
begin
    if v = '' then raise exception '닉네임을 적어주세요'; end if;
    if char_length(v) > 20 then raise exception '닉네임은 20자까지 쓸 수 있어요'; end if;
    if v ~ '[[:cntrl:]<>]' then raise exception '닉네임에 쓸 수 없는 문자가 있어요'; end if;
    return v;
end $$;
revoke execute on function public.clean_member_name(text) from public, anon, authenticated;

drop function if exists public.list_claimable_members();

-- 신청: p_member_id 는 예전 화면 호환용으로 받기만 하고 쓰지 않는다
create or replace function public.request_account(p_display_name text, p_member_id bigint default null, p_note text default null)
returns void
language plpgsql security definer set search_path = public as $$
declare v text; hint bigint;
begin
    if auth.uid() is null then raise exception '로그인이 필요해요'; end if;
    if exists (select 1 from public.members where auth_user_id = auth.uid()) then
        raise exception '이미 멤버와 연결된 계정이에요';
    end if;
    v := public.clean_member_name(p_display_name);
    if exists (select 1 from public.members where name = v and auth_user_id is not null) then
        raise exception '이미 다른 멤버가 쓰는 닉네임이에요';
    end if;
    select member_id into hint from public.members where name = v and auth_user_id is null;

    insert into public.account_requests (auth_user_id, email, display_name, requested_member_id, note)
    values (auth.uid(), auth.jwt() ->> 'email', v, hint, left(p_note, 200))
    on conflict (auth_user_id) do update
       set display_name = excluded.display_name, requested_member_id = excluded.requested_member_id,
           note = excluded.note, email = excluded.email,
           status = 'pending', decided_by = null, decided_at = null, created_at = now();
end $$;

create or replace function public.decide_account(p_auth_user_id uuid, p_approve boolean,
                                      p_member_id bigint default null, p_new_name text default null,
                                      p_role_code text default 'member')
returns bigint
language plpgsql security definer set search_path = public as $$
declare
    req public.account_requests%rowtype;
    target bigint;
    v text;
    same public.members%rowtype;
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

    target := p_member_id;
    if target is null then
        v := public.clean_member_name(coalesce(p_new_name, req.display_name));
        select * into same from public.members where name = v;
        if found then
            if same.auth_user_id is not null then raise exception '그 닉네임은 이미 다른 멤버가 쓰고 있어요'; end if;
            target := same.member_id;     -- 명단에 같은 이름이 있으면 그 멤버에 연결
        end if;
    end if;

    if target is not null then
        update public.members set auth_user_id = p_auth_user_id, updated_at = now()
         where member_id = target and auth_user_id is null
        returning member_id into target;
        if target is null then raise exception '그 멤버는 이미 다른 계정과 연결돼 있어요'; end if;
    else
        -- 권한이 하나라도 붙은 역할을 주려면 role.manage 필요
        if exists (select 1 from public.role_permissions rp where rp.role_code = coalesce(p_role_code, 'member'))
           and not public.has_perm('role.manage') then
            raise exception '권한이 없어요 (role.manage)';
        end if;
        insert into public.members (auth_user_id, name, role_code)
        values (p_auth_user_id, v, coalesce(p_role_code, 'member'))
        returning member_id into target;
    end if;

    update public.account_requests set status = 'approved', decided_by = public.my_member_id(), decided_at = now()
     where auth_user_id = p_auth_user_id;
    return target;
end $$;

-- 본인 닉네임 바꾸기
create or replace function public.update_my_name(p_name text)
returns text
language plpgsql security definer set search_path = public as $$
declare me bigint := public.my_member_id(); v text;
begin
    if me is null or not public.is_member() then raise exception '승인된 멤버만 닉네임을 바꿀 수 있어요'; end if;
    v := public.clean_member_name(p_name);
    if exists (select 1 from public.members where name = v and member_id <> me) then
        raise exception '이미 다른 멤버가 쓰는 닉네임이에요';
    end if;
    update public.members set name = v, updated_at = now() where member_id = me;
    return v;
end $$;

-- 관리자 명단 수정도 같은 닉네임 규칙
create or replace function public.upsert_member(p_member_id bigint, p_name text, p_nickname text default null,
                                     p_status text default 'active', p_avatar_url text default null)
returns bigint
language plpgsql security definer set search_path = public as $$
declare id bigint; v text;
begin
    if not public.has_perm('member.manage') then raise exception '권한이 없어요 (member.manage)'; end if;
    v := public.clean_member_name(p_name);
    if exists (select 1 from public.members where name = v and member_id is distinct from p_member_id) then
        raise exception '이미 다른 멤버가 쓰는 닉네임이에요';
    end if;
    if p_member_id is null then
        insert into public.members (name, nickname, status, avatar_url)
        values (v, p_nickname, coalesce(p_status, 'active'), p_avatar_url) returning member_id into id;
    else
        if p_member_id = public.my_member_id() and p_status <> 'active' then raise exception '본인을 휴면 처리할 수 없어요'; end if;
        update public.members set name = v, nickname = p_nickname, status = coalesce(p_status, status),
               avatar_url = p_avatar_url, updated_at = now()
         where member_id = p_member_id returning member_id into id;
        if id is null then raise exception '멤버가 없어요'; end if;
    end if;
    return id;
end $$;

revoke execute on function public.request_account(text, bigint, text), public.decide_account(uuid, boolean, bigint, text, text),
    public.update_my_name(text), public.upsert_member(bigint, text, text, text, text) from public, anon;
grant execute on function public.request_account(text, bigint, text), public.decide_account(uuid, boolean, bigint, text, text),
    public.update_my_name(text), public.upsert_member(bigint, text, text, text, text) to authenticated;
