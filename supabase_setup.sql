-- PARKLY Cloud Database Setup (Supabase / PostgreSQL)
-- Run this entire script in Supabase > SQL Editor > New query.
-- This creates the schema, signup profile trigger, helper functions and Row Level Security policies.
-- IMPORTANT: Do not expose a service_role key in app.js or in GitHub.

create extension if not exists pgcrypto;

do $$ begin
  create type public.app_role as enum ('customer','admin','booking_officer','payment_officer','gate_officer');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.slot_status as enum ('available','occupied','reserved','maintenance');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.booking_status as enum ('pending','approved','rejected','cancelled','completed');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.payment_status as enum ('pending','paid','refunded','failed');
exception when duplicate_object then null; end $$;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default 'PARKLY User',
  email text,
  role public.app_role not null default 'customer',
  created_at timestamptz not null default now()
);

create table if not exists public.parking_slots (
  id uuid primary key default gen_random_uuid(),
  label text not null unique,
  zone text default 'General',
  status public.slot_status not null default 'available',
  created_at timestamptz not null default now()
);

create table if not exists public.bookings (
  id uuid primary key default gen_random_uuid(),
  booking_code text not null unique,
  user_id uuid not null references public.profiles(id) on delete cascade,
  slot_id uuid not null references public.parking_slots(id),
  slot_label text,
  vehicle_plate text not null,
  vehicle_type text not null default 'Standard',
  start_time timestamptz not null,
  duration_hours integer not null check (duration_hours between 1 and 24),
  total_amount numeric(10,2) not null check (total_amount >= 0),
  status public.booking_status not null default 'pending',
  reviewed_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null unique references public.bookings(id) on delete cascade,
  booking_code text,
  user_id uuid not null references public.profiles(id) on delete cascade,
  amount numeric(10,2) not null check (amount >= 0),
  method text not null default 'At gate / demo',
  status public.payment_status not null default 'pending',
  processed_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.gate_logs (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references public.bookings(id) on delete cascade,
  booking_code text,
  vehicle_plate text not null,
  action text not null check (action in ('entry','exit')),
  staff_id uuid references public.profiles(id),
  staff_name text,
  created_at timestamptz not null default now()
);

-- Keep slot_label denormalized in each booking for clear history and UI display.
create or replace function public.set_booking_slot_label()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  select label into new.slot_label from public.parking_slots where id = new.slot_id;
  return new;
end; $$;
drop trigger if exists booking_slot_label_trigger on public.bookings;
create trigger booking_slot_label_trigger before insert or update of slot_id on public.bookings
for each row execute function public.set_booking_slot_label();

-- Create a profile for every new Auth user. All new accounts are customers by default.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles(id, full_name, email, role)
  values (new.id, coalesce(new.raw_user_meta_data->>'full_name','PARKLY User'), new.email, 'customer')
  on conflict (id) do nothing;
  return new;
end; $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute procedure public.handle_new_user();

-- Security-definer role lookup avoids recursive RLS on profiles.
create or replace function public.current_app_role()
returns public.app_role language sql stable security definer set search_path = public as $$
  select role from public.profiles where id = auth.uid()
$$;
create or replace function public.is_staff()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.current_app_role() <> 'customer', false)
$$;

alter table public.profiles enable row level security;
alter table public.parking_slots enable row level security;
alter table public.bookings enable row level security;
alter table public.payments enable row level security;
alter table public.gate_logs enable row level security;

-- Profiles: each user sees their own profile; Admin can view team directory.
drop policy if exists "profile self read" on public.profiles;
create policy "profile self read" on public.profiles for select to authenticated
using (id = auth.uid() or public.current_app_role() = 'admin');
drop policy if exists "profile self update" on public.profiles;
create policy "profile self update" on public.profiles for update to authenticated
using (id = auth.uid()) with check (id = auth.uid() and role = (select p.role from public.profiles p where p.id = auth.uid()));
-- No client insert/delete policy: signup trigger creates profiles; role assignment is administrator-only in SQL.

-- Parking spaces: all signed-in users can view; Admin manages spaces.
drop policy if exists "slots read authenticated" on public.parking_slots;
create policy "slots read authenticated" on public.parking_slots for select to authenticated using (true);
drop policy if exists "admin slots insert" on public.parking_slots;
create policy "admin slots insert" on public.parking_slots for insert to authenticated with check (public.current_app_role() = 'admin');
drop policy if exists "admin slots update" on public.parking_slots;
create policy "admin slots update" on public.parking_slots for update to authenticated using (public.current_app_role() = 'admin') with check (public.current_app_role() = 'admin');
drop policy if exists "admin slots delete" on public.parking_slots;
create policy "admin slots delete" on public.parking_slots for delete to authenticated using (public.current_app_role() = 'admin');

-- Bookings: customers access their own rows; booking team/Admin can review all.
drop policy if exists "booking read scoped" on public.bookings;
create policy "booking read scoped" on public.bookings for select to authenticated
using (user_id = auth.uid() or public.current_app_role() in ('admin','booking_officer','payment_officer','gate_officer'));
drop policy if exists "customer create booking" on public.bookings;
create policy "customer create booking" on public.bookings for insert to authenticated
with check (user_id = auth.uid() and status = 'pending');
drop policy if exists "booking staff update" on public.bookings;
create policy "booking staff update" on public.bookings for update to authenticated
using (public.current_app_role() in ('admin','booking_officer','gate_officer'))
with check (public.current_app_role() in ('admin','booking_officer','gate_officer'));

-- Payments: customer sees own payment rows; Payment Officer/Admin manage all.
drop policy if exists "payment read scoped" on public.payments;
create policy "payment read scoped" on public.payments for select to authenticated
using (user_id = auth.uid() or public.current_app_role() in ('admin','payment_officer','gate_officer'));
drop policy if exists "payment staff insert" on public.payments;
create policy "payment staff insert" on public.payments for insert to authenticated
with check (public.current_app_role() in ('admin','booking_officer','payment_officer'));
drop policy if exists "payment staff update" on public.payments;
create policy "payment staff update" on public.payments for update to authenticated
using (public.current_app_role() in ('admin','payment_officer'))
with check (public.current_app_role() in ('admin','payment_officer'));

-- Gate officers/Admin can read and create gate records; customers cannot.
drop policy if exists "gate read staff" on public.gate_logs;
create policy "gate read staff" on public.gate_logs for select to authenticated
using (public.current_app_role() in ('admin','gate_officer'));
drop policy if exists "gate insert staff" on public.gate_logs;
create policy "gate insert staff" on public.gate_logs for insert to authenticated
with check (public.current_app_role() in ('admin','gate_officer') and staff_id = auth.uid());

-- Starter spaces (safe to re-run).
insert into public.parking_slots(label,zone,status) values
('A-01','Zone A','available'),('A-02','Zone A','available'),('A-03','Zone A','occupied'),('A-04','Zone A','available'),
('B-01','Zone B','available'),('B-02','Zone B','maintenance'),('B-03','Zone B','available'),('B-04','Zone B','available'),
('C-01','Zone C','occupied'),('C-02','Zone C','available'),('C-03','Zone C','available'),('C-04','Zone C','available')
on conflict (label) do nothing;

-- AFTER creating accounts through the app, promote the intended staff accounts using their email:
-- Replace the example emails with the real team emails and run the statements separately.
-- update public.profiles set role='admin' where email='admin@example.com';
-- update public.profiles set role='booking_officer' where email='booking@example.com';
-- update public.profiles set role='payment_officer' where email='payments@example.com';
-- update public.profiles set role='gate_officer' where email='gate@example.com';

-- Optional: create a first Admin after registering your own account:
-- update public.profiles set role='admin' where email='YOUR_EMAIL@example.com';

-- -----------------------------------------------------------------------------
-- PARKLY HARDENING PATCH (atomic booking, review and gate operations)
-- These RPC functions perform multi-step operations in one database transaction.
-- They are SECURITY DEFINER so the functions can safely update related rows while
-- the caller is still authenticated and checked against their application role.
-- -----------------------------------------------------------------------------

-- Prevent direct profile edits from changing sensitive profile fields.
drop policy if exists "profile self update" on public.profiles;

-- Keep staff booking updates out of the browser. Status changes go through review_booking.
drop policy if exists "booking staff update" on public.bookings;

create or replace function public.create_booking(
  p_slot_id uuid,
  p_booking_code text,
  p_vehicle_plate text,
  p_vehicle_type text,
  p_start_time timestamptz,
  p_duration_hours integer
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_slot public.parking_slots%rowtype;
  v_booking_id uuid;
begin
  if v_user is null then raise exception 'You must sign in first.'; end if;
  if public.current_app_role() <> 'customer' then raise exception 'Only customer accounts can create bookings.'; end if;
  if p_duration_hours is null or p_duration_hours < 1 or p_duration_hours > 24 then
    raise exception 'Duration must be between 1 and 24 hours.';
  end if;
  if p_start_time is null or p_start_time <= now() then raise exception 'Booking start time must be in the future.'; end if;
  if length(trim(coalesce(p_vehicle_plate,''))) < 3 then raise exception 'Please enter a valid vehicle plate.'; end if;
  if length(trim(coalesce(p_booking_code,''))) < 6 then raise exception 'Invalid booking reference.'; end if;

  -- Serialize attempts for the same space to prevent simultaneous overlapping bookings.
  perform pg_advisory_xact_lock(hashtextextended(p_slot_id::text, 0));
  select * into v_slot from public.parking_slots where id = p_slot_id for update;
  if not found then raise exception 'Parking space was not found.'; end if;
  if v_slot.status <> 'available' then raise exception 'This parking space is not currently available.'; end if;

  if exists (
    select 1 from public.bookings b
    where b.slot_id = p_slot_id
      and b.status in ('pending','approved')
      and tstzrange(b.start_time, b.start_time + make_interval(hours => b.duration_hours), '[)')
          && tstzrange(p_start_time, p_start_time + make_interval(hours => p_duration_hours), '[)')
  ) then
    raise exception 'This parking space is already booked during the selected time. Choose another time or space.';
  end if;

  insert into public.bookings(booking_code,user_id,slot_id,vehicle_plate,vehicle_type,start_time,duration_hours,total_amount,status)
  values (p_booking_code,v_user,p_slot_id,upper(trim(p_vehicle_plate)),coalesce(nullif(trim(p_vehicle_type),''),'Standard'),p_start_time,p_duration_hours,p_duration_hours * 1.50,'pending')
  returning id into v_booking_id;
  return v_booking_id;
end;
$$;

create or replace function public.review_booking(p_booking_id uuid, p_decision text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_booking public.bookings%rowtype;
begin
  if auth.uid() is null then raise exception 'You must sign in first.'; end if;
  if public.current_app_role() not in ('admin','booking_officer') then raise exception 'You are not allowed to review bookings.'; end if;
  if p_decision not in ('approved','rejected') then raise exception 'Invalid booking decision.'; end if;
  select * into v_booking from public.bookings where id=p_booking_id for update;
  if not found then raise exception 'Booking was not found.'; end if;
  if v_booking.status <> 'pending' then raise exception 'Only pending bookings can be reviewed.'; end if;

  update public.bookings set status=p_decision, reviewed_by=auth.uid(), updated_at=now() where id=p_booking_id;
  if p_decision='approved' then
    insert into public.payments(booking_id,booking_code,user_id,amount,method,status)
    values(v_booking.id,v_booking.booking_code,v_booking.user_id,v_booking.total_amount,'At gate / demo','pending')
    on conflict (booking_id) do nothing;
  end if;
end;
$$;

create or replace function public.record_gate_movement(p_booking_id uuid, p_action text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_booking public.bookings%rowtype;
  v_last_action text;
  v_paid boolean;
begin
  if auth.uid() is null then raise exception 'You must sign in first.'; end if;
  if public.current_app_role() not in ('admin','gate_officer') then raise exception 'Only Gate Officer or Admin can record gate movements.'; end if;
  if p_action not in ('entry','exit') then raise exception 'Invalid gate action.'; end if;

  select * into v_booking from public.bookings where id=p_booking_id for update;
  if not found then raise exception 'Booking was not found.'; end if;
  perform pg_advisory_xact_lock(hashtextextended(v_booking.slot_id::text, 0));
  select action into v_last_action from public.gate_logs where booking_id=p_booking_id order by created_at desc,id desc limit 1;
  select exists(select 1 from public.payments where booking_id=p_booking_id and status='paid') into v_paid;

  if p_action='entry' then
    if v_booking.status <> 'approved' then raise exception 'This booking has not been approved.'; end if;
    if not v_paid then raise exception 'Payment must be confirmed before entry.'; end if;
    if v_last_action='entry' then raise exception 'This vehicle is already recorded inside.'; end if;
    update public.parking_slots set status='occupied' where id=v_booking.slot_id;
  else
    if v_last_action is distinct from 'entry' then raise exception 'No active vehicle entry was found for this booking.'; end if;
    update public.parking_slots set status='available' where id=v_booking.slot_id;
    update public.bookings set status='completed',updated_at=now() where id=p_booking_id;
  end if;

  insert into public.gate_logs(booking_id,booking_code,vehicle_plate,action,staff_id,staff_name)
  values(v_booking.id,v_booking.booking_code,v_booking.vehicle_plate,p_action,auth.uid(),
         (select full_name from public.profiles where id=auth.uid()));
end;
$$;

revoke all on function public.create_booking(uuid,text,text,text,timestamptz,integer) from public;
revoke all on function public.review_booking(uuid,text) from public;
revoke all on function public.record_gate_movement(uuid,text) from public;
grant execute on function public.create_booking(uuid,text,text,text,timestamptz,integer) to authenticated;
grant execute on function public.review_booking(uuid,text) to authenticated;
grant execute on function public.record_gate_movement(uuid,text) to authenticated;

-- Update timestamps consistently for payment rows.
create or replace function public.touch_updated_at()
returns trigger language plpgsql set search_path=public as $$
begin new.updated_at=now(); return new; end; $$;
drop trigger if exists payments_touch_updated_at on public.payments;
create trigger payments_touch_updated_at before update on public.payments
for each row execute function public.touch_updated_at();

-- Least-privilege table grants: sensitive writes are available only through the
-- validated RPC functions above. Payment staff can update payment outcome only.
drop policy if exists "slots read authenticated" on public.parking_slots;
create policy "slots are publicly readable" on public.parking_slots for select to anon, authenticated using (true);

revoke insert, update on public.bookings from anon, authenticated;
revoke insert, update on public.gate_logs from anon, authenticated;
revoke insert, update on public.payments from anon, authenticated;
revoke update on public.profiles from anon, authenticated;
grant update(status, processed_by, updated_at) on public.payments to authenticated;

-- Explicit API privileges (RLS still decides which rows each role can access).
grant usage on schema public to anon, authenticated;
grant select on public.parking_slots to anon;
grant select on public.profiles, public.parking_slots, public.bookings, public.payments, public.gate_logs to authenticated;
grant insert, update, delete on public.parking_slots to authenticated;
