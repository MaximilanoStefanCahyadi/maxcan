create table public.scan_documents (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  title text not null check (length(btrim(title)) > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (id, user_id)
);

create table public.scan_pages (
  id uuid primary key default gen_random_uuid(),
  document_id uuid not null,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  page_index integer not null check (page_index >= 0),
  raw_storage_path text not null,
  rendered_storage_path text not null,
  created_at timestamptz not null default now(),
  unique (document_id, page_index),
  foreign key (document_id, user_id)
    references public.scan_documents (id, user_id) on delete cascade,
  check (raw_storage_path like user_id::text || '/%'),
  check (rendered_storage_path like user_id::text || '/%')
);

create index scan_documents_user_updated_idx
  on public.scan_documents (user_id, updated_at desc);
create index scan_pages_document_order_idx
  on public.scan_pages (document_id, page_index);

alter table public.scan_documents enable row level security;
alter table public.scan_pages enable row level security;

grant select, insert, update, delete on public.scan_documents to authenticated;
grant select, insert, update, delete on public.scan_pages to authenticated;

create policy "Users manage their own scan documents"
  on public.scan_documents for all
  to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

create policy "Users manage their own scan pages"
  on public.scan_pages for all
  to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

create function public.touch_scan_document_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create trigger set_scan_document_updated_at
  before update on public.scan_documents
  for each row execute function public.touch_scan_document_updated_at();

create function public.touch_scan_document_for_page_change()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    update public.scan_documents
      set updated_at = now()
      where id = old.document_id;
    return old;
  end if;

  update public.scan_documents
    set updated_at = now()
    where id = new.document_id;

  if tg_op = 'UPDATE' and old.document_id <> new.document_id then
    update public.scan_documents
      set updated_at = now()
      where id = old.document_id;
  end if;

  return new;
end;
$$;

create trigger set_scan_document_updated_at_from_page
  after insert or update or delete on public.scan_pages
  for each row execute function public.touch_scan_document_for_page_change();

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('scan-pages', 'scan-pages', false, 20971520, array['image/jpeg'])
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

create policy "Users read their scan page objects"
  on storage.objects for select
  to authenticated
  using (
    bucket_id = 'scan-pages'
    and (storage.foldername(name))[1] = (select auth.uid()::text)
  );

create policy "Users upload their scan page objects"
  on storage.objects for insert
  to authenticated
  with check (
    bucket_id = 'scan-pages'
    and (storage.foldername(name))[1] = (select auth.uid()::text)
  );

create policy "Users delete their scan page objects"
  on storage.objects for delete
  to authenticated
  using (
    bucket_id = 'scan-pages'
    and (storage.foldername(name))[1] = (select auth.uid()::text)
  );
