create table public.monthly_budgets (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  month date not null check (extract(day from month) = 1),
  category_id uuid,
  amount numeric(14,2) not null check (amount >= 0),
  constraint monthly_budgets_owner_month_category_key unique nulls not distinct (user_id, month, category_id),
  foreign key (user_id, category_id) references public.categories(user_id, id)
);
alter table public.monthly_budgets enable row level security;
create policy own_rows on public.monthly_budgets for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
revoke all on public.monthly_budgets from anon;
grant select, insert, update, delete on public.monthly_budgets to authenticated;
create index monthly_budgets_user_category on public.monthly_budgets(user_id, category_id);

