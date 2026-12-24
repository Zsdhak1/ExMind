# ExMind Web + GitHub OAuth 2.0 Deployment (`exmind.hljup.cn`)

Minimal, zero-dependency deployment for Debian 13 (1 GB RAM friendly):

- **Caddy**: automatic HTTPS (Let's Encrypt), static hosting of `build/web` at `/srv/exmind-web`, reverse proxy `/auth/github/*` -> `127.0.0.1:8788`.
- **`oauth_server.py`**: Python 3.13 stdlib stateless OAuth 2.0 Authorization Code handler (`systemd` service `exmind-oauth`). Client Secret and user access tokens are never persisted or logged.

## Configure GitHub OAuth App

1. Open GitHub → **Settings → Developer settings → OAuth Apps → New OAuth App**
2. Set:
   - **Application name**: `ExMind`
   - **Homepage URL**: `https://exmind.hljup.cn`
   - **Authorization callback URL**: `https://exmind.hljup.cn/auth/github/callback`
3. Copy **Client ID** and generate a **Client Secret**.
4. SSH into the server and fill `/etc/exmind-oauth.env`:
   ```bash
   sudo nano /etc/exmind-oauth.env
   sudo systemctl restart exmind-oauth
   curl -s https://exmind.hljup.cn/auth/github/health
   ```
   Expected response: `"configured": true`.
