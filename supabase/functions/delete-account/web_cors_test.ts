import {accountDeletionCors, withAccountDeletionCors} from './web_cors.ts';

Deno.test('only the configured exact HTTPS web origin receives browser CORS', () => {
  const config = 'https://driveit.pages.dev';
  const allowed = accountDeletionCors(new Request('https://supabase.test/fn', {headers:{origin:config}}), config);
  if (!allowed.allowed || allowed.headers.get('access-control-allow-origin') !== config) throw new Error('exact origin rejected');
  for (const origin of ['https://evil.pages.dev', 'https://driveit.pages.dev.evil.test', 'null', 'http://driveit.pages.dev']) {
    if (accountDeletionCors(new Request('https://supabase.test/fn', {headers:{origin}}), config).allowed) throw new Error('foreign origin accepted');
  }
});

Deno.test('missing, malformed or non-HTTPS configuration fails closed for browsers', () => {
  const request = new Request('https://supabase.test/fn', {headers:{origin:'https://driveit.pages.dev'}});
  for (const config of [undefined, '', 'http://driveit.pages.dev', 'https://driveit.pages.dev/path', 'https://driveit.pages.dev/']) {
    if (accountDeletionCors(request, config).allowed) throw new Error(`unsafe configuration accepted: ${config}`);
  }
});

Deno.test('native requests without Origin remain compatible and get no wildcard CORS', () => {
  const request = new Request('https://supabase.test/fn', {method:'POST'});
  const decision = accountDeletionCors(request, undefined);
  if (!decision.allowed || decision.headers.has('access-control-allow-origin')) throw new Error('native request policy changed');
  const response = withAccountDeletionCors(request, new Response('ok', {status:202}), undefined);
  if (response.status !== 202 || response.headers.has('access-control-allow-origin')) throw new Error('native response has broad CORS');
});

Deno.test('preflight advertises only bounded request headers and no credentials', () => {
  const origin = 'https://driveit.pages.dev';
  const request = new Request('https://supabase.test/fn', {method:'OPTIONS', headers:{origin}});
  const headers = accountDeletionCors(request, origin).headers;
  if (headers.get('access-control-allow-methods') !== 'POST, OPTIONS') throw new Error('unexpected methods');
  if (headers.has('access-control-allow-credentials')) throw new Error('credentialed CORS enabled');
  if (headers.get('access-control-allow-headers') !== 'authorization, apikey, content-type, x-client-info') throw new Error('unexpected request headers');
});
