# 006 — Config as code: Ansible for configuration, OpenTofu for VMs

**Status:** Accepted · 2026-11-30 · bootstrap and the install layer amended by [010](010-rebuild-from-zero.md); OMV replaced by [011](011-nas-on-debian-with-ansible.md)

## Context

Configs should be defined in code in this repo wherever practical, with config backups only as a safety net ([OPNsense runbook](../runbooks/opnsense-backup-restore.md), [OMV runbook](../runbooks/omv-backup-restore.md)). The OPNsense VM gets built for the cutover (#11), so the tooling has to be chosen before the router config starts piling up in the GUI.

Two tools fit, and they solve different problems:

- **Ansible** pushes configuration to things that already exist: files, packages, users, and settings over SSH or an HTTP API. It has no state file. Each run checks what's there and changes only what differs, and `--check --diff` shows drift without changing anything.
- **OpenTofu** (the open-source Terraform fork; same language, same providers) creates and deletes *resources*, such as VMs, and records them in a state file. `tofu plan` compares the code, the state, and reality before anything changes. It's strongest when a thing has a clear lifecycle (create, change, destroy) and an API built for it.

Rule of thumb: OpenTofu builds the box, Ansible configures what runs inside it. One tool owns each setting, so the two never fight over the same object.

## Decision

| Layer | Tool | Mature option (verify versions when pinning) | Why |
| --- | --- | --- | --- |
| OPNsense config | Ansible | [`oxlorg.opnsense`](https://github.com/O-X-L/ansible-opnsense) (formerly `ansibleguy.opnsense`), uses the OPNsense HTTP API | Broadest module coverage. Releases track OPNsense versions (latest seen: 26.1.11, tested against OPNsense 26.1.11) |
| Proxmox VMs | OpenTofu | [`bpg/proxmox`](https://github.com/bpg/terraform-provider-proxmox) | The most active Proxmox provider, already planned for the Kubernetes cluster (#19). VMs have a real lifecycle, which is what `plan`/`apply` and state are for |
| Proxmox host | Ansible | Plain modules (`apt`, `template`, `lineinfile`) | It's a Debian box: repos, `/etc/network/interfaces`, IOMMU kernel options, SSH keys, NUT client |
| Raspberry Pis | Ansible | Plain modules + Compose stacks from `services/` | Same Debian pattern |
| OMV (replaced by plain Debian + Ansible, [011](011-nas-on-debian-with-ansible.md)) | GUI first, Ansible at the edges | No mature collection found (verify) | See OMV below |
| Sodola switch, eeros | By hand, documented | No API | Settings live in `network/` YAML and the docs; switch config file exported as the backup |

Secrets use **sops + age** (repo convention): API keys and passwords sit in `*.sops.yml` files, encrypted in git, and Ansible decrypts them at run time through `community.sops`.

### Why Ansible for OPNsense, not the OpenTofu provider

The OPNsense OpenTofu/Terraform provider ([`browningluke/opnsense`](https://github.com/browningluke/terraform-provider-opnsense)) covers firewall rules, aliases, NAT, VLANs, Kea DHCP, and Unbound. But it's pre-1.0, its README says breaking schema changes will happen until v1.0 and that it isn't recommended for production, and it lacks gateways, users, syslog, cron, and most Dnsmasq. The router is the one box where a broken apply cuts off the internet and your own access to fix it.

Router config is also a list of settings rather than resources with a lifecycle, so OpenTofu's state file adds little here, and it would hold the API secret and rule details in plain text. Ansible's drift check (`--check --diff`) gives the same "what would change" view without state.

Rejected: templating the whole `config.xml` and uploading it. It's brittle across OPNsense versions, it's all-or-nothing, and the file is full of secrets.

### OMV

OMV keeps its own settings database and regenerates system files (Samba, NFS, SMART, cron) from it with Salt. Files edited directly get overwritten on the next "Apply". Ansible can drive OMV through `omv-rpc`, but there's no mature collection, so every task becomes a hand-written RPC call with weak idempotency.

So: configure OMV in the GUI, record what matters in the docs (shares in [network-plan.md](../network-plan.md) §3), and keep the OMV backup as the restore path. Use Ansible only where OMV doesn't own the setting: SSH keys, and Compose stacks deployed from `services/<name>/`. Revisit if a maintained collection appears.

### Proxmox details

- **What's by hand vs code:** OpenTofu manages VM definitions; Ansible manages the host. Backup jobs and the `pbs` storage belong to Ansible ([decision 013](013-proxmox-backup-server-on-nas.md)).
- **What a limited token can't do** (checked 2026-12-19 against the Proxmox source and the provider docs): attach a PCI device without a resource mapping, or set CPU affinity. Both need `root@pam`. So Ansible creates the X710 mapping and pins OPNsense to the P-cores, and OpenTofu attaches the mapping and ignores affinity.
- **State:** remote, in an S3 bucket. See [OpenTofu state](#opentofu-state).
- **Existing VMs:** none to import. The old ones were deleted 2026-12-04, and the rebuild creates every VM from code ([decision 010](010-rebuild-from-zero.md)).

### OpenTofu state

Remote state from the start, with the `s3` backend on a bucket in AWS (amended 2026-11-30):

- **Bucket:** versioning on (a bad apply or a corrupted state can be rolled back to an older version), public access blocked, a lifecycle rule that expires old versions after ~90 days. Cost is pennies a month
- **Locking:** S3-native lock file (`use_lockfile = true`, OpenTofu 1.10+, verify), so no DynamoDB table
- **Encryption:** OpenTofu's client-side state encryption with a passphrase key (`pbkdf2`), so AWS only ever stores ciphertext. The passphrase lives in the password manager and reaches `tofu` as the `state_passphrase` variable (`TF_VAR_state_passphrase`, typed with `read -s`), which the encryption block references (settled 2026-12-07). Losing it means re-importing every resource, so back it up like the age key
- **Credentials:** IAM Identity Center (SSO), no IAM users or static keys (settled 2026-12-07): an admin permission set for the bootstrap, then a permission set limited to the state bucket for everyday runs. Never in the repo
- **Bootstrap:** the bucket can't hold its own state. [`terraform/bootstrap/`](../../terraform/bootstrap/) creates it with local state, then migrates its own state into the bucket (settled 2026-12-07; steps in its README)

Why AWS and not something in the house:

| Option | For | Against |
| --- | --- | --- |
| **AWS S3 (chosen)** | Nothing to run, versioning and locking built in, off-site by default, same backend as at work | Needs the internet and an AWS account. Fine here, because OpenTofu isn't on any recovery path: when OPNsense is down the runbooks apply, not `tofu apply` |
| S3-compatible service on the NAS (Garage, MinIO) | Stays in the house, works with the internet down | Another service to run and back up. MinIO's community edition has been cut back (verify current status); Garage lacks object versioning (verify) |
| `pg` backend (Postgres on the NAS) | Simple, locking built in | A database just for state; not the backend used at work |

No circular dependency either way: the state never lives on anything OpenTofu manages (the NAS is bare metal, and the bucket is outside the house).

Ansible has no state file to host. The repo is the desired state and each run reads the actual state from the hosts, so there's nothing to share or lock. Two shared things matter instead: the age key for sops, and (optionally) a record of past runs, which ARA or Semaphore can add later if wanted.

### Where it runs

Ansible's control node doesn't run on native Windows, so Ansible and OpenTofu run in WSL on the laptop. CI is GitHub Actions on GitHub-hosted runners: on each PR it runs markdownlint, `ansible-lint`, `yamllint`, and `tofu validate` (#31; [`.github/workflows/lint.yml`](../../.github/workflows/lint.yml)). Nothing applies automatically from CI yet. A GitHub-hosted runner can't reach the LAN, and a self-hosted runner inside the LAN would need credentials to the router. That's a later learning project in [ideas.md](../ideas.md#cicd-and-devops-learning-projects).

## Bootstrap: by hand first, then code

Code needs something to talk to. These steps stay manual and get written down, not automated:

1. **Proxmox:** IOMMU check and X710 passthrough test (#20).
2. **OPNsense VM:** created by hand in the Proxmox UI for the cutover, then imported into OpenTofu (#33). Building it with OpenTofu first would put a new tool on the critical path while the X710 return window is open. Importing afterwards teaches the same thing with less risk. Save `qm config <vmid>` to help the import.
3. **OPNsense console:** assign `ixl0` = WAN and `ixl1` = LAN, set the LAN IP, change the root password.
4. **OPNsense web UI:** create an `ansible` user with only the API privileges the playbook needs, plus an API key and secret, stored with sops.

From there, settings go in code (#32). The cutover can run on OPNsense defaults (LAN allow-all, DHCP on), with the eero fallback as the rollback. The first playbook pushes system settings and the DHCP reservations generated from [`network/hosts.yaml`](../../network/hosts.yaml), so that file stays the one source of truth. Firewall rules come with the VLAN plan (#12).

## Repo layout

```text
.sops.yaml                 sops creation rules (age public key)
ansible/
  ansible.cfg
  requirements.yml         pinned collections (oxlorg.opnsense, community.sops, ...)
  inventory/
    hosts.yml              groups: firewalls, proxmox, nas, pis (names match network/hosts.yaml)
    group_vars/<group>/    plain vars + secrets.sops.yml
  playbooks/               opnsense.yml, proxmox.yml, pis.yml
  roles/                   added when a playbook grows
terraform/
  bootstrap/               OpenTofu: the S3 state bucket (its own state moves into it)
  proxmox/                 OpenTofu: VMs (bpg/proxmox)
network/hosts.yaml         shared input: Ansible reads it, nothing copies it
services/<name>/           Compose stacks, deployed by Ansible
```

[`terraform/`](../../terraform/) keeps the name already used in the README and #19. OpenTofu reads the same `.tf` files.

## Consequences

- Two tools to learn, each where it's strongest. Ansible comes first, since OPNsense and the Pis need it before any new VM does.
- **Drift is the main risk.** A quick GUI fix that isn't codified gets reverted on the next run, or quietly lingers. The habit: run `--check --diff` before each change, and codify or revert anything it finds. `os-git-backup` diffs show what changed in the GUI.
- **Version coupling:** `oxlorg.opnsense` versions follow OPNsense releases, and API changes have broken modules before (routes and source NAT in 26.1). Pin the collection, and update it together with OPNsense.
- Config backups stay as the safety net, and the runbooks still apply. A fresh install plus the playbook becomes a second restore path to drill.
- Work is tracked in #31 (control node and secrets), #32 (OPNsense), and #33 (Proxmox).
