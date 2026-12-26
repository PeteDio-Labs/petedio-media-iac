# Vendored Ansible collections

These are the Galaxy collections `../requirements.yml` installs. CI and deploys read them
from the checkout, so a `galaxy.ansible.com` outage doesn't block them.

Each file is built with `ansible-galaxy collection build` from the tag of the collection's
own repository under `github.com/ansible-collections`.

| Collection | Version | Repository | Commit |
|---|---|---|---|
| `community.general` | 14.1.0 | `community.general` | `cc761228a823927e5e9e85a6d8b0683aa0269ddd` |
| `community.docker` | 5.4.2 | `community.docker` | `ade613b433b4511d918141ad926b88b5c623a207` |
| `community.library_inventory_filtering_v1` | 1.1.5 | `community.library_inventory_filtering` | `5f70dd8678885157cb186e8b64382a30cab3e12f` |

The files are the same ones as in `petedio-iac/ansible/vendor/`. The file contents of
`community.general` and `community.library_inventory_filtering_v1` matched the published
copies in the PyPI package `ansible==15.1.0`, file by file.

`SHA256SUMS` catches a damaged or swapped file. It doesn't prove where a file came from,
because one PR can change both. Review a change here against the tag and commit.

## Change a version

1. Clone the collection at the tag, and note the commit.
2. Run `ansible-galaxy collection build --output-path <this directory> <clone>`.
3. Delete the old file, then run `sha256sum *.tar.gz > SHA256SUMS` here.
4. Update `../requirements.yml` and this table.
5. Run `scripts/check-vendored-collections.sh` from the repository root.
6. Make the same change in `petedio-iac`.
