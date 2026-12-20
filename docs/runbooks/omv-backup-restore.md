# OMV backup and restore

**Goal:** get the NAS back after a dead OS disk, a failed OMV upgrade, or a bad config change, without touching the data on the pool.

## What needs protecting

The NAS has two very different kinds of state:

| State | Where | Protected by |
| --- | --- | --- |
| **OS + OMV config** | Samsung 840 PRO (SATA1): Debian, OMV, its config database (`/etc/openmediavault/config.xml`), plugins, Docker | This runbook |
| **Data** | 3× 8TB data disks + 8TB parity (USB JBOD), 1TB SanDisk | SnapRAID (#7) and the backup plan (#5), not this runbook |

The good news: mergerfs + SnapRAID keep each data disk as a plain ext4/XFS filesystem. Losing the OS disk doesn't lose data. A fresh OS can mount the disks again and read everything.

**Why not just copy `config.xml`?** OMV doesn't support restoring its config database onto a different install. Its format changes between versions and it refers to disks by UUID and internal IDs. Copying it over a fresh install can leave a broken system. Back up the **whole OS disk** instead, which is what the backup plugin does.

## Back up

### OS disk image (openmediavault-backup plugin, already installed)

1. Create a shared folder for backups on the **mergerfs pool**, for example `omv-backup` (not on the OS disk, or it dies with it).
2. System → Backup:
   - **Shared folder:** `omv-backup`
   - **Method:** `fsarchiver` (compressed, file-level image of the OS partitions; restores to a different-sized disk) **(verify the options in your plugin version)**. `dd` is the alternative: a raw image, larger, and the target disk must be at least as big.
   - **Keep:** 7 days, or whatever fits.
   - Enable the **scheduled job** (weekly is enough; the OS disk changes little).
3. Run it once by hand and check that the folder holds the image plus the partition table and boot files the plugin saves alongside it (`.sfdisk`, `.blkid`, grub files **(verify names)**).
4. Copy the newest backup set to the laptop after big changes.
5. Run a backup **before every OMV major upgrade** and before installing or removing plugins.

### Notes to keep with the backup

Save these in the same folder (plain text, no secrets) so a from-scratch rebuild is possible even if the image is bad:

```bash
lsblk -o NAME,SIZE,FSTYPE,UUID,MOUNTPOINT > lsblk.txt
cat /etc/fstab > fstab.txt
cat /etc/snapraid.conf > snapraid.conf.txt   # or the path OMV generates (verify)
omv-confdbadm read conf.system.filesystem.mountpoint > mountpoints.json
dpkg -l 'openmediavault*' > omv-packages.txt
```

## Restore

Pick the smallest restore that fixes the problem.

### A. Bad config change, system still boots

1. Undo it in the web UI and **Apply**.
2. If the web UI won't load, log in on the console or over SSH and run `omv-firstaid` to reset the web UI or the network config.

### B. Failed upgrade or broken OS, disk is fine

Restore the image onto the same disk (C, skip step 1).

### C. OS disk dead: restore the image to a new disk

1. Fit a replacement SSD on SATA1. **Unplug the USB JBOD and the SanDisk** while restoring, so nothing writes to a data disk by mistake.
2. Boot a live USB with `fsarchiver` (SystemRescue includes it **(verify)**).
3. Copy the backup set to the USB stick or a network share the live system can reach. With the JBOD unplugged, the pool isn't available, so stage the files from the laptop copy.
4. Recreate the partition table from the saved `.sfdisk` file:

   ```bash
   sfdisk /dev/sdX < backup.sfdisk   # sdX = the NEW OS disk. Check with lsblk first
   ```

5. Restore each partition from the `.fsa` archive:

   ```bash
   fsarchiver archinfo backup.fsa              # lists the filesystems in the archive
   fsarchiver restfs backup.fsa id=0,dest=/dev/sdX2
   ```

6. Reinstall the bootloader (UEFI): chroot into the restored root and run `grub-install` + `update-grub`, or follow the plugin's restore notes **(verify the exact steps on a drill)**.
7. Reboot without the live USB, then plug the JBOD and the SanDisk back in.
8. Check: the web UI loads, Storage → File Systems shows every disk mounted, the mergerfs pool is online, shares work from a laptop.
9. Run `snapraid diff` (not `sync`) and read the output. If it reports a large number of deleted files, a disk didn't mount; stop and fix that before any sync, or SnapRAID will record the loss in parity.

### D. No usable image: rebuild from scratch

Slower, but the data is safe.

1. Install the same OMV version on the new disk, then omv-extras and the plugins from [network-plan.md §3](../network-plan.md#3-storage--xps-8910-nas).
2. Plug in the JBOD. Storage → File Systems → **mount** each existing filesystem (don't create or format anything). Use `lsblk.txt` to match disks.
3. Recreate the mergerfs pool with the same branches and policy (`epmfs`/`mfs`, 50G minimum free).
4. Recreate SnapRAID with the same data/parity/content assignments from `snapraid.conf.txt`. Then `snapraid diff` before any `sync`, as in C step 9.
5. Recreate shared folders **pointing at the existing directories**, then SMB/NFS shares, users, and scheduled jobs.
6. Reapply hardening (#6) and the DHCP reservation for the new NIC MAC in [`network/hosts.yaml`](../../network/hosts.yaml) if it changed.

The `omv-regen` tool from the omv-extras community automates much of D by replaying a saved config onto a fresh install **(verify it supports your OMV version)**. Worth a look once the NAS is stable.

## Drill

Do C once before the NAS holds data you can't replace: restore to a spare SSD, boot it, and check that it comes up with the pool mounted. Record what was wrong in this runbook.
