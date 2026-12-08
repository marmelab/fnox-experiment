// The app. It boots without any secret: only /catalog needs PARTNER_API_TOKEN.
import { createServer } from 'node:http';

const PORT = process.env.PORT ?? 3000;
const PARTNER_API_URL = process.env.PARTNER_API_URL ?? 'http://localhost:4000';
const token = process.env.PARTNER_API_TOKEN;

const send = (res, status, body) => {
    res.writeHead(status, { 'content-type': 'application/json' });
    res.end(JSON.stringify(body));
};

createServer(async (req, res) => {
    if (req.url === '/') {
        return send(res, 200, { status: 'ok', partnerApi: token ? 'configured' : 'disabled' });
    }
    if (req.url === '/catalog') {
        if (!token) {
            return send(res, 503, { error: 'PARTNER_API_TOKEN is not set' });
        }
        try {
            const response = await fetch(`${PARTNER_API_URL}/catalog`, {
                headers: { authorization: `Bearer ${token}` },
            });
            return send(res, response.status, await response.json());
        } catch {
            return send(res, 502, { error: 'partner API unreachable, run `make partner-api`' });
        }
    }
    return send(res, 404, { error: 'not found' });
}).listen(PORT, () => console.log(`app on http://localhost:${PORT}`));
