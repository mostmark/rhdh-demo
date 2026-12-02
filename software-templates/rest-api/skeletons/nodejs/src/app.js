import express from 'express';

// Items are kept in memory (they are gone after a restart).
const items = new Map();
let nextId = 0;

function add({ name, description }) {
  const item = { id: ++nextId, name, description };
  items.set(item.id, item);
  return item;
}

add({ name: 'Coffee mug', description: 'White, 300 ml' });
add({ name: 'Notebook', description: 'A5, dotted' });

// name is required, 1 to 100 characters; description optional
function invalid(body) {
  if (!body || typeof body.name !== 'string' || body.name.trim() === '' || body.name.length > 100) {
    return 'name is required (1-100 characters)';
  }
  if (body.description !== undefined && body.description !== null && typeof body.description !== 'string') {
    return 'description must be a string';
  }
  return null;
}

export const app = express();
app.use(express.json());

app.get('/health', (req, res) => res.json({ status: 'UP' }));

const api = express.Router();

api.get('/', (req, res) => res.json([...items.values()]));

api.get('/:id', (req, res) => {
  const item = items.get(Number(req.params.id));
  return item ? res.json(item) : res.sendStatus(404);
});

api.post('/', (req, res) => {
  const error = invalid(req.body);
  if (error) return res.status(400).json({ error });
  const item = add(req.body);
  return res.status(201).location(`/api/items/${item.id}`).json(item);
});

api.put('/:id', (req, res) => {
  const id = Number(req.params.id);
  if (!items.has(id)) return res.sendStatus(404);
  const error = invalid(req.body);
  if (error) return res.status(400).json({ error });
  const item = { id, name: req.body.name, description: req.body.description };
  items.set(id, item);
  return res.json(item);
});

api.delete('/:id', (req, res) => (items.delete(Number(req.params.id)) ? res.sendStatus(204) : res.sendStatus(404)));

app.use('/api/items', api);
