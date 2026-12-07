# OPNsense backup and restore

**Goal:** be able to put the router back exactly as it was, after a bad change, a failed upgrade, or a dead VM disk.

OPNsense keeps its whole configuration in one file, `/conf/config.xml`: interfaces, firewall rules, DHCP reservations, DNS, users, certificates, and plugin settings. Back up that file and you can rebuild the router on a fresh install in minutes. Installed plugin *packages* aren't in it, but their settings are, and OPNsense reinstalls missing plugins listed in the config **(verify)**.

## Three layers of backup

| Layer | Protects against | Restore time | How |
| --- | --- | --- | --- |
| Config history (inside OPNsense) | A bad change made in the GUI | Seconds | System → Configuration → History |
| `config.xml` download | A broken or lost VM | ~15–30 min (reinstall + restore) | System → Configuration → Backups |
| Proxmox `vzdump` of the VM | A broken VM disk, a failed upgrade | ~10 min | Proxmox backup job |

The `config.xml` download is the one that matters most: it's small, works on any OPNsense install of the same or newer version, and doesn't depend on Proxmox. The `vzdump` is faster to restore but tied to Proxmox and this hardware.

## Back up

### When

- Before every OPNsense upgrade, plugin install, or interface change
- After any change you'd be upset to lose
- On a schedule, once something automated exists (see [Automating it](#automating-it))

### `config.xml` download (manual)

1. System → Configuration → Backups → **Download configuration**.
2. Tick **Encrypt this configuration file** and set a password. Store the password in your password manager, not next to the file. The file holds password hashes, private keys, and VPN keys.
3. Leave "Do not backup RRD data" ticked unless you want the graphs (they make the file much bigger).
4. Save it as `opnsense-config-YYYY-MM-DD.xml` to the NAS `archive` share under `opnsense/`, and keep a copy on the laptop.
5. **Never commit it to this repo**, even encrypted. The repo is the design; the backup is state.

### Proxmox `vzdump` of the VM

1. In Proxmox: Datacenter → Backup → add a job for the OPNsense VM, mode **Snapshot**, to the `pbs` storage (Proxmox Backup Server on the NAS, [decision 013](../decisions/013-proxmox-backup-server-on-nas.md)). After the rebuild, Ansible defines this job.
2. Run it once by hand after the cutover and check the job log for errors.

**Passthrough caveat (verify):** a VM with a passed-through PCI device can't live-migrate or save RAM state. Disk backups with `vzdump` are expected to work, but Proxmox may refuse VM *snapshots* (`qm snapshot`) for this VM. Test both once and record what works here. If snapshots are refused, the `config.xml` download is your pre-change safety net.

## Restore

Pick the smallest restore that fixes the problem.

### A. Undo a bad GUI change (VM still works)

1. System → Configuration → History.
2. Compare the latest revisions to find the change, then **Revert** to the revision before it.
3. If the web UI is unreachable, use the console instead (below, option 13).

### B. Web UI is unreachable, VM boots

Use the Proxmox console (VM → Console). The OPNsense console menu:

- **13) Restore a backup:** picks a revision from the local history, the same as A.
- **1) Assign interfaces:** if the interface names changed (for example after a hardware change, `ixl0`/`ixl1` became something else). WAN = `ixl0`, LAN = `ixl1`.
- **2) Set interface IP address:** to put the LAN back on 10.20.4.1/22.
- **3) Reset the root password.**
- **4) Reset to factory defaults:** last resort before a reinstall; then go to D.

### C. Restore the whole VM from `vzdump`

1. Proxmox → `pbs` storage → Backups → select the latest OPNsense backup → **Restore**. Restoring over the existing VM ID replaces it.
2. Check that the PCI passthrough entry (`hostpci0`) still points at the X710 before starting the VM.
3. Start it, then check from the console that `ixl0` and `ixl1` are present.
4. If the backup is older than the last config change, follow up with D's step 4 using the newest `config.xml`.

### D. Reinstall and import `config.xml`

1. Create a new VM with the same settings (passthrough of the X710 included) and boot the OPNsense installer ISO. Use the same OPNsense version as the backup, or newer.
2. Install. When it asks, assign `ixl0` = WAN and `ixl1` = LAN.
3. Log in to the web UI at the default LAN address from a laptop wired to the switch (see [Out-of-band access](#out-of-band-access)).
4. System → Configuration → Backups → **Restore configuration**, choose the file, enter the encryption password, restore. The router reboots with the old config.
5. If the restore reassigns interfaces to names that don't exist, fix them from the console with option 1.
6. Run the checks from #11: DHCP, DNS, IPv6 (if used), internet from wired and Wi-Fi.

The installer can also import a config from a USB stick during install **(verify)**, but in a VM the web UI restore is simpler.

### E. Reinstall and re-run the playbook

Once the config lives in Ansible (#32): do D's steps 1–2, redo the bootstrap from [decision 006](../decisions/006-config-as-code-tooling.md) (console interface assignment, LAN IP, API user), then run `ansible-playbook playbooks/opnsense.yml`. Use `config.xml` (D) when the playbook doesn't cover everything yet.

### If none of this works quickly

Use the [eero fallback](eero-fallback.md) to get the house online, then keep working on OPNsense without time pressure.

## Out-of-band access

When OPNsense is down, nothing hands out DHCP and you may not be able to reach Proxmox or the switch. Prepare for that:

- **Out-of-band controllers first** ([decision 012](../decisions/012-out-of-band-access.md)): from a device on `mgmt` (the recovery laptop on the management switch, or the Pi 4), Intel AMT at 10.20.10.40 gives the MS-01's console and power button through MeshCommander, and the JetKVM at 10.20.10.41 gives the NAS console. Both have static addresses, so they work without OPNsense. From outside the house they're reachable only while OPNsense is up (Tailscale, #56)

- The Proxmox host has a static address (10.20.4.30) in `/etc/network/interfaces`, not DHCP, so it stays reachable when the router is down **(verify)**.
- Plug the laptop into a Sodola RJ45 port (all four are in use: borrow port 2 from `pihole2`, or use the SM5310-T in a spare SFP+ port) and give it a static IP, for example 10.20.4.250/22 with no gateway. Then open `https://10.20.4.30:8006` for the Proxmox console.
- For a fresh OPNsense install, the default LAN address is 10.20.1.1/24 **(verify)**. Give the laptop 10.20.1.250/24 until the config is restored.
- If the switch is the problem, the MS-01's spare 2.5GbE port can reach the Proxmox host directly once it's bridged or given an address. Set that up in advance if you want it.

## Automating it

A manual download works only if you remember. Options to automate, roughly from simplest:

- **`os-git-backup` plugin:** pushes `config.xml` to a git remote on every change. Use a **private repo separate from this one**, since the file holds secrets. Good practice for a DevOps workflow, and you get diffs of every config change.
- **Built-in Nextcloud or Google Drive backup** (System → Configuration → Backups): needs a cloud account; files are encrypted with a password you set.
- **A cron job on the NAS** pulling the config over the OPNsense API. Most flexible, most to maintain.

Pick one after the cutover and track it as its own issue.
