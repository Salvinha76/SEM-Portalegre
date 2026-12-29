-- sTATUS · base de dados (colar TUDO no SQL Editor do Supabase e carregar em Run)
create extension if not exists pgcrypto with schema extensions;
create table if not exists public.st_contas(u text primary key, hash text not null, nome text not null default '',
 pat text not null, org text not null check(org in('INEM','BOMBEIROS')), cargo text not null check(cargo in('ADMIN','DIRETOR','COMANDANTE','OPERACIONAL')),
 codu boolean not null default false, heli boolean not null default false, psi boolean not null default false);
create table if not exists public.st_sessoes(token uuid primary key default gen_random_uuid(), u text not null references public.st_contas(u) on delete cascade, expira timestamptz not null default now()+interval '24 hours');
create sequence if not exists public.st_seq;
create table if not exists public.st_dados(k text primary key, v jsonb, seq bigint not null);
-- ninguém lê nem escreve as tabelas diretamente: só através das funções abaixo
alter table public.st_contas enable row level security;
alter table public.st_sessoes enable row level security;
alter table public.st_dados enable row level security;
revoke all on public.st_contas, public.st_sessoes, public.st_dados from anon, authenticated;

create or replace function public.st_eu(t uuid) returns public.st_contas language plpgsql security definer set search_path=public,extensions as $$
declare c st_contas; begin
 select x.* into c from st_contas x join st_sessoes s on s.u=x.u where s.token=t and s.expira>now();
 if c.u is null then raise exception 'SESSAO'; end if; return c; end $$;

create or replace function public.st_perfil(c public.st_contas) returns jsonb language sql immutable as $$
 select jsonb_build_object('u',c.u,'nome',c.nome,'pat',c.pat,'org',c.org,'cargo',c.cargo,'codu',c.codu,'heli',c.heli,'psi',c.psi) $$;

create or replace function public.st_login(p_u text,p_p text) returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare c st_contas; t uuid; begin
 select * into c from st_contas where u=lower(trim(p_u));
 if c.u is null or c.hash<>crypt(p_p,c.hash) then perform pg_sleep(1); return null; end if;
 delete from st_sessoes where expira<now();
 insert into st_sessoes(u) values(c.u) returning token into t;
 return jsonb_build_object('token',t,'eu',st_perfil(c)); end $$;

create or replace function public.st_sair(t uuid) returns void language sql security definer set search_path=public as $$ delete from st_sessoes where token=t $$;

create or replace function public.st_sync(t uuid,desde bigint) returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare c st_contas; begin c:=st_eu(t);
 return jsonb_build_object('agora',floor(extract(epoch from clock_timestamp())*1000),'eu',st_perfil(c),
  'dir',(select jsonb_object_agg(x.u,st_perfil(x)) from st_contas x where c.cargo='ADMIN' or x.org=c.org),
  'linhas',coalesce((select jsonb_agg(jsonb_build_object('k',k,'v',v,'seq',seq) order by seq) from st_dados where seq>desde),'[]'::jsonb)); end $$;

create or replace function public.st_gravar(t uuid,p_k text,p_v jsonb,p_seq bigint) returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare atual st_dados; n bigint; begin perform st_eu(t);
 if not (p_k='sirec' or p_k like 'st\_%') or p_k='st_users' then raise exception 'CHAVE'; end if;
 perform pg_advisory_xact_lock(7331);
 select * into atual from st_dados where k=p_k;
 if atual.k is not null and atual.seq<>p_seq then return jsonb_build_object('ok',false,'v',atual.v,'seq',atual.seq); end if;
 n:=nextval('st_seq');
 insert into st_dados(k,v,seq) values(p_k,p_v,n) on conflict(k) do update set v=excluded.v, seq=excluded.seq;
 return jsonb_build_object('ok',true,'seq',n); end $$;

-- gestão de contas: ADMIN vê tudo; DIRETOR só o SEM; COMANDANTE só os bombeiros
create or replace function public.st_listar(t uuid) returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare c st_contas; begin c:=st_eu(t);
 if c.cargo='OPERACIONAL' then raise exception 'Sem permissão'; end if;
 return coalesce((select jsonb_agg(st_perfil(x) order by x.org,x.u) from st_contas x where c.cargo='ADMIN' or x.org=c.org and x.cargo<>'ADMIN'),'[]'::jsonb); end $$;

create or replace function public.st_guardar(t uuid,p_u text,p_p text,p_nome text,p_pat text,p_org text,p_cargo text,p_codu boolean,p_heli boolean,p_psi boolean) returns void language plpgsql security definer set search_path=public,extensions as $$
declare c st_contas; a st_contas; v_u text:=lower(trim(p_u)); v_org text:=p_org; v_cargo text:=p_cargo; begin c:=st_eu(t);
 if c.cargo='OPERACIONAL' then raise exception 'Sem permissão'; end if;
 if v_u='' then raise exception 'Falta o utilizador'; end if;
 select * into a from st_contas where u=v_u;
 if c.cargo<>'ADMIN' then
  if a.u is not null and (a.org<>c.org or (a.cargo<>'OPERACIONAL' and a.u<>c.u)) then raise exception 'Sem permissão para essa conta'; end if;
  v_org:=c.org; v_cargo:=case when a.u=c.u then c.cargo else 'OPERACIONAL' end;
 end if;
 if a.cargo='ADMIN' then v_cargo:='ADMIN'; elsif v_cargo='ADMIN' then raise exception 'Só existe um admin'; end if;
 if v_cargo='DIRETOR' and v_org<>'INEM' then raise exception 'Diretor é do SEM'; end if;
 if v_cargo='COMANDANTE' and v_org<>'BOMBEIROS' then raise exception 'Comandante é dos bombeiros'; end if;
 if coalesce(p_p,'')<>'' and length(p_p)<6 then raise exception 'A password precisa de 6 caracteres'; end if;
 if a.u is null then
  if coalesce(p_p,'')='' then raise exception 'Falta a password'; end if;
  insert into st_contas values(v_u,crypt(p_p,gen_salt('bf')),coalesce(p_nome,''),p_pat,v_org,v_cargo,p_codu,p_heli,p_psi);
 else
  update st_contas set nome=coalesce(p_nome,''),pat=p_pat,org=v_org,cargo=v_cargo,codu=p_codu,heli=p_heli,psi=p_psi,
   hash=case when coalesce(p_p,'')='' then hash else crypt(p_p,gen_salt('bf')) end where u=v_u;
  if coalesce(p_p,'')<>'' and v_u<>c.u then delete from st_sessoes where u=v_u; end if;
 end if; end $$;

create or replace function public.st_apagar(t uuid,p_u text) returns void language plpgsql security definer set search_path=public,extensions as $$
declare c st_contas; a st_contas; begin c:=st_eu(t); select * into a from st_contas where u=p_u;
 if c.cargo='OPERACIONAL' or a.u is null or a.u=c.u or a.cargo='ADMIN' or (c.cargo<>'ADMIN' and (a.org<>c.org or a.cargo<>'OPERACIONAL')) then raise exception 'Sem permissão'; end if;
 delete from st_contas where u=p_u; end $$;

create or replace function public.st_password(t uuid,antiga text,nova text) returns void language plpgsql security definer set search_path=public,extensions as $$
declare c st_contas; begin c:=st_eu(t);
 if c.hash<>crypt(antiga,c.hash) then raise exception 'Password atual errada'; end if;
 if length(nova)<6 then raise exception 'A password precisa de 6 caracteres'; end if;
 update st_contas set hash=crypt(nova,gen_salt('bf')) where u=c.u; end $$;

revoke execute on function public.st_eu(uuid) from public, anon, authenticated;
grant execute on function public.st_login(text,text), public.st_sair(uuid), public.st_sync(uuid,bigint), public.st_gravar(uuid,text,jsonb,bigint),
 public.st_listar(uuid), public.st_guardar(uuid,text,text,text,text,text,text,boolean,boolean,boolean), public.st_apagar(uuid,text), public.st_password(uuid,text,text) to anon;

-- CONTA ADMIN: troca ESCREVE_AQUI (só na linha "pw") pela tua password antes de correr
do $$ declare pw text := 'ESCREVE_AQUI'; begin
 if exists(select 1 from public.st_contas where u='admin') then return; end if;
 if pw like 'ESCREVE%' or length(pw)<8 then raise exception 'Escolhe a password do admin (mínimo 8 caracteres) na linha pw'; end if;
 insert into public.st_contas values('admin',extensions.crypt(pw,extensions.gen_salt('bf')),'Administrador','MÉDICO','INEM','ADMIN',true,true,true);
end $$;
