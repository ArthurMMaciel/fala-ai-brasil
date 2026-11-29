import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import ts from 'typescript';

// Edge Function anon-complaint (ADR-0030): IP, HMAC, corpo e erros. Nenhuma rede.
const src = readFileSync('supabase/functions/anon-complaint/anon.ts', 'utf8');
const out = ts.transpileModule(src, { compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.ES2022 } }).outputText;
const anon = await import(`data:text/javascript;base64,${Buffer.from(out).toString('base64')}`);

test('IP: primeiro endereço de x-forwarded-for, ou x-real-ip, ou vazio', () => {
  assert.equal(anon.clientIp(new Headers({ 'x-forwarded-for': '203.0.113.7, 10.0.0.1' })), '203.0.113.7');
  assert.equal(anon.clientIp(new Headers({ 'x-real-ip': '198.51.100.2' })), '198.51.100.2');
  assert.equal(anon.clientIp(new Headers()), '');
});

test('HMAC: 32 hex, estável no dia, muda com o dia e com o IP, sem conter o IP', async () => {
  const s = 'x'.repeat(40);
  const a = await anon.ipHmac(s, '203.0.113.7', '2026-11-29');
  assert.match(a, /^[0-9a-f]{32}$/);
  assert.equal(a, await anon.ipHmac(s, '203.0.113.7', '2026-11-29'));
  assert.notEqual(a, await anon.ipHmac(s, '203.0.113.7', '2026-11-30'));
  assert.notEqual(a, await anon.ipHmac(s, '203.0.113.8', '2026-11-29'));
  assert.ok(!a.includes('203'));
});

test('corpo: exige objeto complaint e share booleano; recusa grande e inválido', () => {
  assert.deepEqual(anon.parseBody(JSON.stringify({ complaint: { title: 't' }, share: true })), { ok: true, complaint: { title: 't' }, share: true });
  assert.equal(anon.parseBody(JSON.stringify({ complaint: { title: 't' } })).ok, false);
  assert.equal(anon.parseBody(JSON.stringify({ complaint: [], share: true })).ok, false);
  assert.equal(anon.parseBody('{').ok, false);
  assert.equal(anon.parseBody(JSON.stringify({ complaint: { t: 'x'.repeat(anon.MAX_BODY) }, share: true })).ok, false);
});

test('erro: P0001 vai ao site; outro erro vira mensagem genérica sem detalhe do banco', () => {
  assert.deepEqual(anon.dbError({ code: 'P0001', message: 'Muitos envios agora. Tente de novo mais tarde.' }),
    { http: 400, body: { status: 'invalid', message: 'Muitos envios agora. Tente de novo mais tarde.' } });
  const other = anon.dbError({ code: '42501', message: 'permission denied for function anon_create_complaint' });
  assert.equal(other.http, 500);
  assert.ok(!other.body.message.includes('permission'));
});
