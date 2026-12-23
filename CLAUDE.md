# petedio-media-iac (Agent Context)

Terraform + Ansible for the homelab **media stack**, brought under IaC by
**brownfield capture** — import the running LXCs as-is, **no rebuild, no data
loss, no downtime**. Split out from `petedio-iac` so media has its own MinIO
state object (`media/terraform.tfstate`) and its own Vault secret scope.

> Part of the PeteDio homelab→AWS platform. The parent workspace
> (`petedio-workspace`) holds the cross-repo context; the canonical infra
> reference is **`vault/Hosts/hosts-inventory.md`**.
> Tracker: **Plane** (workspace `petedio`, project `PET`). ⚠ **Linear was retired
> 2026-08-13** — read-only history, do not write to it, and its inventory doc is
> stranded and drifting. Prefer the vault for anything it used to answer.

## The vault is the knowledge base — read it before planning

Operational substance for this stack lives in the **`petedio-vault`** repo
(private, `PeteDio-Labs/petedio-vault`, cloned at `~/petedio/vault`), an
Obsidian-readable markdown vault. **This repo holds the code; the vault holds why
it is that way and what broke.** Order of authority is
**live infra > the vault > Plane** — `pct list` wins over any document, this
file included.

Start here for media work:

| Note | What it saves you |
|---|---|
| `Systems/media-stack.md` | The stack overview, and the corrected VMID→role→IP truth |
| `Hosts/hosts-inventory.md` | Ground-truthed host table; per-host notes are `Hosts/<vmid>-<name>.md` |
| `Practices/downloads-and-torrents.md` | The 196 GiB staging volume, why a full `/downloads` deadlocks rather than drains, share limits, replacing a bad library copy |
| `Practices/indexers-and-fake-releases.md` | Fake `.exe` releases, why title filtering cannot catch them, and the indexer-coverage failure that followed |
| `Practices/ssh-keys-two-hops.md` | Which key gets you where |

⚠ **A large amount of live media behaviour is configured through app APIs and
exists nowhere in git** — Prowlarr's indexer priorities, qBittorrent's share
limits and `preallocate_all`, Sonarr's quality profiles. Ansible does **not**
manage any of it.
This is a real drift class: a rebuild silently restores old behaviour, and the
only record that a setting was ever chosen deliberately is the vault note. When
you change one of these live, write it down there — nothing else will.

**Prowlarr's indexer enable flags and minimum seeders left that list in
PET-296.** They are `servarr_indexers` in `inventory/host_vars/prowlarr.yml`.
Management is opt-in: the role tags the indexer include `never`, so an update run
never touches indexers. Apply it from `ansible/` with
`ansible-playbook playbooks/media-roles.yml --limit prowlarr --tags indexers`,
and add `--check --diff` for a read-only drift report. A change made in the
Prowlarr UI to a declared indexer lasts until the next such run, so declare it in
`servarr_indexers` as well.

**qBittorrent's `incomplete_files_ext` left that list in PET-732.** It stops Sonarr
importing skipped, unfinished pack files: qBittorrent appends `.!qB` until a file
completes. It is `qbit_incomplete_files_ext` in `roles/qbittorrent-vpn/defaults/main.yml`
and is opt-in: `ansible-playbook playbooks/media-roles.yml --limit qbittorrent-vpn --tags qbit_incomplete_ext`,
with `--check --diff` first. The play refuses while any torrent is unfinished, checking or moving, and while Plex has a session or does not answer. `-e qbit_update_force=true` overrides both.

**The VPN exit country left that list in PET-295.** It lived only in the host's
uncommitted `.env`, so the real exit country existed nowhere in git; it is now
`proton_server_countries` in `roles/qbittorrent-vpn/defaults/main.yml`, and
`docker-compose.yml.j2` renders `SERVER_COUNTRIES` from it. Change it there, not
on the host.

Vault conventions (its own `CLAUDE.md` governs): globally-unique note names,
filename-only `[[wikilinks]]`, frontmatter with a `verified:` date, and
`./scripts/audit.sh` must pass before you finish. Obsidian Git auto-commits and
**pushes every 10 minutes**, so never leave it half-edited.

## Where the work stands (Linear-era record, verified 2026-08-13)

The capture is **done**. Terraform and Ansible both describe live reality, and
apply-on-merge is on.

| Issue | | Status |
|---|---|---|
| PET-46 | Import the running media LXCs (zero-drift) | **Done** |
| PET-47 | Ansible to match running host config | **Done** |
| PET-53 | Decide media LXC topology | **Done** |
| PET-114 | CI: vault-action v3→v4 | **Done** |
| PET-163 | Keep PR code off the self-hosted runner | **Done** |
| PET-48 | Document media data volumes / prove no-data-loss | **Done** — shipped as `docs/data-volumes.md`; PR #3 closed 2026-08-13 |
| PET-49 | Renumber media → 21x | **Canceled** |
| PET-81 | Anime add-on | **Canceled** |

Also landed from the Platform project: **PET-56** (media LXCs into the cluster
resource pool, `pool.tf`) and **PET-82** (filebrowser 102 decommissioned).

PET-48 shipped as `docs/data-volumes.md`; the PR it was once tied to, #3, was closed
unmerged on 2026-08-13 (verified with `gh pr view 3` on 2026-09-10).

The `PET-<n>` numbers above are **Linear-era** and resolve only in that retired,
read-only workspace. Tracking moved to **Plane** on 2026-08-13; the four issues
open at cutover were deliberately not migrated. The old free-plan cap that forced
new work into PR descriptions no longer applies — file it in Plane instead.

## Golden rules (this repo)

1. **Capture in place.** The job is reproducibility-as-code, not migration. Import
   each LXC, iterate HCL until `terraform plan` is a **clean no-op (zero drift)**.
   **Never `apply` against drift** — it could mutate/recreate a data-heavy container.
   This matters more now: `MEDIA_APPLY_ENABLED=true` since 2026-08-11, so a merge
   really does apply.
2. **VMIDs are the live legacy numbers** (101/104/105/109/110) and they are
   **permanent**. PET-49 is Canceled, not deferred — there is no future renumber, so
   don't design anything (new hosts included) around a 21x scheme arriving later.
   100 and 103 were in this list and are **gone** — see the Hosts section below.
   Permanent means "nothing will renumber a live guest", not "every number here is
   still in use".
3. **Ground-truth before you trust docs.** The old Linear inventory doc was wrong
   about media VMID→role→IP (corrected 2026-06-04); it is now stranded in the
   retired workspace and drifting further, so prefer `vault/Hosts/hosts-inventory.md`.
   Always confirm against the live cluster before editing HCL — `pct list && pct
   config <id>`, or `/api2/json/cluster/resources?type=vm` for placement across
   both nodes. Same rule applies to this file.
   ⚠ **Not `192.168.50.10`.** That was pve01's address and now belongs to **pve03**,
   which holds the arr stack (101, 104, 105, 109), flaresolverr 102 and the whole
   platform tier. pve02 is `192.168.50.11` and holds only qbittorrent-vpn 110, plex-home
   236 and runner-233. An address is not a name.
4. **Secrets in Vault, never in code.** qBittorrent's **Proton WireGuard key and
   addresses** live at `kv/services/media/qbittorrent`, seeded under PET-452. The
   shared `ansible` AppRole reads them, and `roles/qbittorrent-vpn/tasks/env.yml`
   renders `/opt/qbittorrent-vpn/.env` from them (PET-453). The render refuses when
   the write would recreate gluetun. `-e qbit_env_force=true` overrides that, and
   `--skip-tags qbit_env` skips the render while Vault is sealed.
   One trap here: `QBIT_WEBUI_PASSWORD` is a **phantom** and must not be seeded
   (qBittorrent has no WebUI password at all — the subnet allowlist is the auth).
   `kv/services/qbittorrent` held only that phantom, and PET-452 deleted it. See
   `docs/runbooks/qbittorrent-vault-secret.md`.

5. **Declare it, don't run it.** When a repair can be expressed as config, express
   it as config — see workflow rule 6 in the workspace `CLAUDE.md`. `removed { …
   lifecycle { destroy = false } }` replaces `terraform state rm` and **skips the
   refresh**, which is what lets it forget a guest on a node that no longer
   resolves; `import { to = … }` replaces `terraform import`; `moved` replaces a
   rename-shaped `state mv`.
   `scripts/tf-state-repoint-media.sh` is what is left after that test, and it
   records verbatim what terraform refused: `removed` addresses a *resource*, never
   one instance of a `for_each`, and it cannot be paired with `import` to repoint an
   address the config still declares. Read those refusals before writing another
   state script.

## bpg / Proxmox gotchas (carried from petedio-iac — honor verbatim)

- **No `features {}` in TF.** API tokens can't set LXC features (root@pam check).
  petedio-iac's `roles/lxc-features` (`playbooks/configure-lxc-features.yml`) declares
  nesting/keyctl for every container, this repo's included, and converges them as
  root@pam (PET-378). Keep `features` in `lifecycle.ignore_changes`.
- **Import never round-trips** `template_file_id`, `features`, `user_account` —
  all three are in `ignore_changes` or every plan shows phantom drift.
- **`vmbr0` is the LAN bridge on pve02 and pve03, and it carries the gateway.**
  ⚠ This is INVERTED from the pve01 rule that stood here until PET-354, which said
  `vmbr1` was the LAN bridge and `vmbr0` had no gateway. That was true of pve01 and
  is false of both surviving nodes: pve02's `vmbr0` holds `192.168.50.11/24` with
  `gateway 192.168.50.1`, and its `vmbr1` is `manual` — the dead VXLAN leg that used
  to carry the `.86` mesh to pve01. pve03 has `vmbr0` and a WiFi leg, no `vmbr1` at
  all. Put a new guest on `vmbr1` on the strength of the old note and it comes up
  with no route.
- **Point the provider at a node that exists.** Both run 9.2.11, so either answers;
  the default is `https://192.168.50.11:8006/` (pve02). Not `192.168.50.10` under
  the name pve01 — that address is pve03's now.
- **The stack spans both nodes** (PET-334), so no single node "has all the media
  LXCs": pve03 holds seerr/sonarr/radarr/prowlarr, pve02 holds qbittorrent-vpn and
  plex-home. Every guest sets `target_node` explicitly in `media.tf` for this reason.
- See `docs/GOTCHAS.md` for the full list + media-specific notes.

## Hosts

Ground-truthed against `/cluster/resources` on 2026-09-06 (PET-354).

**pve03** (`192.168.50.10`) — seerr 101/.33 (eth1-only, no mounts) · sonarr 104/.15 ·
radarr 105/.16 · prowlarr 109/.20 · bazarr 222/.222 (subtitles, PET-852), plus
flaresolverr 102/.150 (DHCP, unmanaged) and the platform tier.
**pve02** (`192.168.50.11`) — qbittorrent-vpn 110/.21 (Gluetun/Proton) ·
plex-home 236/.236 (Quick Sync; also tailnet `100.97.96.88`).

Gone, do not re-add: **plex 103/.140** died with pve01 on 2026-09-03 and was not
rebuilt — plex-home 236 is the only Plex, and there is no cold spare. **lidarr 100/.14**
removed under PET-319. **filebrowser 102** decommissioned under PET-82 — but the VMID
was reused and 102 is flaresolverr now, so "102 is gone" is true of the app and false
of the number.

`sdb3-storage` was pve01's and is `disabled` in `pvesm status`; the rootfs-datastore
variance it caused no longer applies to the rebuilt guests.

The old "110 is also in the retired homelab-infra TF — reconcile" caveat is
**resolved** (2026-08-11): the `tfstate` bucket holds exactly three objects and
petedio-iac's state lists no media VMID. There was no old side left to `state rm`.

## Ansible layer (PET-47, landed)

Roles: `media-base` (baseline) · `servarr` (one parametrised role for
sonarr/radarr/prowlarr — lidarr went in PET-319) · `plex` (apt; updates plex-home
236 since PET-394) · `seerr` (build from source) ·
`qbittorrent-vpn` (gluetun/qbit compose, **templated in-repo**, with its `.env`
rendered from Vault since PET-453; each image
addresses its own registry, `docker.io` or `lscr.io`, since PET-448 — the shared
`docker.pdlab.dev` Zot prefix named a registry that died with pve01, PET-389) ·
`bazarr` (subtitles on 222; a release zip, a venv and a systemd unit, with the language
profile, providers and the Sonarr and Radarr connections declared through its settings
API, PET-852) ·
`media-lifecycle` (in-use guards + ordered stop/start).

Playbooks: `check-updates.yml` (version report; it still converges config) · `update-media.yml` ·
`stack-up.yml` / `stack-down.yml` / `stack-power.yml` · `configure-media.yml`.
`media-roles.yml` is the shared play body both update entry points import, so a
dry-run and an apply exercise the same code.

**Unattended security updates are the `unattended_upgrades` tag** of `media-base` (PET-1232).
The tag is opt-in. It installs the Debian security suite only and never reboots. Run it from
`ansible/` with `ansible-playbook playbooks/media-roles.yml --tags unattended_upgrades`, and add
`--check --diff` first.

**Bazarr's declared config is the `bazarr_config` tag** (PET-852). It reads the
OpenSubtitles.com login from `kv/services/media/bazarr`, so it needs unsealed Vault and
the `ansible` AppRole files. To converge install and version while Vault is sealed, pass
`--skip-tags bazarr_config`. `scripts/seed-bazarr-vault.sh` writes the login, and Pedro
runs it. `scripts/lxc-mounts-222.sh` adds the `/mnt/media` bind, because Terraform
cannot (`docs/GOTCHAS.md`, "Bazarr").

**Bazarr refreshes the Plex item after each subtitle download** (PET-863), because Plex
cannot find a new subtitle file on its own. The role declares the refresh flags and the
library names. The Plex sign-in is OAuth, which Pedro makes once in Bazarr under
**Settings > Plex**. The `bazarr_config` run fails until Bazarr sees the `Movies` and
`TV Shows` libraries through that sign-in.

**Read `docs/GOTCHAS.md` before touching a role.** Three live traps:

- Every role that asserts a baseline must **measure** it first — the `media-base`
  timezone incident silently converted four hosts.
- The `media-lifecycle` in-use guards **can** express "I could not tell", and a stop
  refuses on it. `fdc8c8c` gave both guards three states — `in-use`, `idle`,
  `unknown` — so qBit's `403` and Plex's no-match both land on `unknown`, and
  `tasks/main.yml` fails the stop rather than proceeding. `-e
  media_lifecycle_force=true` is the override. The **open** lifecycle bug is a
  different one: PET-447, where the guard never ran on plex-home at all because the
  host key it was selected by named a deleted host.
- **qBittorrent's API is unreachable from LXC 110's own host.** It has no WebUI
  password (the `QBIT_WEBUI_PASSWORD` that `.env` held until PET-453 was a phantom
  that only earned hour-long IP bans), and its
  subnet allowlist can't match a host-origin request because Docker SNATs it to the
  bridge gateway. Use `docker exec qbittorrent curl …` — which is what the in-use
  guard does since `fdc8c8c`, and why it reads a real torrent list rather than a
  `403`.

## Runtime / tooling

- **Terraform** for the LXCs; **Ansible** for host/service config. SSH: Proxmox
  host hop = `id_ed25519_proxmox_pedro`; into the LXCs = `id_ed25519_ansible`.
- State in MinIO (`.221`, bucket `tfstate`, key `media/terraform.tfstate`).
  **Locking:** S3-native `use_lockfile` since the tune-up (matches petedio-iac); never run concurrent applies anyway. CI serializes on a
  `tf-media` concurrency group.
- Scripts are kept **bash 3.2-compatible** — `/usr/bin/env bash` on the Mac these
  run from is 3.2.57, so no `declare -A`, no `mapfile`, no `${var,,}`.

## CI — Workflow B, split by trust (PET-163)

Two jobs, and the split is the security boundary. This repo is **public** and the
apply runner is **self-hosted inside the homelab**:

- **`validate`** — runs on PR *and* push. GitHub-hosted, ephemeral, **no Vault, no
  LAN, no state**: `fmt` + `init -backend=false` + `validate`.
- **`apply`** — push to `main` only. Self-hosted; the only job that mints `media-ci`
  creds via Vault OIDC and touches state. Gated behind `MEDIA_APPLY_ENABLED`
  (**`true` since 2026-08-11**).

- **`media-updates`** — dispatch-only; pete-bot's `/update` starts it (PET-395). It
  mints `media-updates`, which reads only `kv/iac/lxc-ssh`, and runs `check-updates.yml
  --check` or `update-media.yml` with `--skip-tags baseline`. No push or PR can start it.

**A same-repo PR gets a plan comment** from `terraform-plan-pr.yml`: addresses and counts only,
planned on the homelab runner after two guards (`scripts/tf-plan-guard.py` and
`scripts/tf-plan-inspect.py`) and a provider mirror built from main's tree. It triggers on
`workflow_run` after `terraform`, so main's copy of the workflow runs, never the PR's. A PR that
changes a provider, backend, variable default, module source or file read gets no plan and a
comment that says to plan locally. The Vault role it mints, `deploy-media-plan`, reads only
`kv/iac/minio` and `kv/iac/proxmox` (petedio-iac `vault-config`). The authoritative plan is still the
apply-on-merge log. `scripts/tf-plan-media.sh` stays as the local fallback.

`push` is filtered with `paths-ignore` (docs, scripts, ansible, `**/*.md`) so a
docs-only merge can't mint credentials on the homelab runner. `pull_request` is
deliberately **unfiltered** so `validate` always reports.

**Vault opens itself through AWS KMS** since 2026-11-18 (PET-946), and pve03's nightly
backup skips 223, so a seal is rare. The two unseal watchers are retired. A sealed Vault
still fails the apply job at the preflight step with a message saying so; a restart needs
AWS and the internet, so check both before you retry.

## Workflow

Branch `pet-<n>-<slug>` → PR → **squash-merge** (which applies). Mention `PET-<n>`
in the PR. Keep the **Plane** work item updated as work proceeds — Linear is
retired and must not be written to. Pedro is the only merger.

## Writing style

Write in **Google developer documentation style** — the standing default for prose
in this repo: PR descriptions, commit bodies, work-item comments, docs, and code
comments.

- **Second person.** The reader is *you*; use *I* for yourself, never *we* for the reader.
- **Active voice.** Name who does the thing.
- **Conditions before instructions:** *To rebuild the index, run X* — not *Run X if
  you want to rebuild the index.*
- **Answer first**, detail after.
- **Cut filler:** *just*, *simply*, *easy*, *please note*, *in order to*. Never call
  something easy.
- **No time-anchored words** in durable prose: *currently*, *new*, *now*, *latest*,
  *existing*.
- **Sentence case** headings; code font for paths, commands, flags, and `PET-<n>` keys.
- Sentences under 26 words. Write *lets you* not *allows you to*, *run* not *execute*.

This governs how sentences are written, not how many. Don't restyle prose you aren't
already editing.
