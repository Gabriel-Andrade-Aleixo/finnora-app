-- Schema already created in Finnora on 24/12/2026; use for a new database only.
create table public.accounts (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
 name text not null check (length(trim(name)) > 0),
 opening_balance numeric(14,2) not null default 0,
 unique (user_id,id)
);
create table public.categories (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
 name text not null check (length(trim(name)) > 0),
 unique (user_id,id)
);
create table public.transactions (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
 account_id uuid not null, category_id uuid,
 kind text not null check (kind in ('income','expense')),
 amount numeric(14,2) not null check (amount > 0),
 description text not null,
 occurred_on date not null default current_date,
 foreign key (user_id,account_id) references public.accounts(user_id,id),
 foreign key (user_id,category_id) references public.categories(user_id,id)
);
alter table public.accounts enable row level security;
alter table public.categories enable row level security;
alter table public.transactions enable row level security;
create policy own_rows on public.accounts for all to authenticated
 using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy own_rows on public.categories for all to authenticated
 using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy own_rows on public.transactions for all to authenticated
 using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
revoke all on public.accounts, public.categories, public.transactions from anon;
grant select, insert, update, delete on public.accounts, public.categories, public.transactions to authenticated;
create index transactions_user_date on public.transactions(user_id, occurred_on);
