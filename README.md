# Zendesk MCP Server

![ci](https://github.com/abdevnet/zendesk-mcp-server/actions/workflows/ci.yml/badge.svg)
[![License](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](https://opensource.org/licenses/Apache-2.0)

Forked from [reminia/zendesk-mcp-server](https://github.com/reminia/zendesk-mcp-server) with additional Help Center article tools.

A Model Context Protocol server for Zendesk.

This server provides a comprehensive integration with Zendesk. It offers:

- Tools for searching, retrieving, and managing Zendesk tickets and comments
- Specialized prompts for ticket analysis and response drafting
- Full access to the Zendesk Help Center articles as knowledge base

![demo](https://res.cloudinary.com/leecy-me/image/upload/v1736410626/open/zendesk_yunczu.gif)

## Quick start

Requires [uv](https://docs.astral.sh/uv/) and git. No clone is needed: `uvx`
builds and runs the server straight from this repository.

You need two values: your Zendesk subdomain and the identifier of a public OAuth
client. An admin registers that client once per Zendesk account
([step 1 of Authentication](#1-register-a-public-oauth-client)); everyone else
just uses its identifier.

### Installer script

One command does every step below: it installs uv if it is missing, runs the
sign-in, and adds the server to Claude Desktop and Claude Code. It backs up
Claude Desktop's config before changing it.

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/abdevnet/zendesk-mcp-server/main/install.ps1))) -Subdomain acme -ClientId your-client-identifier
```

That is PowerShell syntax, so paste it into a PowerShell window. From a macOS or
Linux shell, wrap it instead (needs PowerShell 7, `pwsh`):

```bash
pwsh -NoProfile -Command "& ([scriptblock]::Create((irm https://raw.githubusercontent.com/abdevnet/zendesk-mcp-server/main/install.ps1))) -Subdomain acme -ClientId your-client-identifier"
```

It has been run with PowerShell 7 on macOS; it has not been run on Windows yet.

### By hand

1. Authorize this machine, once. A browser opens for you to approve access.

   ```bash
   ZENDESK_SUBDOMAIN=acme ZENDESK_CLIENT_ID=your-client-identifier \
     uvx --python 3.12 --from git+https://github.com/abdevnet/zendesk-mcp-server zendesk-auth
   ```

2. Add the server to your MCP client.

   Claude Code:

   ```bash
   claude mcp add zendesk \
     -e ZENDESK_SUBDOMAIN=acme -e ZENDESK_CLIENT_ID=your-client-identifier \
     -- uvx --python 3.12 --from git+https://github.com/abdevnet/zendesk-mcp-server zendesk
   ```

   Claude Desktop: open **Settings > Developer > Edit Config**, add the entry
   below to `claude_desktop_config.json`, then quit and reopen the app.

   ```json
   {
     "mcpServers": {
       "zendesk": {
         "command": "/opt/homebrew/bin/uvx",
         "args": ["--python", "3.12", "--from", "git+https://github.com/abdevnet/zendesk-mcp-server", "zendesk"],
         "env": {
           "ZENDESK_SUBDOMAIN": "acme",
           "ZENDESK_CLIENT_ID": "your-client-identifier"
         }
       }
     }
   }
   ```

   Claude Desktop does not read your shell's `PATH`, so `command` must be the
   full path that `which uvx` prints.

Keep `--python 3.12` in these commands. Without it `uvx` uses the machine's
default Python, and on a newer one the pinned dependencies have no prebuilt
packages, so the install fails while trying to compile them.

`uvx` caches the build. To pick up a newer version of this repository, run the
command from step 1 once with `uvx --refresh`.

### From a clone

Use a clone to develop the server or to keep settings in a `.env` file:

```bash
git clone https://github.com/abdevnet/zendesk-mcp-server
cd zendesk-mcp-server
cp .env.example .env   # set ZENDESK_SUBDOMAIN and ZENDESK_CLIENT_ID
uv run zendesk-auth
```

Then point the MCP client at the checkout. In Claude Code:

```bash
claude mcp add zendesk -- uv --directory /path/to/zendesk-mcp-server run zendesk
```

In Claude Desktop, use the full path to `uv` as `command` and
`["--directory", "/path/to/zendesk-mcp-server", "run", "zendesk"]` as `args`.

## Authentication

This server authenticates with OAuth. Each operator authorizes with their own
Zendesk login, so API calls carry their identity and Zendesk applies exactly the
permissions it applies in the UI — their role, their group restrictions, their
ticket access. Comments they post are authored by them.

API token authentication still works but is deprecated. See
[Migrating from an API token](#migrating-from-an-api-token).

### 1. Register a public OAuth client

This is done once per Zendesk account and needs admin rights. If your account
already has a client for this server, skip to step 2 with its identifier.

In Admin Center, go to **Apps and integrations > APIs > OAuth clients** and
create a client:

| Field | Value |
| --- | --- |
| Client kind | **Public** — this server runs on each operator's machine, so there is no secret it could keep. PKCE is used instead. |
| Redirect URLs | `http://localhost:4567/callback` |
| Allowed scopes | `read tickets:read tickets:write ticket_attachments:read users:read hc:read hc:write` |

Setting **Allowed scopes** is optional but recommended: it caps what any token
from this client can ever request, even if the code changes.

Note the client's **Identifier** — that is the `ZENDESK_CLIENT_ID` below.

If Zendesk rejects `http://localhost:4567/callback`, register `https://localhost`
instead and use `zendesk-auth --manual` in step 3.

### 2. Configure the environment

The server and `zendesk-auth` read two variables:

```bash
ZENDESK_SUBDOMAIN=acme        # for https://acme.zendesk.com
ZENDESK_CLIENT_ID=your-client-identifier
```

Pass them in the MCP client entry as in the [Quick start](#quick-start), or, in
a clone, copy `.env.example` to `.env` and set them there. Keep `.env` out of
version control.

Two optional settings, both of which must agree with the OAuth client:

| Variable | Default | When to change it |
| --- | --- | --- |
| `ZENDESK_OAUTH_REDIRECT_URI` | `http://localhost:4567/callback` | Port 4567 is in use, or the client is registered with a different redirect URL. Must match a redirect URL on the client exactly. |
| `ZENDESK_TOKEN_FILE` | `$XDG_CONFIG_HOME/zendesk-mcp/tokens.json` | Storing tokens elsewhere, for example a Docker volume. |

### 3. Authorize this machine, once

```bash
uv run zendesk-auth
```

That is the form for a clone. Without one, use the `uvx` command from the
[Quick start](#quick-start).

This opens a browser, asks the operator to approve access, and stores the
resulting tokens locally. From then on the server renews access on its own; the
operator never repeats this unless the tokens are revoked or left unused past the
refresh token's lifetime (90 days as requested by this server).

If the browser cannot reach this machine — a remote shell, or an OAuth client
registered with `https://localhost` — use the paste-based flow instead:

```bash
uv run zendesk-auth --manual
```

Tokens are written to `$XDG_CONFIG_HOME/zendesk-mcp/tokens.json`
(`~/.config/zendesk-mcp/tokens.json` by default), created `0600` inside a `0700`
directory. Override the location with `ZENDESK_TOKEN_FILE`. The file holds live
credentials: treat it like a password and never commit it.

### How token renewal works

Zendesk access tokens are short-lived — 30 minutes by default, 48 hours at most —
so the server refreshes them for you:

- **before expiry**, when the stored token is within 60 seconds of expiring, and
- **on rejection**, when Zendesk answers `401` with `{"error": "invalid_token"}`,
  in which case the request is retried once with a fresh token.

Only `invalid_token` triggers a retry. A `401` or `403` from insufficient scope or
from the operator's own Zendesk permissions is passed through unchanged, so
permission problems stay visible instead of looking like auth flakiness.

Each refresh rotates the refresh token and invalidates the previous one
immediately, so the new pair is written to disk before it is used. Writes are
atomic and guarded by a lock file, which matters if you run the server from more
than one MCP client at the same time.

When the refresh token itself is expired or revoked, tools fail with a message
telling the operator to re-run `zendesk-auth`.

### Choosing scopes

The default scopes cover every tool this server exposes:

| Scope | Needed for |
| --- | --- |
| `tickets:read` | `get_ticket`, `get_tickets`, `get_ticket_comments` |
| `tickets:write` | `create_ticket`, `update_ticket`, `create_ticket_comment` |
| `ticket_attachments:read` | `get_ticket_attachment` |
| `users:read` | requester and assignee details on tickets |
| `hc:read` | `get_help_center_sections`, `get_section_articles`, `get_article`, `search_articles`, and the `zendesk://knowledge-base` resource |
| `hc:write` | `update_article`, `update_article_from_markdown` |
| `read` | `search_tickets` |

`read` is broad: it allows every GET endpoint the operator can reach. Zendesk
has no search-specific scope, and the Search API answers `403` ("missing the
following required scopes: read") with `tickets:read` alone.

Narrow them with `ZENDESK_OAUTH_SCOPES` if you do not need every tool. For
read-only access without ticket search, use `tickets:read users:read hc:read`.

Scopes are a ceiling, not a grant: a token can never do more than the
authorizing operator is allowed to do. Note that Zendesk accepts unrecognised
scope names when issuing a token but then rejects every request with `403`, so
`zendesk-auth` prints the scope Zendesk actually granted for comparison.

### Migrating from an API token

Zendesk is retiring API tokens on this schedule:

| Date | Change |
| --- | --- |
| 2026-07-28 | Tokens unused for 30 days are deactivated automatically; new accounts cannot create tokens. |
| 2026-10-27 | No account can create new API tokens. |
| 2027-04-30 | All API tokens stop working permanently. |

Until then `ZENDESK_EMAIL` + `ZENDESK_API_KEY` continue to work, and the server
logs a deprecation warning the first time it authenticates. Set
`ZENDESK_CLIENT_ID` and OAuth takes precedence, so you can migrate without
removing the old variables.

Beyond the deadline, there is a reason to move sooner: a Zendesk API token is
account-level and unscoped. Whoever holds it gets the full access of the user it
is paired with, which for most installations is an admin. That is what per-operator
OAuth fixes.

> **Why not the client credentials flow?** It is simpler — no browser step, no
> refresh tokens — but its tokens are attributed to the Zendesk user who created
> the OAuth client. Every operator would act as that one user, usually an admin,
> and audit logs and comment authorship would all point at them. Since the goal
> is for operators to have exactly their own Zendesk permissions, the
> authorization code flow is the only one that fits.

## Docker

A pre-built image is published to GitHub Container Registry on every push to `main`:

```bash
docker pull ghcr.io/abdevnet/zendesk-mcp-server:latest
```

Copy `.env.example` to `.env` and fill in your Zendesk configuration. Keep this file outside version control.

#### With API token authentication

```bash
docker run --rm --env-file /path/to/.env ghcr.io/abdevnet/zendesk-mcp-server:latest
```

#### With OAuth

1. Authorize on the **host**, not in the container. `zendesk-auth` needs a
   browser and a local callback port, so run it once outside Docker:

   ```bash
   uv run zendesk-auth
   ```

2. Run the server, passing the environment file and mounting the token store:

   ```bash
   docker run --rm \
     --env-file /path/to/.env \
     --user "$(id -u):$(id -g)" \
     -e ZENDESK_TOKEN_FILE=/tokens/tokens.json \
     -v "$HOME/.config/zendesk-mcp:/tokens" \
     ghcr.io/abdevnet/zendesk-mcp-server:latest
   ```

   The mount must be writable: the server rewrites the file every time it
   rotates the refresh token, and a read-only mount will strand it on an expired
   token. `--user` makes the container run as you, so it can read the `0600`
   token file created on the host.

Add `-i` when wiring the container to MCP clients over STDIN/STDOUT (Claude Code uses this mode). For daemonized runs, add `-d --name zendesk-mcp`.

#### Building locally

If you prefer to build from source:

```bash
docker build -t zendesk-mcp-server .
docker run --rm --env-file /path/to/.env zendesk-mcp-server
```

The image installs dependencies from `requirements.lock` and drops privileges to a non-root user. With API token authentication no volume is needed, since configuration comes entirely from environment variables.

### Claude MCP Integration

To use the Dockerized server from Claude Desktop, add an entry like this to
`claude_desktop_config.json`. For Claude Code, pass the same command and
arguments to `claude mcp add zendesk -- docker run ...`.

```json
{
  "mcpServers": {
    "zendesk": {
      "command": "/usr/local/bin/docker",
      "args": [
        "run",
        "--rm",
        "-i",
        "--env-file",
        "/path/to/.env",
        "--user",
        "501:20",
        "-e",
        "ZENDESK_TOKEN_FILE=/tokens/tokens.json",
        "-v",
        "/Users/you/.config/zendesk-mcp:/tokens",
        "ghcr.io/abdevnet/zendesk-mcp-server:latest"
      ]
    }
  }
}
```

This is the OAuth form. JSON is not expanded by a shell, so write the output of
`id -u` and `id -g` and the absolute token directory literally. With API token
authentication, drop the `--user`, `-e` and `-v` arguments.

Adjust the paths to match your environment. After saving the file, restart Claude for the new MCP server to be detected.

## Development

Run the test suite:

```bash
uv run --extra test pytest
```

The tests use mocked HTTP and never contact Zendesk. They cover the API-token and
OAuth paths, PKCE derivation, token storage and rotation, and each of the four
ways this server calls Zendesk.

## Resources

- zendesk://knowledge-base, get access to the whole help center articles.

## Prompts

### analyze-ticket

Analyze a Zendesk ticket and provide a detailed analysis of the ticket.

### draft-ticket-response

Draft a response to a Zendesk ticket.

## Tools

### get_tickets

Fetch the latest tickets with pagination support

- Input:
  - `page` (integer, optional): Page number (defaults to 1)
  - `per_page` (integer, optional): Number of tickets per page, max 100 (defaults to 25)
  - `sort_by` (string, optional): Field to sort by - created_at, updated_at, priority, or status (defaults to created_at)
  - `sort_order` (string, optional): Sort order - asc or desc (defaults to desc)

- Output: Returns a list of tickets with essential fields including id, subject, status, priority, description, timestamps, and assignee information, along with pagination metadata

### get_ticket

Retrieve a Zendesk ticket by its ID

- Input:
  - `ticket_id` (integer): The ID of the ticket to retrieve

### get_ticket_comments

Retrieve all comments for a Zendesk ticket by its ID

- Input:
  - `ticket_id` (integer): The ID of the ticket to get comments for

### get_ticket_attachment

Fetch an image attached to a ticket so the model can look at it

- Input:
  - `content_url` (string): The attachment's `content_url`, as returned by `get_ticket_comments`
- Output: Returns the image. Only JPEG, PNG, GIF and WebP up to 10 MB are fetched; any other type or a larger file is refused.

### create_ticket_comment

Create a new comment on an existing Zendesk ticket

- Input:
  - `ticket_id` (integer): The ID of the ticket to comment on
  - `comment` (string): The comment text/content to add
  - `public` (boolean, optional): Whether the comment should be public (defaults to true)

### create_ticket

Create a new Zendesk ticket

- Input:
  - `subject` (string): Ticket subject
  - `description` (string): Ticket description
  - `requester_id` (integer, optional)
  - `assignee_id` (integer, optional)
  - `priority` (string, optional): one of `low`, `normal`, `high`, `urgent`
  - `type` (string, optional): one of `problem`, `incident`, `question`, `task`
  - `tags` (array[string], optional)
  - `custom_fields` (array[object], optional)

### update_ticket

Update fields on an existing Zendesk ticket (e.g., status, priority, assignee)

- Input:
  - `ticket_id` (integer): The ID of the ticket to update
  - `subject` (string, optional)
  - `status` (string, optional): one of `new`, `open`, `pending`, `on-hold`, `solved`, `closed`
  - `priority` (string, optional): one of `low`, `normal`, `high`, `urgent`
  - `type` (string, optional)
  - `assignee_id` (integer, optional)
  - `requester_id` (integer, optional)
  - `tags` (array[string], optional)
  - `custom_fields` (array[object], optional)
  - `due_at` (string, optional): ISO8601 datetime

### search_tickets

Search Zendesk tickets by keyword query using the Zendesk Search API

- Input:
  - `query` (string): Search query (supports [Zendesk search syntax](https://support.zendesk.com/hc/en-us/articles/4408886879258) e.g. `status:open assignee:me`, `subject:keyword`)
  - `per_page` (integer, optional): Results per page, max 100 (defaults to 25)
  - `page` (integer, optional): Page number (defaults to 1)
  - `sort_by` (string, optional): Sort by field - created_at, updated_at, priority, or status (defaults to updated_at)
  - `sort_order` (string, optional): Sort order - asc or desc (defaults to desc)
- Output: Returns matching ticket metadata (id, subject, status, priority, timestamps, requester/assignee IDs) with pagination info

### get_help_center_sections

List all Help Center sections

- Input: None
- Output: Returns a list of sections with id, name, description, and URL

### get_section_articles

Get all articles in a specific Help Center section (metadata only)

- Input:
  - `section_id` (integer): The ID of the Help Center section
- Output: Returns article metadata (id, title, updated_at, URL) without body content

### get_article

Get a single Help Center article by ID, including full body content

- Input:
  - `article_id` (integer): The ID of the article to retrieve
- Output: Returns full article including HTML body content

### search_articles

Search Help Center articles by keyword query (metadata only)

- Input:
  - `query` (string): Search query string
  - `per_page` (integer, optional): Results per page, max 100 (defaults to 25)
  - `page` (integer, optional): Page number (defaults to 1)
- Output: Returns matching article metadata with pagination info. Use `get_article` to fetch full content for a specific result.

### update_article

Update an existing Help Center article (title, body, draft status, etc.)

- Input:
  - `article_id` (integer, required): The ID of the article to update
  - `title` (string, optional): New title for the article
  - `body` (string, optional): New HTML body content
  - `draft` (boolean, optional): `true` saves a draft, `false` publishes (defaults to `true`)
  - `locale` (string, optional): Translation to update (defaults to `en-us`)
- Output: Returns the updated article translation. Omitting `draft` turns a published article back into a draft.

### update_article_from_markdown

Update a Help Center article from a local markdown file. Converts markdown to HTML automatically using the `extra` and `codehilite` extensions (supports tables, fenced code blocks, footnotes, etc.).

- Input:
  - `article_id` (integer, required): The ID of the article to update
  - `file_path` (string, required): Path to the local `.md` file
  - `title` (string, optional): Override article title (keeps existing if omitted)
- Output: Returns the updated article translation. The draft status is left as it was, so updating a published article changes the live page.
