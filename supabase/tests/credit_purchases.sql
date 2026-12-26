begin;
insert into auth.users(id,email,created_at,updated_at) values
 ('3fc15b6b-65c2-4abe-8113-2ef51748dee1','finnora-credit-test-a@example.invalid',now(),now()),
 ('3fc15b6b-65c2-4abe-8113-2ef51748dee2','finnora-credit-test-b@example.invalid',now(),now());
set local role authenticated;
select set_config('request.jwt.claim.sub','3fc15b6b-65c2-4abe-8113-2ef51748dee1',true);
insert into public.accounts(id,name,opening_balance) values ('3fc15b6b-65c2-4abe-8113-2ef51748dea1','QA Banco',500);
insert into public.categories(id,name) values ('3fc15b6b-65c2-4abe-8113-2ef51748deb1','QA Vestuário');
insert into public.credit_purchases(id,card_name,description,category_id,amount,purchased_on,due_on) values
 ('3fc15b6b-65c2-4abe-8113-2ef51748dec1','QA cartão','QA compra','3fc15b6b-65c2-4abe-8113-2ef51748deb1',300,'2026-12-26','2027-01-10');
insert into public.transactions(id,account_id,kind,amount,description,payment_method,occurred_on) values
 ('3fc15b6b-65c2-4abe-8113-2ef51748ded1','3fc15b6b-65c2-4abe-8113-2ef51748dea1','expense',50,'QA débito','debit','2026-12-26');
insert into public.transactions(id,account_id,kind,amount,description,payment_method,credit_purchase_id,occurred_on) values
 ('3fc15b6b-65c2-4abe-8113-2ef51748ded2','3fc15b6b-65c2-4abe-8113-2ef51748dea1','expense',100,'QA baixa','cardPayment','3fc15b6b-65c2-4abe-8113-2ef51748dec1','2026-12-26')
on conflict(id) do update set amount=excluded.amount;
insert into public.transactions(id,account_id,kind,amount,description,payment_method,credit_purchase_id,occurred_on) values
 ('3fc15b6b-65c2-4abe-8113-2ef51748ded2','3fc15b6b-65c2-4abe-8113-2ef51748dea1','expense',100,'QA baixa','cardPayment','3fc15b6b-65c2-4abe-8113-2ef51748dec1','2026-12-26')
on conflict(id) do update set amount=excluded.amount;
do $$begin
 if (select sum(amount) from public.transactions where credit_purchase_id='3fc15b6b-65c2-4abe-8113-2ef51748dec1') <> 100 then raise exception 'duplicate payment'; end if;
 begin
 insert into public.transactions(account_id,kind,amount,description,payment_method,credit_purchase_id) values
 ('3fc15b6b-65c2-4abe-8113-2ef51748dea1','expense',200.01,'QA invalid','cardPayment','3fc15b6b-65c2-4abe-8113-2ef51748dec1');
 raise exception 'overpayment accepted';
 exception when check_violation then null; end;
end$$;
insert into public.transactions(id,account_id,kind,amount,description) values
 ('3fc15b6b-65c2-4abe-8113-2ef51748ded3','3fc15b6b-65c2-4abe-8113-2ef51748dea1','expense',25,'QA previous');
update public.transactions set payment_method='cardPayment',credit_purchase_id='3fc15b6b-65c2-4abe-8113-2ef51748dec1'
 where id='3fc15b6b-65c2-4abe-8113-2ef51748ded3';
do $$begin
 if (select count(*) from public.transactions) <> 3 then raise exception 'cash duplicated'; end if;
 if (select sum(amount) from public.transactions) <> 175 then raise exception 'cash total mismatch'; end if;
 if (select sum(amount) from public.transactions where credit_purchase_id='3fc15b6b-65c2-4abe-8113-2ef51748dec1') <> 125 then raise exception 'allocated total mismatch'; end if;
 begin
 update public.credit_purchases set amount=124.99 where id='3fc15b6b-65c2-4abe-8113-2ef51748dec1';
 raise exception 'purchase below payments accepted';
 exception when check_violation then null; end;
end$$;
select set_config('request.jwt.claim.sub','3fc15b6b-65c2-4abe-8113-2ef51748dee2',true);
do $$begin
 if exists(select 1 from public.credit_purchases) then raise exception 'owner isolation failed'; end if;
 if exists(select 1 from public.transactions) then raise exception 'cash isolation failed'; end if;
end$$;
reset role;
set local role anon;
do $$begin
 begin perform id from public.credit_purchases limit 1;raise exception 'anon access';exception when insufficient_privilege then null;end;
end$$;
reset role;
rollback;
