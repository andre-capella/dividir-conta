-- ============================================================
-- Dividir Conta — schema v2 (Supabase / PostgreSQL) — endurecido
-- Como usar: SQL Editor do Supabase > cole tudo > Run.
--
-- MODELO DE SEGURANÇA
-- * O app (chave "anon") NÃO acessa as tabelas diretamente. Todas as
--   tabelas têm RLS ligado, sem nenhuma política, e sem GRANT para
--   anon/authenticated. Nem listar nem apagar é possível via API.
-- * Todo acesso passa por funções RPC (SECURITY DEFINER) que exigem
--   o CÓDIGO da conta e só mexem em dados daquela conta.
-- * Código de 8 caracteres (alfabeto sem 0/O/1/I), gerado no servidor
--   com fonte criptográfica (~40 bits de entropia).
-- * Tentativas com código inválido são registradas e limitadas
--   (por cliente e globalmente). Criação de contas também é limitada.
-- * Integridade: FKs compostas impedem misturar dados de contas
--   diferentes; a soma das divisões é validada no banco; limites de
--   tamanho e quantidade evitam abuso.
-- * Funções auxiliares ficam no schema "private" (não exposto na API).
--
-- Nunca coloque a chave "service_role" no app.
--
-- Se você JÁ rodou a versão antiga e NÃO tem dados para guardar,
-- descomente o bloco abaixo para recomeçar do zero:
--
-- drop table if exists public.settlements, public.expense_shares,
--   public.expenses, public.people, public.events cascade;
-- drop schema if exists private cascade;
-- ============================================================

create extension if not exists pgcrypto with schema extensions;

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

-- ------------------------------------------------------------
-- Tabelas
-- ------------------------------------------------------------

create table if not exists public.events (
  id               uuid primary key default gen_random_uuid(),
  code             text not null unique
                   check (code ~ '^[A-HJ-NP-Z2-9]{8}$'),
  name             text not null check (char_length(name) between 1 and 80),
  created_at       timestamptz not null default now(),
  last_activity_at timestamptz not null default now()
);

create table if not exists public.people (
  id         uuid primary key default gen_random_uuid(),
  event_id   uuid not null references public.events(id) on delete cascade,
  name       text not null check (char_length(name) between 1 and 60),
  drinks     boolean not null default true,   -- true = bebe, false = não bebe
  active     boolean not null default true,   -- false = removida (soft delete)
  created_at timestamptz not null default now(),
  unique (id, event_id)                        -- alvo das FKs compostas
);

-- nomes únicos (sem diferenciar maiúscula/minúscula) entre pessoas ativas
create unique index if not exists people_event_name_uk
  on public.people (event_id, lower(name)) where active;

-- Despesas (valores sempre em centavos, inteiros)
create table if not exists public.expenses (
  id           uuid primary key default gen_random_uuid(),
  event_id     uuid not null references public.events(id) on delete cascade,
  description  text not null check (char_length(description) between 1 and 120),
  amount_cents integer not null check (amount_cents > 0 and amount_cents <= 100000000),
  category     text not null check (category in ('comida', 'bebida')),
  payer_id     uuid not null,
  created_at   timestamptz not null default now(),
  unique (id, event_id),
  -- NO ACTION (não RESTRICT): checado no fim do comando, o que permite
  -- apagar a conta inteira em cascata sem conflito de ordem.
  foreign key (payer_id, event_id) references public.people (id, event_id)
);

-- Divisão de cada despesa entre os participantes
create table if not exists public.expense_shares (
  expense_id  uuid not null,
  person_id   uuid not null,
  event_id    uuid not null references public.events(id) on delete cascade,
  share_cents integer not null check (share_cents >= 0),
  primary key (expense_id, person_id),
  foreign key (expense_id, event_id) references public.expenses (id, event_id) on delete cascade,
  foreign key (person_id,  event_id) references public.people   (id, event_id)
);

-- Pagamentos de acerto já feitos (ex.: Pix registrado no app)
create table if not exists public.settlements (
  id           uuid primary key default gen_random_uuid(),
  event_id     uuid not null references public.events(id) on delete cascade,
  from_person  uuid not null,
  to_person    uuid not null,
  amount_cents integer not null check (amount_cents > 0 and amount_cents <= 100000000),
  created_at   timestamptz not null default now(),
  check (from_person <> to_person),
  foreign key (from_person, event_id) references public.people (id, event_id),
  foreign key (to_person,   event_id) references public.people (id, event_id)
);

-- Registro de tentativas (anti força bruta / anti spam). Só o servidor lê.
create table if not exists private.access_log (
  id     bigint generated always as identity primary key,
  client text not null,
  kind   text not null check (kind in ('bad_code', 'create_event')),
  at     timestamptz not null default now()
);

-- Índices (inclui as FKs que faltavam; a PK de expense_shares já cobre expense_id)
create index if not exists idx_people_event      on public.people(event_id);
create index if not exists idx_expenses_event    on public.expenses(event_id);
create index if not exists idx_expenses_payer    on public.expenses(payer_id);
create index if not exists idx_shares_person     on public.expense_shares(person_id);
create index if not exists idx_shares_event      on public.expense_shares(event_id);
create index if not exists idx_settlements_event on public.settlements(event_id);
create index if not exists idx_settlements_from  on public.settlements(from_person);
create index if not exists idx_settlements_to    on public.settlements(to_person);
create index if not exists idx_events_activity   on public.events(last_activity_at);
create index if not exists idx_access_log_client on private.access_log(client, kind, at);
create index if not exists idx_access_log_kind   on private.access_log(kind, at);

-- ------------------------------------------------------------
-- Trancar as tabelas: RLS ligado, SEM políticas, SEM grants
-- ------------------------------------------------------------

alter table public.events         enable row level security;
alter table public.people         enable row level security;
alter table public.expenses       enable row level security;
alter table public.expense_shares enable row level security;
alter table public.settlements    enable row level security;
alter table private.access_log    enable row level security;

-- remove as políticas permissivas da versão antiga (se existirem)
drop policy if exists "anon_all_events"         on public.events;
drop policy if exists "anon_all_people"         on public.people;
drop policy if exists "anon_all_expenses"       on public.expenses;
drop policy if exists "anon_all_expense_shares" on public.expense_shares;
drop policy if exists "anon_all_settlements"    on public.settlements;

revoke all on all tables    in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;
revoke all on private.access_log from anon, authenticated;

-- tabelas/funções criadas no futuro também nascem sem acesso
alter default privileges in schema public revoke all on tables    from anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon, authenticated;

-- ------------------------------------------------------------
-- Funções internas (schema private, não expostas na API)
-- ------------------------------------------------------------

-- Identifica o cliente (melhor esforço; atrás do Cloudflare do Supabase)
create or replace function private.client_id()
returns text language plpgsql stable set search_path = '' as $$
declare
  h json;
  xff text[];
begin
  begin
    h := nullif(current_setting('request.headers', true), '')::json;
  exception when others then
    h := null;
  end;
  xff := string_to_array(coalesce(h ->> 'x-forwarded-for', ''), ',');
  return coalesce(
    nullif(btrim(h ->> 'cf-connecting-ip'), ''),
    nullif(btrim(xff[cardinality(xff)]), ''),   -- último IP: o cliente não controla
    'unknown'
  );
end $$;

-- Código de 8 caracteres, alfabeto de 32 símbolos (sem viés de módulo)
create or replace function private.generate_event_code()
returns text language plpgsql volatile set search_path = '' as $$
declare
  alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  bytes  bytea := extensions.gen_random_bytes(8);
  result text := '';
  i int;
begin
  for i in 0..7 loop
    result := result || substr(alphabet, (get_byte(bytes, i) & 31) + 1, 1);
  end loop;
  return result;
end $$;

-- Valida o código e devolve o id da conta (ou NULL se inválido).
-- * Código inválido: registra a tentativa e devolve NULL (a transação
--   continua, então o registro é gravado).
-- * Excesso de tentativas: levanta 'rate_limited'.
-- Ajuste os limites (20 por cliente / 1000 globais em 10 min) se precisar.
create or replace function private.resolve_event(p_code text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_code   text := upper(btrim(coalesce(p_code, '')));
  v_client text := private.client_id();
  v_id     uuid;
begin
  if (select count(*) from private.access_log
       where kind = 'bad_code' and client = v_client
         and at > now() - interval '10 minutes') >= 20
     or (select count(*) from private.access_log
          where kind = 'bad_code'
            and at > now() - interval '10 minutes') >= 1000
  then
    raise exception 'rate_limited'
      using hint = 'Muitas tentativas com código inválido. Aguarde alguns minutos.';
  end if;

  if v_code ~ '^[A-HJ-NP-Z2-9]{8}$' then
    select id into v_id from public.events where code = v_code;
  end if;

  if v_id is null then
    insert into private.access_log (client, kind) values (v_client, 'bad_code');
    if random() < 0.02 then   -- limpeza oportunista do log
      delete from private.access_log where at < now() - interval '1 day';
    end if;
  end if;

  return v_id;
end $$;

-- Valida a soma das divisões no COMMIT (rede de segurança no banco)
create or replace function private.tg_check_expense_sum()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_expense uuid;
  v_amount  integer;
  v_sum     bigint;
begin
  if tg_table_name = 'expenses' then
    v_expense := new.id;
  else
    v_expense := coalesce(new.expense_id, old.expense_id);
  end if;

  select amount_cents into v_amount from public.expenses where id = v_expense;
  if not found then
    return null;   -- despesa foi apagada (cascade): nada a validar
  end if;

  select coalesce(sum(share_cents), 0) into v_sum
    from public.expense_shares where expense_id = v_expense;

  if v_sum <> v_amount then
    raise exception 'A soma das divisões (%) difere do valor da despesa (%).', v_sum, v_amount
      using errcode = '23514';
  end if;
  return null;
end $$;

drop trigger if exists trg_expenses_sum on public.expenses;
create constraint trigger trg_expenses_sum
  after insert or update of amount_cents on public.expenses
  deferrable initially deferred
  for each row execute function private.tg_check_expense_sum();

drop trigger if exists trg_shares_sum on public.expense_shares;
create constraint trigger trg_shares_sum
  after insert or update or delete on public.expense_shares
  deferrable initially deferred
  for each row execute function private.tg_check_expense_sum();

-- Limpeza de contas inativas (rode manualmente ou agende com pg_cron)
create or replace function private.purge_inactive_events(p_days integer default 180)
returns integer language plpgsql security definer set search_path = '' as $$
declare v_n integer;
begin
  delete from public.events
   where last_activity_at < now() - make_interval(days => p_days);
  get diagnostics v_n = row_count;
  delete from private.access_log where at < now() - interval '1 day';
  return v_n;
end $$;

-- Para agendar (Database > Extensions > pg_cron), todo dia às 03:00:
-- select cron.schedule('purge-events', '0 3 * * *',
--   $$select private.purge_inactive_events(180)$$);

-- ------------------------------------------------------------
-- API pública (RPC) — é só isto que o app enxerga
--
-- Convenções:
--  * Código inválido  -> retorna {"ok": false, "error": "invalid_code"}
--  * Excesso de tentativas -> exceção 'rate_limited'
--  * Dados inválidos (bug do front) -> exceção com mensagem clara
--  * Sucesso -> {"ok": true, ...}
-- ------------------------------------------------------------

-- Cria a conta; o código é gerado no servidor.
create or replace function public.create_event(p_name text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_name   text := btrim(coalesce(p_name, ''));
  v_client text := private.client_id();
  v_code   text;
  v_id     uuid;
  v_try    int := 0;
begin
  if char_length(v_name) not between 1 and 80 then
    raise exception 'nome_invalido';
  end if;

  if (select count(*) from private.access_log
       where kind = 'create_event' and client = v_client
         and at > now() - interval '1 hour') >= 10 then
    raise exception 'rate_limited'
      using hint = 'Muitas contas criadas. Tente novamente mais tarde.';
  end if;

  loop
    v_try := v_try + 1;
    v_code := private.generate_event_code();
    begin
      insert into public.events (code, name) values (v_code, v_name) returning id into v_id;
      exit;
    exception when unique_violation then
      if v_try >= 5 then raise; end if;
    end;
  end loop;

  insert into private.access_log (client, kind) values (v_client, 'create_event');

  return jsonb_build_object('ok', true, 'event',
           jsonb_build_object('id', v_id, 'code', v_code, 'name', v_name));
end $$;

-- Abre a conta: devolve tudo de uma vez (conta, pessoas, despesas com
-- divisões e acertos). Use também para atualizar a tela (polling).
create or replace function public.get_event(p_code text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_event       uuid := private.resolve_event(p_code);
  v_row         public.events%rowtype;
  v_people      jsonb;
  v_expenses    jsonb;
  v_settlements jsonb;
begin
  if v_event is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;

  select * into v_row from public.events where id = v_event;

  update public.events set last_activity_at = now()
   where id = v_event and last_activity_at < now() - interval '1 day';

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', p.id, 'name', p.name, 'drinks', p.drinks,
           'active', p.active, 'created_at', p.created_at
         ) order by p.created_at), '[]'::jsonb)
    into v_people from public.people p where p.event_id = v_event;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', e.id, 'description', e.description,
           'amount_cents', e.amount_cents, 'category', e.category,
           'payer_id', e.payer_id, 'created_at', e.created_at,
           'shares', (select coalesce(jsonb_agg(jsonb_build_object(
                        'person_id', s.person_id, 'share_cents', s.share_cents)),
                        '[]'::jsonb)
                      from public.expense_shares s where s.expense_id = e.id)
         ) order by e.created_at desc), '[]'::jsonb)
    into v_expenses from public.expenses e where e.event_id = v_event;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', t.id, 'from_person', t.from_person, 'to_person', t.to_person,
           'amount_cents', t.amount_cents, 'created_at', t.created_at
         ) order by t.created_at desc), '[]'::jsonb)
    into v_settlements from public.settlements t where t.event_id = v_event;

  return jsonb_build_object(
    'ok', true,
    'event', jsonb_build_object('id', v_row.id, 'code', v_row.code,
                                'name', v_row.name, 'created_at', v_row.created_at),
    'people', v_people,
    'expenses', v_expenses,
    'settlements', v_settlements
  );
end $$;

create or replace function public.add_person(p_code text, p_name text, p_drinks boolean default true)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_event uuid := private.resolve_event(p_code);
  v_name  text := btrim(coalesce(p_name, ''));
  v_id    uuid;
begin
  if v_event is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  if char_length(v_name) not between 1 and 60 then
    raise exception 'nome_invalido';
  end if;
  if (select count(*) from public.people where event_id = v_event) >= 100 then
    raise exception 'limite_de_pessoas';
  end if;

  begin
    insert into public.people (event_id, name, drinks)
    values (v_event, v_name, coalesce(p_drinks, true))
    returning id into v_id;
  exception when unique_violation then
    raise exception 'nome_duplicado';
  end;

  update public.events set last_activity_at = now() where id = v_event;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

create or replace function public.set_person_drinks(p_code text, p_person_id uuid, p_drinks boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_event uuid := private.resolve_event(p_code);
begin
  if v_event is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  update public.people set drinks = coalesce(p_drinks, true)
   where id = p_person_id and event_id = v_event;
  if not found then raise exception 'pessoa_nao_encontrada'; end if;
  update public.events set last_activity_at = now() where id = v_event;
  return jsonb_build_object('ok', true);
end $$;

-- Remove a pessoa. Se ela já tem gastos/divisões/acertos, apenas
-- desativa (soft delete) para não corromper o histórico.
create or replace function public.remove_person(p_code text, p_person_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_event uuid := private.resolve_event(p_code);
  v_used  boolean;
begin
  if v_event is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  if not exists (select 1 from public.people where id = p_person_id and event_id = v_event) then
    raise exception 'pessoa_nao_encontrada';
  end if;

  v_used := exists (select 1 from public.expenses       where payer_id = p_person_id)
         or exists (select 1 from public.expense_shares where person_id = p_person_id)
         or exists (select 1 from public.settlements
                     where from_person = p_person_id or to_person = p_person_id);

  update public.events set last_activity_at = now() where id = v_event;

  if v_used then
    update public.people set active = false where id = p_person_id and event_id = v_event;
    return jsonb_build_object('ok', true, 'removed', 'soft');
  end if;

  delete from public.people where id = p_person_id and event_id = v_event;
  return jsonb_build_object('ok', true, 'removed', 'hard');
end $$;

-- Lança despesa + divisões numa única transação.
-- p_shares = [{"person_id": "<uuid>", "share_cents": 1234}, ...]
create or replace function public.add_expense(
  p_code         text,
  p_description  text,
  p_amount_cents integer,
  p_category     text,
  p_payer_id     uuid,
  p_shares       jsonb
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_event uuid := private.resolve_event(p_code);
  v_desc  text := btrim(coalesce(p_description, ''));
  v_id    uuid;
  v_n     integer;
  v_dist  integer;
  v_sum   bigint;
  v_neg   boolean;
begin
  if v_event is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;

  if char_length(v_desc) not between 1 and 120 then
    raise exception 'descricao_invalida';
  end if;
  if p_amount_cents is null or p_amount_cents <= 0 or p_amount_cents > 100000000 then
    raise exception 'valor_invalido';
  end if;
  if coalesce(p_category, '') not in ('comida', 'bebida') then
    raise exception 'categoria_invalida';
  end if;
  if jsonb_typeof(p_shares) is distinct from 'array' then
    raise exception 'divisoes_invalidas';
  end if;
  if (select count(*) from public.expenses where event_id = v_event) >= 2000 then
    raise exception 'limite_de_despesas';
  end if;

  if not exists (select 1 from public.people
                  where id = p_payer_id and event_id = v_event and active) then
    raise exception 'pagador_invalido';
  end if;

  select count(*), count(distinct x.person_id),
         coalesce(sum(x.share_cents), 0),
         coalesce(bool_or(x.share_cents is null or x.share_cents < 0
                          or x.person_id is null), false)
    into v_n, v_dist, v_sum, v_neg
    from jsonb_to_recordset(p_shares) as x(person_id uuid, share_cents integer);

  if v_n = 0 or v_n <> v_dist or v_neg then
    raise exception 'divisoes_invalidas';
  end if;
  if v_sum <> p_amount_cents then
    raise exception 'soma_das_divisoes_diferente_do_valor';
  end if;

  -- todos os participantes devem ser pessoas ATIVAS desta conta
  if exists (
    select 1
      from jsonb_to_recordset(p_shares) as x(person_id uuid, share_cents integer)
      left join public.people p
        on p.id = x.person_id and p.event_id = v_event and p.active
     where p.id is null
  ) then
    raise exception 'participante_invalido';
  end if;

  insert into public.expenses (event_id, description, amount_cents, category, payer_id)
  values (v_event, v_desc, p_amount_cents, p_category, p_payer_id)
  returning id into v_id;

  insert into public.expense_shares (expense_id, person_id, event_id, share_cents)
  select v_id, x.person_id, v_event, x.share_cents
    from jsonb_to_recordset(p_shares) as x(person_id uuid, share_cents integer);

  update public.events set last_activity_at = now() where id = v_event;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

create or replace function public.delete_expense(p_code text, p_expense_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_event uuid := private.resolve_event(p_code);
begin
  if v_event is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  delete from public.expenses where id = p_expense_id and event_id = v_event;
  if not found then raise exception 'despesa_nao_encontrada'; end if;
  update public.events set last_activity_at = now() where id = v_event;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.add_settlement(
  p_code text, p_from uuid, p_to uuid, p_amount_cents integer
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_event uuid := private.resolve_event(p_code);
  v_id    uuid;
begin
  if v_event is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  if p_from is null or p_to is null or p_from = p_to then
    raise exception 'acerto_invalido';
  end if;
  if p_amount_cents is null or p_amount_cents <= 0 or p_amount_cents > 100000000 then
    raise exception 'valor_invalido';
  end if;
  if (select count(*) from public.settlements where event_id = v_event) >= 1000 then
    raise exception 'limite_de_acertos';
  end if;

  -- as FKs compostas garantem que as duas pessoas são desta conta
  insert into public.settlements (event_id, from_person, to_person, amount_cents)
  values (v_event, p_from, p_to, p_amount_cents)
  returning id into v_id;

  update public.events set last_activity_at = now() where id = v_event;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

create or replace function public.delete_settlement(p_code text, p_settlement_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_event uuid := private.resolve_event(p_code);
begin
  if v_event is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  delete from public.settlements where id = p_settlement_id and event_id = v_event;
  if not found then raise exception 'acerto_nao_encontrado'; end if;
  update public.events set last_activity_at = now() where id = v_event;
  return jsonb_build_object('ok', true);
end $$;

-- ------------------------------------------------------------
-- Permissões das funções: só as RPCs públicas são chamáveis por anon
-- ------------------------------------------------------------

revoke all on function private.client_id()                    from public, anon, authenticated;
revoke all on function private.generate_event_code()          from public, anon, authenticated;
revoke all on function private.resolve_event(text)            from public, anon, authenticated;
revoke all on function private.tg_check_expense_sum()         from public, anon, authenticated;
revoke all on function private.purge_inactive_events(integer) from public, anon, authenticated;

revoke all on function public.create_event(text)                                              from public;
revoke all on function public.get_event(text)                                                 from public;
revoke all on function public.add_person(text, text, boolean)                                 from public;
revoke all on function public.set_person_drinks(text, uuid, boolean)                          from public;
revoke all on function public.remove_person(text, uuid)                                       from public;
revoke all on function public.add_expense(text, text, integer, text, uuid, jsonb)             from public;
revoke all on function public.delete_expense(text, uuid)                                      from public;
revoke all on function public.add_settlement(text, uuid, uuid, integer)                       from public;
revoke all on function public.delete_settlement(text, uuid)                                   from public;

grant execute on function public.create_event(text)                                           to anon, authenticated;
grant execute on function public.get_event(text)                                              to anon, authenticated;
grant execute on function public.add_person(text, text, boolean)                              to anon, authenticated;
grant execute on function public.set_person_drinks(text, uuid, boolean)                       to anon, authenticated;
grant execute on function public.remove_person(text, uuid)                                    to anon, authenticated;
grant execute on function public.add_expense(text, text, integer, text, uuid, jsonb)          to anon, authenticated;
grant execute on function public.delete_expense(text, uuid)                                   to anon, authenticated;
grant execute on function public.add_settlement(text, uuid, uuid, integer)                    to anon, authenticated;
grant execute on function public.delete_settlement(text, uuid)                                to anon, authenticated;

-- ------------------------------------------------------------
-- Exemplos de uso no front (supabase-js)
-- ------------------------------------------------------------
-- const { data } = await supabase.rpc('create_event', { p_name: 'Natal 2026' });
--   -> data.event.code   (ex.: "K7M2QX9P")
--
-- const { data } = await supabase.rpc('get_event', { p_code: code });
--   -> if (!data.ok) { /* data.error === 'invalid_code' */ }
--
-- await supabase.rpc('add_expense', {
--   p_code: code, p_description: 'Churrasco', p_amount_cents: 15000,
--   p_category: 'comida', p_payer_id: pessoaId,
--   p_shares: [{ person_id: a, share_cents: 7500 }, { person_id: b, share_cents: 7500 }]
-- });
--
-- Erros "raise exception" chegam em `error.message` (ex.: 'rate_limited').
-- ============================================================
