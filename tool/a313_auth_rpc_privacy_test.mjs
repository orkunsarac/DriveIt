import assert from 'node:assert/strict';
import { createHmac, randomUUID } from 'node:crypto';

const base = 'http://127.0.0.1:64931';
const anon = process.env.A313_ANON_KEY;
const service = process.env.A313_SERVICE_ROLE_KEY;
const jwtSecret = process.env.A313_JWT_SECRET;
assert(anon && service && jwtSecret, 'Supply credentials from the isolated local CLI only');

async function request(path, { token = anon, method = 'GET', body, headers } = {}) {
  const response = await fetch(base + path, {
    method,
    headers: { apikey: token === service ? service : anon, Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json', ...headers },
    body: body === undefined ? undefined : JSON.stringify(body),
    signal: AbortSignal.timeout(10000),
  });
  const text = await response.text();
  return { status: response.status, body: text ? JSON.parse(text) : null };
}

const rpc = (name, token, body, headers) => request(`/rest/v1/rpc/${name}`,
  { token, method: 'POST', body, headers });
const expect = (label, response, status) => {
  assert.equal(response.status, status, `${label}: ${response.body?.code ?? response.body?.error ?? ''}`);
  console.log(`PASS ${label}`);
};

async function user() {
  const username = `a313_${randomUUID().slice(0, 10).replaceAll('-', '')}`;
  const email = `${username}@example.com`;
  const password = randomUUID();
  const created = await request('/auth/v1/admin/users', { token: service, method: 'POST',
    body: { email, password, email_confirm: true, user_metadata: { username } } });
  assert.equal(created.status, 200, 'Synthetic local Auth admin fixture creation');
  // Signup and the email provider remain disabled. PostgREST and Storage
  // accept only a signed, short-lived fixture token for this local Auth user.
  const encode = value => Buffer.from(JSON.stringify(value)).toString('base64url');
  const unsigned = `${encode({ alg: 'HS256', typ: 'JWT' })}.${encode({
    sub: created.body.id, role: 'authenticated', aud: 'authenticated', exp: Math.floor(Date.now() / 1000) + 300,
  })}`;
  const signature = createHmac('sha256', jwtSecret).update(unsigned).digest('base64url');
  return { id: created.body.id, username, token: `${unsigned}.${signature}` };
}

const a = await user();
const b = await user();
const missing = randomUUID();
for (const token of [anon, a.token]) {
  for (const id of [a.id, b.id, missing]) {
    const denied = await rpc('account_deletion_active', token, { p_owner: id });
    expect('public deletion RPC absent', denied, 404);
    assert.equal(denied.body.code, 'PGRST202');
  }
}
const hidden = await rpc('account_deletion_active', a.token, { p_owner: b.id }, { 'Content-Profile': 'driveit_private' });
expect('private schema rejected by PostgREST', hidden, 406);
assert.equal(hidden.body.code, 'PGRST106');

const profiles = '/rest/v1/profiles?select=id,username,display_name';
const own = await request(profiles, { token: a.token });
assert.deepEqual(own.body.map(row => [row.id, row.username]), [[a.id, a.username]]);
expect('Auth profile trigger and own-only profile read', own, 200);
const patch = async id => request(`${profiles}&id=eq.${id}`, { token: a.token, method: 'PATCH',
  headers: { Prefer: 'return=representation' }, body: { display_name: 'Synthetic A313' } });
assert.equal((await patch(a.id)).body[0].display_name, 'Synthetic A313');
assert.deepEqual((await patch(b.id)).body, []);
console.log('PASS own profile update and foreign profile update denied');
assert.equal((await rpc('is_username_available', anon, { candidate: a.username })).body, false);
assert.equal((await rpc('is_username_available', anon, { candidate: 'a313_available' })).body, true);
console.log('PASS signup username availability');

const time = new Date().toISOString();
const created = await request('/rest/v1/world_publishes?select=id', { token: b.token, method: 'POST',
  headers: { Prefer: 'return=representation' }, body: {
  local_drive_id: randomUUID(), started_at: time, ended_at: time, distance_meters: 1, world_rules_version: 1,
} });
expect('own pending publication insert', created, 201);
const [{ id: publish }] = created.body;
const readPublish = token => request(`/rest/v1/world_publishes?id=eq.${publish}&select=id`, { token });
assert.deepEqual((await readPublish(a.token)).body, []);
assert.deepEqual((await readPublish(b.token)).body, [{ id: publish }]);
console.log('PASS publication RLS');
const bucketPath = '/storage/v1/bucket/world-drive-sources';
const bucket = await request(bucketPath, { token: service });
if (bucket.status === 404 || bucket.body?.error === 'Bucket not found') {
  const setup = await request('/storage/v1/bucket', { token: service, method: 'POST',
    body: { id: 'world-drive-sources', name: 'world-drive-sources', public: false } });
  assert.ok([200, 201].includes(setup.status), `Local Storage bucket setup: ${setup.status}`);
} else {
  assert.equal(bucket.status, 200, 'Local Storage bucket lookup');
  assert.equal(bucket.body.public, false, 'Local fixture bucket must be private');
}
const upload = (token, path) => request(`/storage/v1/object/world-drive-sources/${path}`,
  { token, method: 'POST', body: { synthetic: true } });
const uploaded = await upload(b.token, `${b.id}/${publish}.json`);
assert.ok([200, 201].includes(uploaded.status), `Own upload: ${uploaded.status} ${uploaded.body?.error ?? ''}`);
assert.ok([400, 403].includes((await upload(a.token, `${b.id}/denied.json`)).status));
console.log('PASS Storage own upload and foreign upload rejected');

const attach = (token, id) => rpc('attach_world_publish_source', token, {
  p_publish_id: id, p_source_schema_version: 1, p_telemetry_version: 1,
  p_drive_score_algorithm_version: 1, p_raw_route_point_count: 2, p_telemetry_point_count: 2,
});
expect('own publication source attach', await attach(b.token, publish), 200);
assert.deepEqual(await attach(a.token, publish), await attach(a.token, missing));
console.log('PASS foreign and absent publication give identical RPC errors');
for (const id of [publish, missing]) {
  const fixture = await upload(a.token, `${a.id}/${id}.json`);
  assert.ok([200, 201].includes(fixture.status), 'Caller-owned Storage fixture');
}
const foreignAttach = await attach(a.token, publish);
assert.equal(foreignAttach.body.message, 'Publish is unavailable or source is already attached');
assert.deepEqual(foreignAttach, await attach(a.token, missing));
console.log('PASS caller-owned source cannot attach to a foreign publication');
const viewport = { p_south: 40, p_north: 40.1, p_west: 29, p_east: 29.1, p_zoom: 11 };
expect('authenticated Planet viewport', await rpc('read_planet_viewport', a.token, viewport), 200);
expect('anonymous Planet viewport denied', await rpc('read_planet_viewport', anon, viewport), 401);
const group = await rpc('phase8_group_command', a.token, { p_action: 'create' });
expect('Group Drive disabled', group, 403);
assert.equal(group.body.message, 'group_feature_disabled');
assert.equal((await rpc('phase8_group_topic_authorized', a.token, {})).body, false);
console.log('PASS Group Drive Realtime authorization denied');

const deletion = await rpc('account_deletion_request', service,
  { p_owner: b.id, p_id: randomUUID(), p_hash: 'a'.repeat(64) });
expect('service-only D5 request for synthetic owner', deletion, 200);
assert.equal(deletion.body.state, 'pending');
assert.deepEqual((await readPublish(b.token)).body, []);
assert.deepEqual((await request(profiles, { token: b.token })).body, []);
expect('D5 lock fences Planet', await rpc('read_planet_viewport', b.token, viewport), 403);
assert.ok([400, 403].includes((await upload(b.token, `${b.id}/deletion-denied.json`)).status));
assert.deepEqual(await attach(a.token, publish), await attach(a.token, missing));
console.log('PASS D5 fences profile, publication and Storage without foreign RPC error disclosure');
