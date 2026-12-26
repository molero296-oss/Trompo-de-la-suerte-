create extension if not exists pgcrypto with schema extensions;

create table config(id int primary key default 1 check(id=1),
  apuesta numeric not null default 300, pozo numeric not null default 3000,
  pozo_base numeric not null default 3000, casa numeric not null default -3000,
  turno uuid, turno_desde timestamptz);
insert into config default values;
create table jugadores(id uuid primary key references auth.users, nombre text not null,
  cedula text unique not null, telefono text unique not null,
  saldo numeric not null default 0 check(saldo>=0),
  activo boolean not null default false, es_admin boolean not null default false);
create table pagos(id bigint generated always as identity primary key,
  jugador uuid not null references jugadores, tipo text not null check(tipo in('deposito','retiro')),
  monto numeric not null check(monto>0), referencia text, banco text, cedula text, telefono text,
  estado text not null default 'pendiente', creado timestamptz default now());
create unique index ref_unica on pagos(referencia) where tipo='deposito' and estado<>'rechazado';
create table mesa(jugador uuid primary key references jugadores, orden bigint generated always as identity);
create table giros(id bigint generated always as identity primary key, jugador uuid, resultado text, creado timestamptz default now());

alter table config enable row level security;
alter table jugadores enable row level security;
alter table pagos enable row level security;
alter table mesa enable row level security;
alter table giros enable row level security;

create function es_admin() returns boolean language sql security definer set search_path=public as
$$ select coalesce((select es_admin from jugadores where id=auth.uid()),false) $$;
create policy ver_yo on jugadores for select using(id=auth.uid() or es_admin());
create policy ver_pagos on pagos for select using(jugador=auth.uid() or es_admin());
create policy ver_mesa on mesa for select to authenticated using(true);
create policy ver_giros on giros for select to authenticated using(true);
create policy ver_config on config for select using(es_admin());
create view mesa_publica as select apuesta,pozo,turno,turno_desde from config;

create function registrar(p_nombre text,p_cedula text,p_tel text,p_mayor boolean) returns void
language plpgsql security definer set search_path=public as $$
begin
  if not p_mayor then raise exception 'Solo mayores de 18'; end if;
  insert into jugadores(id,nombre,cedula,telefono) values(auth.uid(),p_nombre,p_cedula,p_tel);
end $$;

create function depositar(p_monto numeric,p_ref text) returns void
language plpgsql security definer set search_path=public as $$
declare j jugadores; a numeric;
begin
  select * into strict j from jugadores where id=auth.uid();
  select apuesta into a from config;
  if p_monto is null or p_monto<=0 or (not j.activo and p_monto<3*a) then raise exception 'Monto muy bajo'; end if;
  if coalesce(trim(p_ref),'')='' then raise exception 'Falta la referencia'; end if;
  insert into pagos(jugador,tipo,monto,referencia) values(j.id,'deposito',p_monto,trim(p_ref));
end $$;

create function retirar(p_monto numeric,p_tel text,p_banco text) returns void
language plpgsql security definer set search_path=public as $$
declare c text;
begin
  if p_monto is null or p_monto<=0 then raise exception 'Monto inválido'; end if;
  update jugadores set saldo=saldo-p_monto where id=auth.uid() and saldo>=p_monto returning cedula into c;
  if not found then raise exception 'Saldo insuficiente'; end if;
  insert into pagos(jugador,tipo,monto,telefono,banco,cedula) values(auth.uid(),'retiro',p_monto,p_tel,p_banco,c);
end $$;

create function resolver_pago(p_id bigint,p_ok boolean) returns text
language plpgsql security definer set search_path=public as $$
declare p pagos;
begin
  if not (coalesce(auth.role(),'')='service_role' or es_admin()) then raise exception 'No autorizado'; end if;
  update pagos set estado=case when p_ok then 'aprobado' else 'rechazado' end
    where id=p_id and estado='pendiente' returning * into p;
  if not found then return 'Ese pago ya fue resuelto'; end if;
  if (p.tipo='deposito' and p_ok) or (p.tipo='retiro' and not p_ok) then
    update jugadores set saldo=saldo+p.monto, activo=true where id=p.jugador;
  end if;
  return case when p_ok then 'Aprobado' else 'Rechazado' end;
end $$;

create function siguiente_turno(actual uuid) returns void
language sql security definer set search_path=public as $$
  update config set turno_desde=now(), turno=(
    select m.jugador from mesa m join jugadores j on j.id=m.jugador where j.saldo>=2*config.apuesta
    order by (m.orden <= coalesce((select orden from mesa where jugador=actual),0)), m.orden limit 1)
  where id=1 $$;

create function unirse() returns void language plpgsql security definer set search_path=public as $$
declare c config;
begin
  select * into c from config for update;
  if exists(select 1 from mesa where jugador=auth.uid()) then return; end if;
  if (select count(*) from mesa)>=10 then raise exception 'Mesa llena'; end if;
  if (select saldo from jugadores where id=auth.uid())<2*c.apuesta then raise exception 'Saldo insuficiente'; end if;
  insert into mesa(jugador) values(auth.uid());
  if c.turno is null then perform siguiente_turno(null); end if;
end $$;

create function pasar_turno() returns void language plpgsql security definer set search_path=public as $$
declare c config;
begin
  select * into c from config for update;
  if exists(select 1 from mesa where jugador=auth.uid()) and (c.turno is null or c.turno_desde<now()-interval '20 seconds')
  then perform siguiente_turno(c.turno); end if;
end $$;

create function poner(p_j uuid,p_monto numeric) returns void
language plpgsql security definer set search_path=public as $$
declare x numeric;
begin
  select least(p_monto,saldo) into x from jugadores where id=p_j for update;
  update jugadores set saldo=saldo-x where id=p_j;
  update config set pozo=pozo+round(x*0.7,2), casa=casa+x-round(x*0.7,2) where id=1;
end $$;

create function azar(n int) returns int language sql volatile set search_path=public as
$$ select ((('x'||encode(extensions.gen_random_bytes(4),'hex'))::bit(32)::bigint) % n)::int $$;

create function girar() returns text language plpgsql security definer set search_path=public as $$
declare c config; yo uuid:=auth.uid(); r text; m record; x numeric;
begin
  select * into c from config for update;
  if c.turno is distinct from yo then raise exception 'No es tu turno'; end if;
  if (select saldo from jugadores where id=yo)<2*c.apuesta then raise exception 'Saldo insuficiente'; end if;
  perform poner(yo,c.apuesta);
  if azar(30)=0 then r:='Toma todo';
  else r:=(array['Toma 1','Toma 2','Pon 1','Pon 2','Todos ponen'])[azar(5)+1]; end if;
  if r like 'Toma%' then
    select case r when 'Toma 1' then least(c.apuesta,pozo) when 'Toma 2' then least(2*c.apuesta,pozo) else pozo end into x from config;
    update config set pozo=pozo-x where id=1;
    update jugadores set saldo=saldo+x where id=yo;
    update config set casa=casa-pozo_base, pozo=pozo_base where id=1 and pozo<=0;
  elsif r='Todos ponen' then
    for m in select me.jugador from mesa me join jugadores j on j.id=me.jugador where j.saldo>=c.apuesta loop
      perform poner(m.jugador,c.apuesta);
    end loop;
    update config set pozo=pozo+c.apuesta, casa=casa-c.apuesta where id=1;
  else
    perform poner(yo,case r when 'Pon 1' then c.apuesta else 2*c.apuesta end);
  end if;
  insert into giros(jugador,resultado) values(yo,r);
  perform siguiente_turno(yo);
  return r;
end $$;

create function admin_montos(p_apuesta numeric,p_pozo numeric) returns void
language plpgsql security definer set search_path=public as $$
begin
  if not es_admin() then raise exception 'No autorizado'; end if;
  if p_apuesta is null or p_pozo is null or p_apuesta<=0 or p_pozo<=0 then raise exception 'Monto inválido'; end if;
  update config set apuesta=p_apuesta, casa=casa-(p_pozo-pozo), pozo=p_pozo, pozo_base=p_pozo where id=1;
end $$;

create function salir() returns void language plpgsql security definer set search_path=public as $$
declare c config;
begin
  select * into c from config for update;
  if c.turno=auth.uid() then perform siguiente_turno(auth.uid()); end if;
  delete from mesa where jugador=auth.uid();
  update config set turno=null where id=1 and turno=auth.uid();
end $$;

create view mesa_nombres as select m.jugador, m.orden, j.nombre from mesa m join jugadores j on j.id=m.jugador;

-- Permisos
revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function es_admin(),registrar(text,text,text,boolean),depositar(numeric,text),retirar(numeric,text,text),
  resolver_pago(bigint,boolean),unirse(),pasar_turno(),girar(),admin_montos(numeric,numeric),salir() to authenticated;
grant execute on function es_admin() to anon;
grant execute on function resolver_pago(bigint,boolean) to service_role;
revoke all on mesa_publica, mesa_nombres from anon, authenticated;
grant select on mesa_publica to anon, authenticated;
grant select on mesa_nombres to authenticated;
alter publication supabase_realtime add table giros, mesa;
