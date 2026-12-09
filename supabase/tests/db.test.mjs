import { PGlite } from '@electric-sql/pglite';
import { readFileSync } from 'node:fs';
const db = new PGlite();
const U1='11111111-1111-1111-1111-111111111111', U2='22222222-2222-2222-2222-222222222222';
// Minimal stand-in for Supabase's auth schema and roles.
await db.exec(`
create role anon nologin; create role authenticated nologin;
create schema auth; create table auth.users(id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true),'')::uuid $$;
grant usage on schema auth to authenticated, anon; grant execute on function auth.uid() to authenticated, anon;
insert into auth.users values ('${U1}'),('${U2}');
`);
await db.exec(readFileSync(new URL('../migrations/20261209000000_init.sql', import.meta.url),'utf8'));
await db.exec(`grant usage on schema public to authenticated; grant select,insert,update,delete on all tables in schema public to authenticated;`);
const as = async (uid, sql, params=[]) => {
  await db.exec(`reset role; select set_config('request.jwt.claim.sub','${uid}',false); set role authenticated;`);
  try { return await db.query(sql, params); } finally { await db.exec('reset role'); }
};
const ok=(c,m)=>{console.log((c?'PASS ':'FAIL ')+m); if(!c) process.exitCode=1};
const expectErr=async(p,m)=>{try{await p;ok(false,m)}catch(e){ok(true,m+' -> '+e.message)}};

const h=(await as(U1,`insert into areas(name) values('Health') returning id`)).rows[0].id;
const s=(await as(U1,`insert into areas(name,parent_id) values('Sleep',$1) returning id`,[h])).rows[0].id;
const q=(await as(U1,`insert into areas(name,parent_id) values('Quality',$1) returning id`,[s])).rows[0].id;
ok((await as(U1,`select user_id from areas where id=$1`,[h])).rows[0].user_id===U1,'user_id defaults to auth.uid()');
ok((await as(U2,`select count(*)::int n from areas`)).rows[0].n===0,'user 2 cannot see user 1 areas');
await expectErr(as(U2,`insert into areas(name,parent_id) values('x',$1)`,[h]),'user 2 cannot attach to user 1 parent');
await expectErr(as(U1,`update areas set parent_id=$1 where id=$2`,[q,h]),'cycle rejected');
await expectErr(as(U2,`insert into areas(name,user_id) values('x','${U1}')`),'cannot insert as another user');
const id=(await as(U1,`select save_check_in(null,'2026-12-09','hi',$1::jsonb) id`,[JSON.stringify([{area_id:h,score:null,importance:5},{area_id:s,score:null,importance:4},{area_id:q,score:7,importance:3,note:' good '}])])).rows[0].id;
ok((await as(U1,`select count(*)::int n from check_in_items where check_in_id=$1`,[id])).rows[0].n===3,'save_check_in inserts items');
ok((await as(U1,`select note from check_in_items where area_id=$1`,[q])).rows[0].note==='good','note trimmed');
await as(U1,`select save_check_in($1,'2026-12-10','edit',$2::jsonb)`,[id,JSON.stringify([{area_id:q,score:8,importance:3}])]);
const r=(await as(U1,`select c.check_date::text d,c.reflection,(select count(*)::int from check_in_items i where i.check_in_id=c.id) n from check_ins c where id=$1`,[id])).rows[0];
ok(r.d==='2026-12-10'&&r.reflection==='edit'&&r.n===1,'save_check_in replaces on edit');
await expectErr(as(U2,`select save_check_in($1,'2026-12-10','x','[]')`,[id]),'user 2 cannot edit user 1 check-in');
const id2=(await as(U2,`select save_check_in(null,'2026-12-10','x','[]') id`)).rows[0].id;
await expectErr(as(U2,`select save_check_in($1,'2026-12-10','x',$2::jsonb)`,[id2,JSON.stringify([{area_id:q,score:1,importance:1}])]),'user 2 cannot rate user 1 area');
await expectErr(as(U1,`select save_check_in(null,'2026-12-10','x',$1::jsonb)`,[JSON.stringify([{area_id:q,score:11,importance:1}])]),'score over 10 rejected');
await as(U1,`select set_area_archived($1,true)`,[h]);
ok((await as(U1,`select count(*)::int n from areas where archived_at is not null`)).rows[0].n===3,'archive covers subtree');
await as(U1,`select set_area_archived($1,false)`,[h]);
ok((await as(U1,`select count(*)::int n from areas where archived_at is null`)).rows[0].n===3,'restore covers subtree');
await as(U2,`select set_area_archived($1,true)`,[h]);
ok((await as(U1,`select count(*)::int n from areas where archived_at is not null`)).rows[0].n===0,'user 2 cannot archive user 1 areas');
await as(U2,`select delete_my_account()`);
ok((await db.query(`select count(*)::int n from auth.users`)).rows[0].n===1,'delete_my_account removes only the caller');
ok((await db.query(`select count(*)::int n from check_ins where user_id='${U2}'`)).rows[0].n===0,'their data is deleted too');
ok((await db.query(`select count(*)::int n from areas where user_id='${U1}'`)).rows[0].n===3,'other user data untouched');
