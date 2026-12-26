// Answers the app's sign-in and database calls from the throwaway database that run.sh started. This Mac only.
// Any address in the fixture signs in with 123456. Nothing sends email, and there is no Realtime or Edge Functions.
import { createServer } from 'node:http';
import { execFile } from 'node:child_process';

const [port] = process.argv.slice(2);

// Values travel as psql variables, so psql quotes them.
function query(sql, values = {}) {
    const args = ['-X', '-q', '-A', '-t', '-v', 'ON_ERROR_STOP=1', '-U', 'postgres', '-d', 'postgres'];
    for (const [name, value] of Object.entries(values)) args.push('-v', `${name}=${value}`);
    return new Promise((resolve, reject) => {
        const child = execFile('psql', args, { maxBuffer: 1 << 26 }, (error, out) => error ? reject(error) : resolve(out.trim()));
        child.stdin.end(sql);
    });
}

async function session(email) {
    const id = await query(`select id from auth.users where email=lower(:'email')`, { email });
    if (!id) return { status: 403, body: { error_code: 'otp_expired', msg: 'Token has expired or is invalid' } };
    return { status: 200, body: {
        access_token: id, refresh_token: email, expires_in: 3600,
        user: { email, email_confirmed_at: '2026-01-01T00:00:00Z', app_metadata: { provider: 'email' } },
    } };
}

async function answer(path, body, token) {
    if (path === '/') return { status: 200, body: {} };
    if (path === '/auth/v1/otp' || path === '/auth/v1/logout') return { status: 200, body: {} };
    if (path === '/auth/v1/verify') return session(body.token === '123456' ? body.email : '');
    if (path === '/auth/v1/token') return session(body.refresh_token);
    const name = path.match(/^\/rest\/v1\/rpc\/([a-z_]+)$/)?.[1];
    if (!name) return { status: 404, body: { message: 'Not part of this fixture.' } };
    const claims = JSON.stringify({ sub: token, role: 'authenticated' });
    const reply = await query(`begin; set local role authenticated;
        select set_config('request.jwt.claims',:'claims',true) \\g /dev/null
        select fixture.call(:'name',:'args'::jsonb); commit;`, { claims, name, args: JSON.stringify(body) });
    return JSON.parse(reply);
}

createServer((request, response) => {
    let text = '';
    request.on('data', part => { text += part; });
    request.on('end', async () => {
        let reply;
        try {
            const token = (request.headers.authorization ?? '').replace('Bearer ', '');
            reply = await answer(new URL(request.url, 'http://localhost').pathname, text ? JSON.parse(text) : {}, token);
        } catch (error) {
            console.error(request.url, error.message);
            reply = { status: 500, body: { message: 'The fixture could not answer.' } };
        }
        if (reply.status !== 200) console.error(request.url, reply.status, JSON.stringify(reply.body));
        response.writeHead(reply.status, { 'Content-Type': 'application/json' });
        response.end(JSON.stringify(reply.body ?? null));
    });
}).listen(Number(port), '127.0.0.1');
