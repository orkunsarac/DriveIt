import { readFile, writeFile } from 'node:fs/promises'
import { createHash } from 'node:crypto'
const file = new URL('../supabase/prod/p2_auth_contract_snapshot.json', import.meta.url)
const source = 'https://api.supabase.com/api/v1-json'
const names = ['smtp_host','smtp_port','smtp_user','smtp_pass','smtp_admin_email','smtp_sender_name','site_url','uri_allow_list','mailer_templates_confirmation_content','mailer_templates_recovery_content']
if (process.argv.includes('--refresh-public-schema')) {
  const response = await fetch(source, { redirect: 'error', signal: AbortSignal.timeout(20000) })
  if (!response.ok) throw new Error('public_schema_fetch_failed')
  const text = await response.text(), doc = JSON.parse(text)
  const endpoint = '/v1/projects/{ref}/config/auth', api = doc.paths[endpoint]
  const patch = doc.components.schemas[api.patch.requestBody.content['application/json'].schema.$ref.split('/').pop()]
  const get = doc.components.schemas[api.get.responses['200'].content['application/json'].schema.$ref.split('/').pop()]
  const fields = Object.fromEntries(names.map(name => [name, { patch: patch.properties[name], get: get.properties[name] }]))
  await writeFile(file, JSON.stringify({ source, endpoint, contractVersion: 1, schemaSha256: createHash('sha256').update(text).digest('hex'), fields, secretReadbackGuarantee: false }, null, 2)+'\n')
}
const snapshot = JSON.parse(await readFile(file, 'utf8'))
if (snapshot.source !== source || snapshot.endpoint !== '/v1/projects/{ref}/config/auth' || snapshot.secretReadbackGuarantee !== false || !/^[a-f0-9]{64}$/.test(snapshot.schemaSha256) || Object.keys(snapshot.fields).length !== 10) throw new Error('invalid_contract_snapshot')
for (const name of names) {
  for (const mode of ['patch','get']) {
    const field = snapshot.fields[name]?.[mode]
    if (field?.type !== 'string' || field.nullable !== true) throw new Error('field_contract_mismatch_'+name)
  }
}
console.log('PASS: 10 approved fields match public Supabase Management API string/null contract; secret readback not guaranteed')
