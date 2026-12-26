-- Credit commitments are separate from cash movements. Existing rows retain their
-- historic semantics, and old clients do not overwrite unknown payment methods.
create table public.credit_purchases (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  card_name text not null check (length(trim(card_name)) between 1 and 80),
  description text not null check (length(trim(description)) between 1 and 160),
  category_id uuid,
  amount numeric(14,2) not null check (amount > 0),
  paid_before numeric(14,2) not null default 0 check (paid_before >= 0 and paid_before <= amount),
  purchased_on date not null,
  due_on date not null check (due_on >= purchased_on),
  installment_no integer not null default 1,
  installments integer not null default 1 check (installments between 1 and 60),
  check (installment_no between 1 and installments),
  unique(user_id,id),
  foreign key(user_id,category_id) references public.categories(user_id,id)
);
alter table public.credit_purchases enable row level security;
create policy own_rows on public.credit_purchases for all to authenticated
  using ((select auth.uid())=user_id) with check ((select auth.uid())=user_id);
revoke all on public.credit_purchases from anon;
grant select,insert,update,delete on public.credit_purchases to authenticated;
create index credit_purchases_owner_due on public.credit_purchases(user_id,due_on);

alter table public.transactions
  add column payment_method text not null default 'unknown'
    check (payment_method in ('unknown','debit','pix','cash','other','cardPayment')),
  add column credit_purchase_id uuid,
  add constraint transactions_credit_owner_fk
    foreign key (user_id,credit_purchase_id) references public.credit_purchases(user_id,id),
  add constraint transactions_card_payment_valid
    check ((payment_method = 'cardPayment') = (credit_purchase_id is not null)
        and (credit_purchase_id is null or kind = 'expense'));
create index transactions_credit_purchase on public.transactions(user_id,credit_purchase_id)
  where credit_purchase_id is not null;

-- A payment itself is a single ledger transaction; never create a second cash
-- movement when recording its allocation. Serialize competing allocations by
-- locking the commitment. UUID upserts remain safe after lost acknowledgements.
create function public.validate_credit_payment() returns trigger
language plpgsql security invoker set search_path = '' as $$
declare p public.credit_purchases%rowtype; allocated numeric;
begin
  if new.credit_purchase_id is null then
    return new;
  end if;
  select * into p from public.credit_purchases
    where user_id=new.user_id and id=new.credit_purchase_id for update;
  if not found then raise exception 'Compra de crédito indisponível'; end if;
  select coalesce(sum(amount),0) into allocated from public.transactions
    where user_id=new.user_id and credit_purchase_id=new.credit_purchase_id
      and id<>new.id;
  if p.paid_before + allocated + new.amount > p.amount then
    raise exception 'Pagamento maior que o saldo pendente' using errcode='23514';
  end if;
  return new;
end $$;
create trigger validate_credit_payment before insert or update on public.transactions
for each row execute function public.validate_credit_payment();
revoke all on function public.validate_credit_payment() from public,anon;
grant execute on function public.validate_credit_payment() to authenticated;

-- Reducing an existing purchase cannot invalidate recorded allocations.
create function public.validate_credit_purchase() returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  if new.paid_before + (select coalesce(sum(amount),0) from public.transactions
    where user_id=new.user_id and credit_purchase_id=new.id) > new.amount then
    raise exception 'Compra menor que os pagamentos registrados' using errcode='23514';
  end if;
  return new;
end $$;
create trigger validate_credit_purchase before update on public.credit_purchases
for each row execute function public.validate_credit_purchase();
revoke all on function public.validate_credit_purchase() from public,anon;
grant execute on function public.validate_credit_purchase() to authenticated;
