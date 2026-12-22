# ── Placement after the 2026-09-03 loss of pve01 ──────────────────────────────
#
# The library lives on pve02 as local ZFS: `media` (RAIDZ1, four USB SSDs) and
# `downloads` (one SSD). pve02 exports both to pve03 over NFS.
#
# WHO SITS WHERE, AND WHY
#
#   pve03   seerr, sonarr, radarr, prowlarr
#           The arr apps write imports as bulk sequential copies on a schedule,
#           which tolerates the network fine. Moving them means the library and
#           the applications that write to it no longer share a host. seerr is
#           here because it touches no media path at all — no bind mounts, neither
#           pool — so it belongs with the platform tier (PET-334).
#
#   pve02   plex-home, qbittorrent-vpn
#           Plex STAYS WITH THE DISKS. Playback is latency-sensitive and
#           read-heavy, and inotify does not cross NFS -- putting Plex on the
#           far side would cost filesystem-event scanning, which going local
#           just won back. qBittorrent stays for a different reason: it writes
#           torrent pieces in random order, which is the worst workload to put
#           over NFS.
#
# The tempting version of this split moves PLEX to pve03 for its Iris Xe Quick
# Sync. That puts the streaming path over NFS to gain transcode headroom the
# 1080p library does not need, and rebuilds the cross-node coupling that made
# pve02 collateral damage when pve01 died. Don't.
#
# ⚠ pve03 HAS NO LVM THIN POOL. It was installed as plain Debian on ext4, so its
# container store is the `local` directory, not `local-lvm`. A guest declared
# for pve03 with local-lvm fails at migration with "storage does not support CT
# rootdirs" -- after copying the disk.
#
# ⚠ MOUNT POINTS NEED shared=1 TO MIGRATE. Proxmox refuses to move a container
# with a local bind mount, because it cannot verify the host path exists on the
# target. Both nodes genuinely have /mnt/media and /mnt/downloads now, so the
# flag is true rather than a lie to get past the check.

# Media stack — brownfield capture (PET-46). One module block per RUNNING LXC,
# encoding each host's REAL shape so `terraform import` + `plan` is a clean no-op
# (zero drift). The original capture was read off pve01 on 2026-06-04; the shapes
# below have been re-grounded against pve02 and pve03 since that node died.
#
# NOT in this file: flaresolverr (102) on pve03 — DHCP, deliberately unmanaged.
# VMID 102 was filebrowser, decommissioned in PET-82, and the NUMBER WAS REUSED.
# The app is gone; the number is in service.
#
# Per-host variances captured below:
#   - rootfs datastore: local-lvm on pve02 (110, 236) vs the plain `local`
#     directory store on pve03 (101, 104, 105, 109), which has no thin pool
#   - mount target paths differ per container (/mnt/media vs /media, etc.), and
#     104, 105 and 109 carry shared=1 on both bind mounts, which is what let them
#     migrate to pve03 (Proxmox refuses to migrate an unflagged local bind mount)
#   - plex-home (236) has ONE NIC, on vmbr2, the .86 mesh (PET-504). No .50 leg.
#   - seerr (101) has NO bind-mounts and its only NIC is eth1 (firewall on)
#   - qbittorrent-vpn (110) and seerr have the Proxmox firewall enabled
#
# NOTHING IS ON vmbr1 OR sdb3-storage. Both belonged to pve01: sdb3-storage is
# `disabled` in `pvesm status`, and on pve02 vmbr1 is the dead VXLAN leg. Several
# per-host comments below still named them and have been corrected.
#
# VMIDs are the LIVE legacy numbers. The 21x renumber is CANCELED (PET-49,
# 2026-07-21), not deferred — nothing is waiting on it. Mount-point import
# behaviour for host-dir bind mounts is verified during the import iteration;
# adjust `mount_points` until plan no-ops.

locals {
  # /mnt/media + /mnt/downloads live on the Proxmox host and are bind-mounted
  # into each container at container-specific target paths.
  media_volume     = "/mnt/media"
  downloads_volume = "/mnt/downloads"
}

# seerr 101/.33 — local 12G, eth1-only (firewall on), NO bind-mounts.
#
# ON pve03 SINCE 2026-09-04 (PET-334). seerr is a request UI, not a media path —
# it holds no bind mounts and touches neither pool — so it belongs with the
# platform tier. pve02 is now the media node and keeps only Plex and qBittorrent,
# next to the disks.
#
# ⚠ target_node and datastore_id are set EXPLICITLY here, not from var.target_node,
# because that variable still defaults to pve02 for the two guests that stay.
# Changing either one does not move a container: both force REPLACEMENT on the bpg
# provider. 101 was moved with `pct migrate --target-storage local` and its state
# reconciled by import.
module "seerr" {
  source = "../../modules/proxmox-lxc"

  vm_id            = 101
  hostname         = "seerr"
  ipv4_address     = "192.168.50.33/24"
  cores            = 4
  memory_dedicated = 4096
  disk_size        = 12
  datastore_id     = "local" # pve03 has no thin pool; see PET-334
  firewall         = true
  interface_name   = "eth1" # seerr's only NIC is eth1 (not eth0)
  ssh_public_key   = var.ssh_public_key
  target_node      = "pve03" # platform tier; pve02 keeps only Plex + qBittorrent
  description      = "Overseerr/Jellyseerr (requests). Media stack — managed by petedio-media-iac."
}

# plex 103 — REMOVED. The container died with pve01 on 2026-09-03 and does not
# exist on any node; Proxmox has already dropped 103 from the `homelab` pool.
#
# DO NOT RE-ADD IT BY UNCOMMENTING. Its declaration was written for pve01, where
# vmbr0 was the .86 mesh and vmbr1 was the .50 LAN. Those numbers are INVERTED on
# pve02, so recreating this block anywhere else puts the "mesh" address on the LAN
# bridge and the "LAN" address on a VXLAN. plex-home below carries the warning in
# full. The library it served is gone too — 2.6 TB, see the vault incident note.
#
# plex-home 236 is the Plex now.
#
# The `removed` block below is what takes 103 out of state, and it is load-bearing
# rather than tidy-up: with the module gone from config and the row still in state,
# terraform plans a DESTROY, which the plan gate refuses and which would in any case
# try to reach a node that does not resolve. `destroy = false` means forget, not
# delete — there is nothing left to delete.
#
# It also SKIPS THE REFRESH for this resource, which is the only reason it works
# here. A plain destroy or a state read would fail on `hostname lookup 'pve01'`.
# Verified: with this block in place the plan reports "will no longer be managed by
# Terraform, but will not be destroyed" and module.plex never appears in the refresh
# list at all.
removed {
  from = module.plex.proxmox_virtual_environment_container.this

  lifecycle {
    destroy = false
  }
}

# plex-home 236/.236 — the SECOND Plex, on pve02, for hardware transcoding.
#
# WHY IT EXISTS. It was built as a SECOND Plex alongside 103 on pve01, for Quick
# Sync: pve01's two Xeon E5-2690 v2 have no integrated GPU, so every transcode
# there was software, while pve02's i5-6500T has Quick Sync at
# /dev/dri/renderD128, passed through below. Two Plex servers each need their own
# identity, so this was a fresh install scanning the same library rather than a
# copy of 103's database, which would have made both fight over one plex.tv entry.
#
# It is now the ONLY Plex — 103 died with pve01 on 2026-09-03, and the rollback
# this design preserved no longer exists. The library is local ZFS on pve02
# (`media`, RAIDZ1) rather than NFS from pve01.
#
# ⚠ THE BRIDGE NUMBERS ARE INVERTED BETWEEN THE NODES. Do NOT copy 103's values.
#     pve01:  vmbr0 = .86 mesh    vmbr1 = .50 LAN          (node is gone)
#     pve02:  vmbr0 = .50 LAN     vmbr1 = vxlan86, dead     (see below)
#             vmbr2 = the wired .86 mesh adapter
# A container placed on the wrong bridge cannot reach its gateway. petedio-iac's
# runner.tf carries the same warning for runner-233.
#
# ONE NIC, ON THE .86 MESH, AND NOTHING ON .50 (PET-504).
#
# pve02 has a USB-Ethernet adapter cabled into the .86 mesh, bridged as vmbr2
# (petedio-iac's mesh-usb-bridge role). A wired NIC can bridge other MACs, so the
# container holds a genuine layer-2 mesh address. Plex clients live on the mesh,
# so that address is the only one Plex serves from.
#
# The .50 leg is gone on purpose. The lab still reaches Plex: .50 hosts route to
# .86 through the .50 router's NAT (it sits on the mesh as 192.168.86.44). The
# reverse does not route, which is why nothing here may point at .50: the
# nameserver is 192.168.86.1, set by ansible/playbooks/configure-plex-home-dns.yml.
#
# The pete-pi-1 proxy (plex-bridge) is deleted. The tailnet address
# (100.97.96.88) still answers, but Plex does not advertise it.
#
# The primary NIC keeps the MAC the mesh leg has always had, so the Google mesh
# sees the same device and its DHCP reservation still applies.
#
# NEVER PUT A NIC ON vmbr1 (PET-332). pve02's vmbr1 is the vxlan86 tunnel to the
# departed pve01, and nothing terminates it. Terraform reports success anyway.
#
# WHY 236 AND NOT A 1xx. The 1xx block is the pve01 media stack. This server runs
# on pve02, so it follows the convention every non-media service uses: a 2xx VMID
# with the IP's last octet matching it — 221 minio, 231 postgres, 233 runner, 235
# plane. 23x is the Apps block, and runner-233 already proves a 23x guest on
# pve02. 234 is skipped on purpose: it was palworld-234, and the vault's host
# notes are keyed on VMID, so reusing a retired number makes its note ambiguous.
# PET-1020: plex-gpu was renamed plex-home (236). The module address moves with the name, so
# Terraform keeps the guest. Before: module.plex_gpu, hostname plex-gpu. Now: module.plex_home, hostname plex-home.
moved {
  from = module.plex_gpu
  to   = module.plex_home
}

module "plex_home" {
  source = "../../modules/proxmox-lxc"

  vm_id        = 236
  hostname     = "plex-home"
  ipv4_address = "192.168.86.253/24"
  gateway      = "192.168.86.1"
  bridge       = "vmbr2" # pve02's wired mesh adapter. NOT vmbr1. See above.
  # 236 GAVE UP 192.168.86.236 IN MED-11. plex.tv advertises that exact address
  # for the server identity 236 used to carry, and that identity cannot
  # republish: every publish since 2026-09-10 returns 403 ("Updating device
  # connections failed"). The identity moved to plex-remote 244 on pve03, so
  # pve03 holds .236 on wlo1 and DNATs it to 244 (roles/plex-remote-net). 236 is
  # a new home server on .253, which arping -D found free on 2026-11-14.
  mac_address = "BC:24:11:0D:D9:A4"
  # No 236.fw exists, so the firewall filters nothing. It stays off, matching
  # the mesh leg as it ran before this change.
  firewall         = false
  cores            = 4
  memory_dedicated = 4096
  memory_swap      = 2048
  # 32G, double plex 103's 16G: a fresh server re-downloads all artwork and
  # metadata for the whole library rather than inheriting 103's cache.
  disk_size    = 32
  datastore_id = "local-lvm" # pve02's NVMe thinpool, not the USB HDD.
  target_node  = "pve02"

  ssh_public_key = var.ssh_public_key
  description    = "Plex #2 on pve02, Quick Sync hardware transcoding. Media stack — managed by petedio-media-iac."

  # NO device_passthrough HERE, for the same reason there are no mount_points:
  # adding a host device to an unprivileged LXC is root@pam-only, and the
  # provider holds an API token. The create fails with `Permission check failed
  # (configuring device passthrough is only allowed for root@pam)`.
  #
  # scripts/lxc-oob-236.sh sets it: `pct set 236 -dev0
  # /dev/dri/renderD128,gid=44,mode=0660`. gid 44 = video INSIDE the container,
  # the group the Plex package already puts its service user in (verified on 103:
  # uid=999(plex) groups=996(plex),44(video)). On the pve02 host the node is
  # root:render(993); the passthrough re-groups it on the way in.

  # NO mount_points HERE, DELIBERATELY. This container serves the same library
  # 103 does, over NFS, bind-mounted at /mnt/media and /mnt/downloads — but
  # Terraform cannot create those. A bind mount is gated behind Proxmox's
  # hardcoded `user == root@pam` check, and the provider authenticates with an
  # API token, so a create carrying a mount_point block fails with:
  #
  #   Permission check failed (mount point type bind is only allowed for root@pam)
  #
  # The other seven media LXCs declare mount_points and are fine because they
  # were IMPORTED: Terraform adopted mounts that already existed. A new container
  # is the case that breaks, and it broke on the first apply of this module.
  #
  # So Terraform creates the container bare, and scripts/lxc-mounts-236.sh adds
  # both mounts with `pct set` as root@pam on pve02. The module keeps mount_point
  # in ignore_changes, so a later apply never strips them. Same split as
  # features/nesting — see docs/GOTCHAS.md and petedio-iac's scripts/lxc-features-*.sh.
  #
  # Run the script BEFORE bootstrap-plex-home.yml; the play asserts /mnt/media is
  # mounted and non-empty inside the container and will fail without it.
}

# plex-remote 244 on pve03: the Plex users already know, moved off pve02 (MED-11).
# playbooks/migrate-plex-identity.yml copies 236's whole data directory into it,
# identity and claim included, so remote users change nothing. 236 then starts
# again as a new, home-only server. This is the interim answer to the upload
# problem until MED-8. It answers on pve03's wlo1 address and, after the
# cutover PR, on 236's old address 192.168.86.236, which pve03 takes over on wlo1.
#
# WHY IT SITS ON AN ISOLATED BRIDGE. vmbr244 exists only on pve03, carries no
# physical port, and routes out pve03's WiFi (wlo1). pve03 owns
# the routing: it DNATs wlo1:32400 to this container and masquerades the
# container's own egress out wlo1. Inbound traffic is NOT source-NATed, so Plex
# sees each remote client's real address, files it as remote, and applies the
# upload caps. The container has no path to the .50 LAN. Ansible declares the
# bridge, the policy routing and the nftables rules: roles/plex-remote-net, run by
# playbooks/configure-plex-remote-net.yml. Run that play BEFORE this merges,
# because the create fails on a bridge that does not exist.
#
# VMID 244 reuses tailscale-244's number, which died with pve01. The container
# address inside vmbr244 repeats the number.
module "plex_remote" {
  source = "../../modules/proxmox-lxc"

  vm_id        = 244
  hostname     = "plex-remote"
  ipv4_address = "10.244.0.244/24"
  gateway      = "10.244.0.1" # pve03's address on vmbr244
  bridge       = "vmbr244"
  # nftables on pve03 filters this container's traffic (roles/plex-remote-net),
  # so the PVE firewall stays off, as it does on plex-home.
  firewall = false
  # Public resolvers: the container cannot reach the .50 router at 192.168.50.1.
  dns_servers      = ["1.1.1.1", "9.9.9.9"]
  cores            = 4
  memory_dedicated = 3072
  memory_swap      = 1024
  # 32G, the same as plex-home: a fresh server downloads artwork and metadata for
  # the whole library.
  # The live rootfs carries replicate=1. Unset, the provider plans false and shows drift.
  disk_size        = 32
  disk_replicate   = true
  datastore_id     = "local" # pve03 has no thin pool; see PET-334
  target_node      = "pve03"
  template_file_id = "local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst" # pve03's only template

  ssh_public_key = var.ssh_public_key
  description    = "Plex that carries 236's moved identity (MED-11). Iris Xe Quick Sync. Media stack — managed by petedio-media-iac."

  # NO device_passthrough AND NO mount_points HERE, for the reason plex_home gives
  # above: both are root@pam-only, and the provider holds an API token.
  # petedio-iac's playbooks/configure-lxc-passthrough.yml (MED-14) sets them with `pct set`
  # on pve03, and configure-lxc-features.yml sets nesting:
  #
  #   mp0:      /mnt/media -> /mnt/media, read-only, shared=1
  #   dev0:     /dev/dri/renderD128, gid=44, mode=0660
  #   features: nesting=1
  #
  # renderD128 is the Iris Xe, pci-0000:00:02.0. pve03 blacklists nouveau since
  # PET-1067, so the RTX 3050 (pci-0000:01:00.0) no longer takes renderD128, and
  # the Iris Xe moved from renderD129. The passthrough play checks the by-path link.
}

# sonarr 104/.15 on pve03 — `local` 4G, vmbr0
module "sonarr" {
  source = "../../modules/proxmox-lxc"

  vm_id            = 104
  hostname         = "sonarr"
  ipv4_address     = "192.168.50.15/24"
  cores            = 2
  memory_dedicated = 1024
  disk_size        = 4
  datastore_id     = "local"
  ipv6_auto        = true # created with ip6=auto
  ssh_public_key   = var.ssh_public_key
  target_node      = "pve03"
  description      = "Sonarr (TV). Media stack — managed by petedio-media-iac."

  mount_points = [
    { volume = local.media_volume, path = "/mnt/media" },
    { volume = local.downloads_volume, path = "/downloads" },
  ]
}

# radarr 105/.16 on pve03 — `local` 4G, vmbr0
module "radarr" {
  source = "../../modules/proxmox-lxc"

  vm_id            = 105
  hostname         = "radarr"
  ipv4_address     = "192.168.50.16/24"
  cores            = 2
  memory_dedicated = 1024
  disk_size        = 4
  datastore_id     = "local"
  ipv6_auto        = true # created with ip6=auto
  ssh_public_key   = var.ssh_public_key
  target_node      = "pve03"
  description      = "Radarr (movies). Media stack — managed by petedio-media-iac."

  mount_points = [
    { volume = local.media_volume, path = "/mnt/media" },
    { volume = local.downloads_volume, path = "/downloads" },
  ]
}

# bazarr 222/.222 on pve03 — `local` 8G, vmbr0 (PET-852). Subtitles for the series
# and movies that sonarr and radarr manage.
#
# WHY 222. A 2xx guest takes the address whose last octet is its VMID, which is the
# convention every non-legacy guest follows (plex-home 236 explains it above). 222 had
# no guest and no ping on 2026-11-04, and no retired guest used it. Pedro confirmed it
# on PET-852. 230, 238 and 241-243 are retired numbers; skip them.
#
# THIS IS A CREATE, NOT AN IMPORT. The first plan reads 1 to add, 0 to change, 0 to
# destroy (plus the pool membership in pool.tf, which is a second add). Anything else
# means the state and the code disagree, so read the plan before the merge applies it.
#
# NO mount_points HERE, DELIBERATELY. The library is a bind mount of /mnt/media, and a
# bind mount is gated behind Proxmox's `user == root@pam` check. The provider holds an
# API token, so a create that carries the block fails with
# `Permission check failed (mount point type bind is only allowed for root@pam)`.
# plex-home 236 hit the same wall, and sonarr and radarr avoided it only because they
# were imported. scripts/lxc-mounts-222.sh adds the bind with `pct set` as root@pam on
# pve03, with shared=1 so the guest can migrate. modules/proxmox-lxc keeps mount_point
# in ignore_changes, so a later apply never strips it.
#
# The mount sits at /mnt/media, the same path sonarr and radarr use, so Bazarr needs no
# path mapping. It has no /downloads mount: Bazarr reads the library and writes
# subtitle files beside the media, and never touches a download.
#
# THE TEMPLATE IS SET HERE, NOT FROM THE MODULE DEFAULT. Templates are per-node files.
# The module default, debian-13-standard_13.1-2, exists only on pve02, so the first
# apply failed with "volume ... does not exist" (PET-852, run 41964860211). pve03 holds
# 13.6-1. The module ignores template changes, so a later template bump never replaces
# this guest.
module "bazarr" {
  source = "../../modules/proxmox-lxc"

  vm_id            = 222
  hostname         = "bazarr"
  ipv4_address     = "192.168.50.222/24"
  cores            = 1
  memory_dedicated = 1024
  disk_size        = 8
  datastore_id     = "local" # pve03 has no thin pool; see PET-334
  ssh_public_key   = var.ssh_public_key
  target_node      = "pve03"
  template_file_id = "local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst" # pve03's only template
  description      = "Bazarr (subtitles). Media stack — managed by petedio-media-iac."
}

# prowlarr 109/.20 on pve03 — `local` 4G, vmbr0 (the "media-extra" mislabel in the doc)
module "prowlarr" {
  source = "../../modules/proxmox-lxc"

  vm_id            = 109
  hostname         = "prowlarr"
  ipv4_address     = "192.168.50.20/24"
  cores            = 1
  memory_dedicated = 1024
  disk_size        = 4
  datastore_id     = "local"
  ssh_public_key   = var.ssh_public_key
  target_node      = "pve03"
  description      = "Prowlarr (indexers). Media stack — managed by petedio-media-iac."

  mount_points = [
    { volume = local.media_volume, path = "/media" },
    { volume = local.downloads_volume, path = "/downloads" },
  ]
}

# qbittorrent-vpn 110/.21 on pve02 — local-lvm 20G, vmbr0 (firewall on). Gluetun/Proton.
# The "also in the OLD homelab-infra TF state, reconcile" note here was RESOLVED on
# 2026-08-11 and the finding is recorded in CLAUDE.md: the tfstate bucket holds three
# objects and petedio-iac's state lists no media VMID, so there was no old side to
# `state rm`. Nothing is pending on this block.
module "qbittorrent_vpn" {
  source = "../../modules/proxmox-lxc"

  vm_id            = 110
  hostname         = "qbittorrent-vpn"
  ipv4_address     = "192.168.50.21/24"
  firewall         = true
  cores            = 2
  memory_dedicated = 2048
  disk_size        = 20
  datastore_id     = "local-lvm"
  ssh_public_key   = var.ssh_public_key
  target_node      = var.target_node
  description      = "qBittorrent behind Gluetun/Proton VPN. Media stack — managed by petedio-media-iac."

  mount_points = [
    { volume = local.media_volume, path = "/media" },
    { volume = local.downloads_volume, path = "/downloads" },
  ]
}

output "media_vm_ids" {
  description = "VMIDs of the captured media containers."
  value = {
    seerr           = module.seerr.vm_id
    plex_home        = module.plex_home.vm_id
    plex_remote     = module.plex_remote.vm_id
    sonarr          = module.sonarr.vm_id
    radarr          = module.radarr.vm_id
    prowlarr        = module.prowlarr.vm_id
    bazarr          = module.bazarr.vm_id
    qbittorrent_vpn = module.qbittorrent_vpn.vm_id
  }
}
