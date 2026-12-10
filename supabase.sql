create table if not exists public.song_profiles (
  user_id uuid primary key references auth.users (id) on delete cascade,
  partner_name text not null check (char_length(btrim(partner_name)) between 1 and 80),
  partner_user_id uuid references auth.users (id) on delete set null,
  partner_avatar_path text,
  updated_at timestamptz not null default now()
);

alter table public.song_profiles
  add column if not exists partner_user_id uuid references auth.users (id) on delete set null;
alter table public.song_profiles
  add column if not exists partner_avatar_path text;

alter table public.songs add column if not exists link text;

drop policy if exists "Users can delete their own songs" on public.songs;
revoke delete on public.songs from authenticated;

alter table public.song_profiles enable row level security;

grant select, insert, update on public.song_profiles to authenticated;

drop policy if exists "Signed-in users can read song names" on public.song_profiles;
create policy "Signed-in users can read song names"
  on public.song_profiles for select to authenticated
  using (true);

drop policy if exists "Users can create their own song profile" on public.song_profiles;
create policy "Users can create their own song profile"
  on public.song_profiles for insert to authenticated
  with check (auth.uid() = user_id);

drop policy if exists "Users can update their own song profile" on public.song_profiles;
create policy "Users can update their own song profile"
  on public.song_profiles for update to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

create table if not exists public.song_messages (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references auth.users (id) on delete cascade,
  recipient_id uuid not null references auth.users (id) on delete cascade,
  message text not null check (char_length(btrim(message)) between 1 and 280),
  send_day date not null,
  sent_at timestamptz not null default now(),
  constraint song_messages_not_self check (sender_id <> recipient_id),
  constraint song_messages_one_per_day unique (sender_id, send_day)
);

create index if not exists song_messages_recipient_sent_at_idx
  on public.song_messages (recipient_id, sent_at desc);
create index if not exists song_messages_sender_sent_at_idx
  on public.song_messages (sender_id, sent_at desc);

alter table public.song_messages enable row level security;
grant select, insert on public.song_messages to authenticated;

drop policy if exists "Participants can read song messages" on public.song_messages;
create policy "Participants can read song messages"
  on public.song_messages for select to authenticated
  using (auth.uid() = sender_id or auth.uid() = recipient_id);

drop policy if exists "Paired users can send messages" on public.song_messages;
create policy "Paired users can send messages"
  on public.song_messages for insert to authenticated
  with check (
    auth.uid() = sender_id
    and exists (
      select 1
      from public.song_profiles sender_profile
      join public.song_profiles recipient_profile
        on sender_profile.partner_user_id = recipient_profile.user_id
       and recipient_profile.partner_user_id = sender_profile.user_id
      where sender_profile.user_id = auth.uid()
        and recipient_profile.user_id = recipient_id
    )
  );

drop table if exists public.push_subscriptions;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'song-avatars',
  'song-avatars',
  false,
  2097152,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update
  set public = false,
      file_size_limit = 2097152,
      allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp'];

drop policy if exists "Signed-in users can view song avatars" on storage.objects;
create policy "Signed-in users can view song avatars"
  on storage.objects for select to authenticated
  using (bucket_id = 'song-avatars');

drop policy if exists "Users can upload their partner avatars" on storage.objects;
create policy "Users can upload their partner avatars"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'song-avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "Users can delete their partner avatars" on storage.objects;
create policy "Users can delete their partner avatars"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'song-avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
  );
