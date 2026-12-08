// A stand-in for a partner API, so the experiment runs offline.
// It refuses calls without a bearer token and accepts any token.
import { createServer } from 'node:http';

const PORT = process.env.PARTNER_API_PORT ?? 4000;

const send = (res, status, body) => {
    res.writeHead(status, { 'content-type': 'application/json' });
    res.end(JSON.stringify(body));
};

createServer((req, res) => {
    const token = (req.headers.authorization ?? '').replace(/^Bearer /, '');
    if (!token) {
        return send(res, 401, { error: 'missing bearer token' });
    }
    if (req.url === '/catalog') {
        return send(res, 200, { products: ['kettle', 'teapot', 'mug'] });
    }
    return send(res, 404, { error: 'not found' });
}).listen(PORT, () => console.log(`fake partner API on http://localhost:${PORT}`));
