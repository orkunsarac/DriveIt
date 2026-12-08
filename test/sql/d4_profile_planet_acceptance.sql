\set ON_ERROR_STOP on
set role authenticated;
select set_config('request.jwt.claim.sub','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',false);
do $$ begin
 if (select count(*) from public.profiles)<>1 then raise exception 'A profile isolation failed'; end if;
 if (select username from public.profiles where id=auth.uid())<>'alias_a' then raise exception 'A own read failed'; end if;
 if exists(select 1 from public.profiles where id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb') then raise exception 'B profile leaked'; end if;
 update public.profiles set display_name='A_UPDATED' where id=auth.uid();
 if (select display_name from public.profiles where id=auth.uid())<>'A_UPDATED' then raise exception 'A own update failed'; end if;
 update public.profiles set display_name='FORGED' where id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
 if found then raise exception 'B update succeeded'; end if;
 begin perform public.read_planet_trace_detail_context(md5('trace-a')); raise exception 'RPC unexpectedly accessible';
 exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
 if (select display_name from public.profiles where id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb')<>'PRIVATE_B' then raise exception 'B changed'; end if;
 if has_function_privilege('anon','public.read_planet_trace_detail_context(text)','EXECUTE') or has_function_privilege('authenticated','public.read_planet_trace_detail_context(text)','EXECUTE') or not has_function_privilege('service_role','public.read_planet_trace_detail_context(text)','EXECUTE') then raise exception 'RPC grants wrong'; end if;
 if has_table_privilege('anon','public.profiles','SELECT') then raise exception 'anonymous profile grant'; end if;
 if not exists(select 1 from pg_proc where oid='public.read_planet_trace_detail_context(text)'::regprocedure and prosecdef and 'search_path=pg_catalog, pg_temp'=any(proconfig)) then raise exception 'RPC search path or definer mismatch'; end if;
end $$;
set role service_role;
do $$ declare result jsonb; begin
 result:=public.read_planet_trace_detail_context(md5('trace-a'));
 if result->>'username'<>'alias_a' or result ? 'display_name' or result ? 'email' then raise exception 'context projection failed'; end if;
 if public.read_planet_trace_detail_context('invalid') is not null then raise exception 'invalid input accepted'; end if;
end $$;
reset role;
update public.profiles set username=null where id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
set role service_role;
do $$ declare result jsonb; begin
 result:=public.read_planet_trace_detail_context(md5('trace-a'));
 if result->>'username' is not null or result ? 'display_name' then raise exception 'private fallback'; end if;
end $$;
reset role;
select 'D4 isolated RLS and context RPC PASS' as result;
