import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { app } from '../src/app.js';

let server;
let base;

before(async () => {
  server = app.listen(0);
  await new Promise((resolve) => server.once('listening', resolve));
  base = `http://127.0.0.1:${server.address().port}/api/items`;
});

after(() => server.close());

test('create and read an item', async () => {
  const created = await fetch(base, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ name: 'Pen' }),
  });
  assert.equal(created.status, 201);
  const { id } = await created.json();
  const read = await fetch(`${base}/${id}`);
  assert.equal((await read.json()).name, 'Pen');
});

test('rejects an empty name', async () => {
  const res = await fetch(base, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ name: '' }),
  });
  assert.equal(res.status, 400);
});

test('unknown item', async () => {
  assert.equal((await fetch(`${base}/999999`)).status, 404);
});
