# RhinoConnect

Self-hosted remote support: remote control, unattended access, chat, file transfer and remote scripting for Windows and Linux computers, run from Docker.

This is a modified version of [Remotely](https://github.com/immense/Remotely) by Immense Networks.

## Quick start

For an office network. One container on port 5000, with its data in a Docker volume:

```
mkdir -p /root/docker/rhinoconnect && cd /root/docker/rhinoconnect
wget -O docker-compose.yml https://raw.githubusercontent.com/rhinopctec/rhinoconnect/main/docker-compose.yml
docker compose up -d
```

Open `http://<server address>:5000` **straight away** and register. The first account becomes the server admin, and registration closes after it. To update, run `docker compose pull && docker compose up -d`.

Traffic on port 5000 isn't encrypted, including passwords and remote sessions, so never expose it to the internet. Browsers also block automatic clipboard sharing on pages without HTTPS. Use the setup below to get HTTPS.

## Run it with HTTPS, PostgreSQL and backups

You need a Linux host with Docker Compose, a DNS name that points to it, and ports 80 and 443 open.

```
git clone https://github.com/rhinopctec/rhinoconnect.git
cd rhinoconnect
DOMAIN=support.example.com bash deploy/install.sh
```

The installer creates `deploy/.env` with a random database password. It downloads the image if you have run `docker login ghcr.io`, and otherwise builds it on the host. To update later, run `git pull && bash deploy/install.sh`.

Then open `https://<your domain>` **straight away** and register. The first account becomes the server admin, and registration closes after it. You'll be asked to set up an authenticator app before you can do anything else.

To try it on one machine, set `DOMAIN=localhost` and accept the certificate warning. Agents can't connect in that mode, because they don't trust the local certificate.

### Office network only, without a public domain

Set `DOMAIN` to a name ending in `.local` that computers on your network can already resolve, such as the server's own `hostname.local`. No ports need to be opened to the internet. Caddy issues the certificate from its own private authority, so every computer has to trust that authority **before** the agent is installed.

The installer prints the authority's certificate and saves it as `deploy/root.crt`. Copy that file to each computer.

On each Windows computer, in PowerShell as administrator:

```
Import-Certificate -FilePath .\root.crt -CertStoreLocation Cert:\LocalMachine\Root
```

The private key stays in the `caddy-data` volume. Anyone who obtains it can impersonate any website to those computers, so protect the server, and don't delete that volume: a new authority would have to be installed on every computer again.

## What differs from Remotely

| Area | Change |
| --- | --- |
| Platform | .NET 10 (long-term support) instead of .NET 8 |
| Device identity | Each agent creates a random secret on first start. The server stores only its hash and refuses anyone else who presents that device ID |
| Enrollment | **Server Config > Allow New Devices** can be turned off after rollout, so unknown devices are refused |
| Agent connections | Nothing but the sign-in call works until a device has authenticated |
| Sign-in | An authenticator app is required by default, including for the remote control page and cookie-based API calls |
| Deployment | Everything is built from source. The server runs as a non-root user on a read-only file system behind Caddy (automatic HTTPS), with PostgreSQL and daily backups |
| Privacy | No update checks against the upstream project |

**Limit to know about:** while Allow New Devices is on, anyone who has your organization ID (it's in every installer) can add a *new* device to your list. They can't take over an existing one.

## Operate it

- **Upgrade:** `docker compose pull && docker compose up -d`. Agents update themselves from the server.
- **Back up:** a database dump is saved to `deploy/backups` daily and kept for `BACKUP_KEEP_DAYS`. Copy that folder off the host. Session recordings and logs are in the `app-data` volume and aren't included.
- **Restore:** `docker compose stop server`, then `docker compose exec -T db pg_restore -U remote -d remote --clean --if-exists < backups/<file>`, then `docker compose start server`.
- **Re-enroll a device** that lost its secret: remove it from the device list, then restart its agent with Allow New Devices on.
- **SQLite instead of PostgreSQL:** set `APP_ApplicationOptions__DbProvider` to `SQLite` on the `server` service. The database is then `server.db` in the `app-data` volume, and the `db` and `backup` services aren't needed. SQL Server also works, with `SQLServer` and `APP_ConnectionStrings__SQLServer`.

Settings not covered here work as described in the [original README](docs/UPSTREAM-README.md). Environment variables start with `APP_` instead of `Remotely_`.

## Change the brand

1. Edit [branding/Brand.props](branding/Brand.props): name, file and service names, company, source link.
2. Replace the images listed in [branding/README.md](branding/README.md).
3. Push to `main`. GitHub Actions builds, tests and publishes the new image.

Do this before installing agents. Changing `BrandSlug` later renames the agent's service and install folder, so existing installs would be left behind.

## Code signing

The Windows programs are unsigned, so SmartScreen and antivirus products may warn about them. Sign `*_Desktop.exe` and `*_Agent.exe` with your own certificate before a wide rollout.

## License

GPL-3.0, as required by the original project. If you give the software to anyone outside your organization, including by installing the agent on a customer's computer, you must offer them the source code of your version. Set `BrandSourceUrl` to show a link on the About page.
