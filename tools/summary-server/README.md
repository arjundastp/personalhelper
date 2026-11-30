# DayMate summary endpoint on your own server

Drop-in replacement for the Cloudflare Worker: **same API**, so the DayMate app and the Claude routine
work unchanged. You only change the address and keys.

```
Claude routine ──POST (WRITE_KEY)──▶ your server (this code) ◀──GET (READ_KEY)── DayMate app
```

- `POST /summaries`: the routine uploads one summary (`Authorization: Bearer <WRITE_KEY>`)
- `GET /summaries?since=YYYY-MM-DD`: DayMate downloads them (`Authorization: Bearer <READ_KEY>`)
- `GET /health`: `{"ok":true}`
- Summaries are files in `DATA_DIR`, deleted after `KEEP_DAYS` (default **2**) days.
- No dependencies: Node.js 18 or newer. Max upload 200 KB.

## Before you start: two things the server must allow

1. **HTTPS.** DayMate only accepts `https://` addresses. Run this behind your company's reverse proxy,
   load balancer or ingress with a TLS certificate (it listens on plain HTTP itself).
2. **Reachability.**
   - The **Claude routine runs in Anthropic's cloud**, so your server must be reachable from the
     internet (or from wherever your company's Claude routines run). A dev server that is only on the
     office network or VPN will **not** be reachable by the routine.
   - The **phone** must reach it too: over the internet, or over your company VPN while connected.
   - Add the server's host name to the routine environment's allowed network hosts.

Also check with your security team that storing Teams/email summaries on this server is allowed.

## Run it

Make two different random keys (32+ letters and digits), e.g. `openssl rand -hex 24` twice.

### Option A: Docker

```bash
docker build -t daymate-summary .
```

```bash
docker run -d --name daymate-summary --restart unless-stopped -p 8787:8787 -v daymate-data:/data -e WRITE_KEY='<write key>' -e READ_KEY='<read key>' daymate-summary
```

### Option B: Node.js directly (systemd)

```bash
sudo mkdir -p /opt/daymate-summary /var/lib/daymate-summary && sudo cp server.js package.json /opt/daymate-summary/
```

`/etc/systemd/system/daymate-summary.service`:

```ini
[Unit]
Description=DayMate summary endpoint
After=network.target

[Service]
ExecStart=/usr/bin/node /opt/daymate-summary/server.js
Environment=PORT=8787 HOST=127.0.0.1 DATA_DIR=/var/lib/daymate-summary KEEP_DAYS=2
EnvironmentFile=/etc/daymate-summary.env
DynamicUser=yes
StateDirectory=daymate-summary
Restart=on-failure

[Install]
WantedBy=multi-user.target
```

`/etc/daymate-summary.env` (readable by root only, `chmod 600`):

```ini
WRITE_KEY=<write key>
READ_KEY=<read key>
```

```bash
sudo systemctl daemon-reload && sudo systemctl enable --now daymate-summary
```

### HTTPS with nginx (if you use nginx)

```nginx
location /daymate/ {
    proxy_pass http://127.0.0.1:8787/;
    proxy_set_header Host $host;
    client_max_body_size 256k;
}
```

The address is then `https://<your-server>/daymate`. If your proxy keeps the `/daymate` prefix instead of
stripping it, start the server with `BASE_PATH=/daymate`.

## Check it

```bash
curl https://<your-server>/daymate/health
```

```bash
curl -X POST "https://<your-server>/daymate/summaries" -H "Authorization: Bearer <WRITE_KEY>" -H "Content-Type: application/json" --data '{"date":"2026-11-29","highlights":["Test summary"],"actions":[],"chats":[]}'
```

```bash
curl "https://<your-server>/daymate/summaries" -H "Authorization: Bearer <READ_KEY>"
```

Run the automated checks with `npm test` (Node 18+).

## Switch over

1. **Claude routine environment:**
   - `DAYMATE_ENDPOINT=https://<your-server>/daymate`
   - `DAYMATE_WRITE_KEY=<write key>`
   - Allowed network host: `<your-server>` (remove the `workers.dev` one).
   The prompt itself does not change.
2. **DayMate:** Team summary → settings → **Disconnect and remove**, then choose
   **Summaries from my endpoint** again and enter `https://<your-server>/daymate` and the **READ_KEY**.
   (This also deletes the summaries saved on the phone; the next check fetches the last 2 days again.)
3. Run the routine once by hand, then tap **Check now** in DayMate.
4. When it works, you can delete the Cloudflare Worker and its KV namespace.
