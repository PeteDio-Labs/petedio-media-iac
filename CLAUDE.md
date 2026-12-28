# petedio-media-iac (agent context)

Terraform and Ansible for the lab's media stack. The stack was captured in place: the running LXCs
were imported with no rebuild and no data loss. State is `media/terraform.tfstate` in MinIO, and the
Vault secret scope is separate from `petedio-iac`.

## How to work here

- **Live infra beats the vault, and the vault beats Plane.** Check the cluster (`pct list`,
  `pct config <id>`, or `/cluster/resources`) before you edit HCL. This file can be stale too.
- **Read the vault before you plan:** `Systems/media-stack.md`, `Hosts/hosts-inventory.md`,
  `Practices/downloads-and-torrents.md`, `Practices/indexers-and-fake-releases.md` and
  `Practices/ssh-keys-two-hops.md`.
- **Read `docs/GOTCHAS.md` before you touch a role or a resource.**
- **Capture in place.** Iterate until `terraform plan` is a no-op. Never `apply` against drift,
  because a merge to `main` applies (`MEDIA_APPLY_ENABLED=true`) to data-heavy containers.
- **Declare it, don't run it.** Use `import`, `removed` and `moved` blocks before a state script.
  `scripts/tf-state-repoint-media.sh` records what those blocks could not express.
- **Work flow:** branch `pet-<n>-<slug>`, PR, squash-merge. Name `PET-<n>` in the PR and keep the
  Plane item live through `petedio-pm`. Every PR waits for Pedro's approval on GitHub
  (working agreement, section 5).
- Write prose in Google developer documentation style: second person, active voice, answer first.

## Hosts

VMIDs are the live numbers and nothing renumbers a guest. Every guest sets `target_node` in `media.tf`.

| Node | Guests |
|---|---|
| pve03, `192.168.50.10` | seerr 101 (`eth1` only, no mounts), sonarr 104, radarr 105, prowlarr 109, bazarr 222 |
| pve02, `192.168.50.11` | qbittorrent-vpn 110 (Gluetun and Proton), plex-home 236 (Quick Sync) |

`192.168.50.10` was pve01's address and belongs to pve03. plex 103, lidarr 100, filebrowser 102 and
flaresolverr are gone, so do not add them back. plex-home is the only Plex.

## Terraform traps

- **No `features {}` block.** API tokens can't set LXC features. `petedio-iac`'s `lxc-features` role
  sets them as `root@pam`. Keep `features`, `template_file_id` and `user_account` in
  `ignore_changes`, because import never round-trips them.
- **`vmbr0` is the LAN bridge and carries the gateway** on both nodes. A guest on `vmbr1` has no route.
- **Point the provider at a node that exists.** The default is `https://192.168.50.11:8006/`.

## Settings that live outside git

Prowlarr priorities, qBittorrent share limits and `preallocate_all`, and Sonarr quality profiles are
set through app APIs. A rebuild restores the old behaviour, so record each live change in the vault.

These are declared, and most are opt-in. Run from `ansible/`, with `--check --diff` first.

| Setting | Where | Apply with |
|---|---|---|
| Indexer flags and minimum seeders | `servarr_indexers` in `inventory/host_vars/prowlarr.yml` | `playbooks/media-roles.yml --limit prowlarr --tags indexers` |
| `incomplete_files_ext` | `roles/qbittorrent-vpn/defaults/main.yml` | `--limit qbittorrent-vpn --tags qbit_incomplete_ext` |
| VPN exit country | `proton_server_countries`, same file | change the repo, never the host's `.env` |
| Debian security updates | `media-base` | `--tags unattended_upgrades` |
| Bazarr config, including the Plex refresh | `bazarr` role | tag `bazarr_config`; `--skip-tags bazarr_config` if Vault is sealed |

- A change made in the Prowlarr UI to a declared indexer lasts only until the next run.
- The qBittorrent play refuses while a torrent is unfinished, checking or moving, or while Plex has
  a session or does not answer. `-e qbit_update_force=true` overrides.
- The Plex sign-in in Bazarr is OAuth, which Pedro makes once. `scripts/lxc-mounts-222.sh` adds the
  `/mnt/media` bind.

## Secrets

Secrets live in Vault, never in code. qBittorrent's Proton key is at `kv/services/media/qbittorrent`,
and Bazarr's OpenSubtitles login is at `kv/services/media/bazarr`
(`scripts/seed-bazarr-vault.sh`, which Pedro runs). qBittorrent has no WebUI password, so never seed
`QBIT_WEBUI_PASSWORD`. The `.env` render refuses to recreate gluetun unless `-e qbit_env_force=true`,
and `--skip-tags qbit_env` skips it.

## Operational traps

- **Measure before a role asserts a baseline.** A timezone assert once converted four hosts.
- **The `media-lifecycle` in-use guards answer `in-use`, `idle` or `unknown`,** and `unknown` fails
  the stop. `-e media_lifecycle_force=true` overrides.
- **qBittorrent's API is unreachable from LXC 110's own host.** Use `docker exec qbittorrent curl`.
- **SSH:** the Proxmox hop uses `id_ed25519_proxmox_pedro`, and the LXCs use `id_ed25519_ansible`.
- **Scripts stay bash 3.2 compatible** for the Mac.
- A sealed Vault fails the apply preflight. It unseals through AWS KMS, so check AWS and the internet.

## CI

This repo is public and the apply runner is self-hosted in the lab, so trust splits the jobs.

- `validate` runs on PRs and pushes, GitHub-hosted, with no Vault, LAN or state. Keep the
  `pull_request` trigger unfiltered so it always reports.
- `apply` runs on push to `main` only, and is the only job with `media-ci` credentials.
  `push` uses `paths-ignore`, so a docs-only merge mints none.
- `media-updates` is dispatch-only (pete-bot's `/update`) and reads only `kv/iac/lxc-ssh`.
- `terraform-plan-pr.yml` comments a plan on a same-repo PR: addresses and counts only, after two
  guards, with main's workflow and providers. A refused PR says to plan locally with
  `scripts/tf-plan-media.sh`. The apply log is the authoritative plan.
