# Vendored Ansible collections

These are the Galaxy collections `../requirements.yml` installs. CI and deploys read them
from the checkout, so a `galaxy.ansible.com` outage doesn't block them.

Each file is built with `ansible-galaxy collection build` from the tag of the collection's
own repository under `github.com/ansible-collections`.

`collections.json` lists each version, its repository and its commit.

The files are the same ones as in `petedio-iac/ansible/vendor/`. The file contents of
`community.general` and `community.library_inventory_filtering_v1` matched the published
copies in the PyPI package `ansible==15.1.0`, file by file.

`SHA256SUMS` catches a damaged or swapped file. It doesn't prove where a file came from,
because one PR can change both. Review a change here against the tag and commit.

## Upgrade

Upgrade from `petedio-iac`, which holds the tool. Its `ansible/vendor/README.md` has the steps.
`sync` gives this repository the same copies.
