-- =====================================================================
-- TREINO ABCDE • Backend Supabase (versão segura)
-- Rode no Supabase: SQL Editor > New query > cole tudo > Run
--
-- O que muda em relação à versão antiga:
--  * user_key vira CHAVE PRIMÁRIA  -> upsert de verdade, sem linhas duplicadas
--  * RLS ligado e SEM policies     -> a anon key não lê nem lista a tabela direto
--  * Acesso só por 2 funções RPC   -> só quem sabe o Código de Atleta acessa a linha
--  * Código de Atleta mínimo de 24 caracteres (o app gera um aleatório)
-- =====================================================================

-- Se você já tinha a tabela antiga (com duplicatas), baixe o backup .JSON
-- no app ANTES e então descomente a linha abaixo:
-- drop table if exists public.treino_sync cascade;

create table if not exists public.treino_sync (
  user_key      text primary key check (char_length(user_key) >= 24),
  workout_state jsonb       not null default '{}'::jsonb,
  body_metrics  jsonb       not null default '[]'::jsonb,
  updated_at    timestamptz not null default now()
);

alter table public.treino_sync enable row level security;
-- Nenhuma policy de propósito: acesso direto via REST fica bloqueado.
revoke all on public.treino_sync from anon, authenticated;

-- Leitura: devolve só a linha da chave informada
create or replace function public.treino_get(p_key text)
returns table (workout_state jsonb, body_metrics jsonb, updated_at timestamptz)
language sql
security definer
set search_path = public
as $$
  select t.workout_state, t.body_metrics, t.updated_at
  from public.treino_sync t
  where t.user_key = p_key;
$$;

-- Escrita: upsert pela chave
create or replace function public.treino_put(
  p_key text,
  p_state jsonb,
  p_metrics jsonb,
  p_updated_at timestamptz
)
returns timestamptz
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ts timestamptz := coalesce(p_updated_at, now());
begin
  if p_key is null or char_length(p_key) < 24 then
    raise exception 'Codigo de Atleta muito curto (minimo 24 caracteres)';
  end if;

  insert into public.treino_sync (user_key, workout_state, body_metrics, updated_at)
  values (p_key, coalesce(p_state, '{}'::jsonb), coalesce(p_metrics, '[]'::jsonb), v_ts)
  on conflict (user_key) do update
    set workout_state = excluded.workout_state,
        body_metrics  = excluded.body_metrics,
        updated_at    = excluded.updated_at;

  return v_ts;
end;
$$;

revoke all on function public.treino_get(text) from public;
revoke all on function public.treino_put(text, jsonb, jsonb, timestamptz) from public;
grant execute on function public.treino_get(text) to anon, authenticated;
grant execute on function public.treino_put(text, jsonb, jsonb, timestamptz) to anon, authenticated;
