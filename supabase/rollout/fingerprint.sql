-- Read-only. One line per function, column, constraint, index, trigger, policy and table in the app's schemas.
-- Run it on two databases and diff the results to find drift. Contains no user data.
with app as (select oid,nspname from pg_namespace where nspname in ('public','club_private')),
own_functions as (select p.* from pg_proc p join app on app.oid=p.pronamespace
    where p.prokind='f' and not exists(select from pg_depend d where d.objid=p.oid and d.deptype='e')),
own_tables as (select c.*,nspname from pg_class c join app on app.oid=c.relnamespace where c.relkind in ('r','p','v','m')),
grants as (
    select oid,string_agg(coalesce(nullif(grantee,0)::regrole::text,'public')||':'||lower(privilege_type),',' order by coalesce(nullif(grantee,0)::regrole::text,'public'),privilege_type) as list
    from (select p.oid,x.grantee,x.privilege_type from own_functions p cross join aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) x where x.grantee<>p.proowner
        union all select c.oid,x.grantee,x.privilege_type from own_tables c cross join aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) x where x.grantee<>c.relowner) g group by oid)
select kind,object,md5(definition) as hash,detail from (
    select 'function' as kind,p.oid::regprocedure::text as object,pg_get_functiondef(p.oid) as definition,coalesce(g.list,'owner only') as detail
        from own_functions p left join grants g on g.oid=p.oid
    union all select 'table',c.nspname||'.'||c.relname,c.relrowsecurity::text,'rls '||c.relrowsecurity||', '||coalesce(g.list,'owner only')
        from own_tables c left join grants g on g.oid=c.oid
    union all select 'column',c.nspname||'.'||c.relname||'.'||a.attname,format_type(a.atttypid,a.atttypmod)||a.attnotnull||coalesce(pg_get_expr(d.adbin,d.adrelid),''),format_type(a.atttypid,a.atttypmod)
        from own_tables c join pg_attribute a on a.attrelid=c.oid and a.attnum>0 and not a.attisdropped left join pg_attrdef d on d.adrelid=c.oid and d.adnum=a.attnum
    union all select 'constraint',c.nspname||'.'||c.relname||'.'||k.conname,pg_get_constraintdef(k.oid)||k.convalidated,case when k.convalidated then 'validated' else 'not validated' end
        from own_tables c join pg_constraint k on k.conrelid=c.oid
    union all select 'index',c.nspname||'.'||x.relname,pg_get_indexdef(i.indexrelid),case when i.indisvalid then 'valid' else 'invalid' end
        from own_tables c join pg_index i on i.indrelid=c.oid join pg_class x on x.oid=i.indexrelid
    union all select 'trigger',t.tgrelid::regclass||'.'||t.tgname,pg_get_triggerdef(t.oid),t.tgenabled::text
        from pg_trigger t join own_functions p on p.oid=t.tgfoid where not t.tgisinternal
    union all select 'policy',schemaname||'.'||tablename||'.'||policyname,permissive||roles::text||cmd||coalesce(qual,'')||coalesce(with_check,''),cmd||' '||array_to_string(roles,',')
        from pg_policies where schemaname in ('public','club_private','realtime')
) items order by kind,object;
