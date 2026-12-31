---
name: t3os-remote-install
description: Replace the operating system of a remote PC with t3os (pingdotgg/t3os) over SSH, with no USB stick and nobody at the PC. Use when the user wants t3os on a machine that already runs Linux and is reachable by SSH or Tailscale, wants to repeat such an install on a new machine, or an install like this stopped halfway. ERASES the disk of that PC.
---

# Install t3os on a remote PC

t3os normally needs a USB stick and a person. This does it over SSH:

1. The normal t3os installer runs in a VM here, on a virtual disk with the size, model and serial number of the real one. The result is the *golden image*.
2. The PC starts once into a *rescue*: a small Linux that runs only from RAM and has the host name, SSH host key and Tailscale login of the PC.
3. The rescue backs up the old disk to this computer, then writes the golden image over it. Once the image is in the RAM of the PC, the rest needs no connection.
4. t3os starts with the same addresses and SSH host key, finishes its first start, and restarts.

If something fails, the PC comes back by itself:

| When | What happens |
| --- | --- |
| Nobody holds the rescue | Its timer restarts the PC, and the old system starts. Nothing was changed |
| The write or its byte check fails | The rescue stays up, reachable by SSH as root |
| t3os is not reachable 15 minutes after a start | It restarts. After two such starts, GRUB starts the rescue from `/boot`. This holds until t3os was reachable once after its own first restart |

Not covered: a t3os that stops before its services start (a kernel that hangs, an emergency shell), a dead disk, and a power cut during the write. Then somebody must go to the PC. Say this to the user before the first run.

## What you need

- **Here:** x86-64 Linux with `/dev/kvm`, Docker, `rsync`, and 60 GB free, plus the size of the backup. No root. Run nothing of this on the PC itself.
- **The PC:** x86-64, GRUB, wired network with DHCP, SSH with a key for a user with `sudo` without a password. The old system is on one disk, on ext4 or XFS, with or without LVM, not encrypted. `probe.sh` checks this and stops at what does not fit. It only notes a fixed address and other disks: read its notes.
- **Only `/` is backed up.** `probe.sh` stops when the disk has other file systems, such as a separate `/home` or a Windows partition, because they are erased too. Copy them to another computer first. Set `LOSE_PARTITIONS=1` only when the user has said that they may go.
- **The user's yes** for erasing that disk. It names the PC and the disk.

`$S` is the `scripts` folder of this skill. State is in `~/.config/t3os/remote/<name>/`, private to you. Each script can run again after a stop. Long ones belong in the background, with their output in a file.

About 2 hours in all, most of it waiting. The old system is off from the backup on: about 40 minutes with 13 GB of backup over 100 Mb/s. On the same network, put `addr=<LAN address>` before `backup.sh`, `deploy.sh` and `restore.sh`: faster than Tailscale.

## 1. Prepare here

1. Get t3os: unpack the newest release into `~/t3os` (its README says how), then `~/t3os/stick/build.sh fetch`. If a package layer or ISO checksum fails, run it again.
2. Make a key without a passphrase, only for this: `ssh-keygen -t ed25519 -N '' -f ~/.ssh/t3os`. Add it to `authorized_keys` of the PC. Test it with a connection of its own, not through a shared `ControlMaster`: `ssh -i ~/.ssh/t3os -o IdentitiesOnly=yes -o ControlPath=none <user>@<address> sudo -n true`.
3. `$S/probe.sh <name> <user>@<address>`. It saves the facts of the PC and pins its SSH host key.
4. Write `~/.config/t3os/remote/<name>/build.env`, mode 600. `T3OS_USER` should be the old user, so that restored files fit. All settings: `~/t3os/stick/README.md`.

   ```
   SSH_KEYS_FILE=/home/<you>/.config/t3os/authorized_keys
   T3OS_USER=<user>
   T3OS_HOSTNAME=<name>
   T3OS_TIMEZONE=<zone from probe.sh>
   T3OS_INSTALL_PING=0
   ```

   `SSH_KEYS_FILE` holds `~/.ssh/t3os.pub` and each key that must get in later. A PC that is in a tailnet keeps its login. Never set a Tailscale key here: the rehearsal would join with it. A PC without Tailscale joins after the install with `sudo tailscale up --operator=$USER`, and the user opens the link.
5. `$S/build-rescue.sh`, then `$S/golden.sh <name>`. About 10 minutes. After any change to `rescue/`, run both again (`golden.sh <name> seal pack` is enough) and rehearse again: the image holds a copy of the rescue.

## 2. Rehearse

Both must pass. Do not skip them because the last PC worked.

1. `$S/rehearse-vm.sh <name>`: about 40 minutes in a VM. Old disk, rescue, deploy, first start of t3os, and the way back to the rescue.
2. Look at what the restart of the PC would stop: agents, tmux, `who`, and CI jobs with `ps -eo args | grep '[R]unner.Worker'` (`pgrep -f` finds itself). Wait for it, or ask.
3. `$S/arm.sh <name> rehearse`: the real PC starts the rescue, reports its hardware under the kernel of t3os, and must return to the old system by itself. Nothing is erased.

## 3. Back up

1. Write down what must live on: logins, agent state, CI runners, services and timers of the system and the user, other accounts, cron, Docker volumes. Check each Git checkout for uncommitted and unpushed work.
2. Stop CI runners, so that no job starts on a PC that goes away.
3. `$S/arm.sh <name> hold`, then `$S/backup.sh <name>`. It copies the root file system without caches and checks the copy. Give paths to leave out as `./path`. Changed your mind? `ssh root@<address> rescue-reboot` starts the old system again. After that, the backup is old: `deploy.sh` refuses it.
4. Test the copy, because it will be the only one: unpack a part of it into a private folder, open its databases (`pragma quick_check`), look for the login files by name and size, then delete that folder.

The backup holds every login of the PC. It stays on this computer, private. Never print from it.

## 4. Replace

`$S/deploy.sh <name> erase`. From here the old system is gone. The script follows the PC until t3os answers. If it stops, run it again: it goes on, only follows, or starts a failed try again.

Then wait for the end of the first start. t3os restarts the PC once by itself, so do not work on it before that:

```bash
$S/with.sh <name> ssh <name> 'ls /var/lib/t3os/done && uptime && cat /etc/issue.d/t3os.issue'   # "ready", and up since after "done"
```

## 5. Bring the machine back

In this order. `desktop.sh` changes the settings of Claude Code and Codex, so it comes after their old files.

1. **Files:** `$S/restore.sh <name> list '<regex>'`, then `$S/restore.sh <name> put <path>...`. Take logins and state, not system files: packages, `/etc/ssh`, network and boot belong to t3os. Leave out `~/.ssh/authorized_keys`, `~/.ssh/config` and what t3os made itself (`~/.claude.json`, `~/.codex/*.sqlite`, `~/.local/bin/claude`, `~/.local/bin/codex`).
   - GOAT host, below the home folder: `.goat2`, `.local/share/goat2-host`, `.local/share/goat2-provider-tools`, `.local/bin/goat2*`, `.ssh/goat2-pen`, `.config/systemd/user/goat2-host.service`, the `.d` folder next to it and its link in `default.target.wants`. Then `systemctl --user daemon-reload` and `enable --now goat2-host`. It is the same host as before in GOAT, with its threads and provider logins.
     - Then `goat2-host update --yes` and `goat2-host status`. GOAT does not update a service that has a `.d` folder ("service has systemd drop-ins"). When that folder only sets a PATH that the unit has too, move it away first.
   - GitHub runners: the runner folder without `_work` and `_diag`, and its units with their `.d` folders and links. They need no new registration.
2. **A login may live on one machine only.** Moving `~/.codex/auth.json` or a GOAT identity is right here because the old system is gone. Never start the same one on two machines.
3. **Accounts and services:** other users with their old IDs, units with `systemctl daemon-reload` and `enable --now`, Docker, runners.
4. **Dotfiles and agent-home:** run `bootstrap.sh` of agent-home on the PC, as its README says. It takes the dotfiles branch `t3os-headless` when it finds t3os. With `~/.config/gh` restored, it asks nothing. A PC that is new to GOAT also needs `GOAT_JOIN_CODE`.
5. **Agent screens:** `$S/with.sh <name> ~/t3os/stick/desktop.sh <name>`. `with.sh` makes plain `ssh <name>` work for the scripts of t3os and leaves `~/.ssh/config` alone.
   - GOAT has its own list of MCP servers. For the screen tools of t3os in its Claude chats, add the server there: name `desktop`, command `/usr/bin/python3`, argument `/usr/local/lib/t3os/desktop_mcp.py`. In the GOAT app: Settings, Skills & MCP, Add server. Look at "Applying settings on" first, or it changes all machines. Chats started on this machine get it, tasks sent from another machine do not.
   - The GOAT app on the t3os screen needs `GOAT2_DATA_DIR=$HOME/.goat2` and the version of the server. Without the variable it starts a second, empty GOAT in `~/.goat2-release`.

## 6. Check, then clean up

- `$S/with.sh <name> ~/t3os/bin/t3os-doctor <name>`, and `systemctl --failed` for the system and the user.
- One real use of each thing. A service that is "active" is not a check:
  - **Agents:** one task per provider. One of them opens Chrome on a private screen (`desktop` tools or `t3os-space`) and sends back a picture.
  - **GOAT:** a worktree of a repository, a message to a running agent, an interrupt, a schedule that runs once and is deleted.
  - **Browser:** a page in the language of the user, a video, a form with copy and paste, a download, `chrome://gpu`, `chrome://sandbox`. A single site that does not open is often the DNS server of the provider: compare with `dig @1.1.1.1`.
  - **System:** `docker run`, `docker build`, `bwrap`, a VNC login, the port of T3 Code from another machine, the runners online at GitHub.
- Restart once more and check again. That is the state the PC has after the next power cut.
- Then `$S/finish.sh <name>` takes the rescue off the PC, and one more restart shows that it starts without it. Do not leave the rescue there for good: when GRUB loses its variables, the rescue starts instead of t3os.
- Delete `golden.qcow2`, `disk.raw`, `rehearsal.raw` and `t3os.iso` here, and `~/t3os/stick/.cache/stage`: it holds the settings of the install.
- The backup is the last copy of the old system, and it holds logins. Tell the user its path. When they want it gone, run `$S/restore.sh <name> missing` first: it lists by folder what the PC does not have. Put back what cannot be made again, such as SSH keys of `root`, and check that old Git clones have nothing unpushed. Then delete the `backup` folder.
- Ask whether the user wants T3 Code. If they work only in GOAT: `systemctl --user disable --now t3code.service` on the PC. That frees about 250 MB or more and closes port 3773. The screens of t3os do not need it. After that, `t3os-doctor` always reports `jobs.t3-local FAIL`. If they want it, they pair it: `t3 pair` prints secrets, so never run it.
- Tell the user when the Tailscale key of the PC expires.

## When something is wrong

| You see | Do |
| --- | --- |
| No answer after `arm.sh` | Wait for the timer (15 minutes), then try the old user. The rescue log is on the screen of the PC only |
| `FAILED in: ...` from `deploy.sh` | Read the log it prints, fix the cause, run `deploy.sh` again. Do not restart the PC, unless it failed in `checking`: later, the disk is half written |
| `root` answers instead of the t3os user after the deploy | t3os was not reachable twice. Mount `/dev/ubuntu-vg/ubuntu-lv` and read `/var/log/journal` with `journalctl -D`. Every restart leads back here until you allow t3os two more starts: mount the ext4 partition of `/boot` on `/mnt`, `grub-editenv /mnt/grub/grubenv set t3os_tries=2`, `umount /mnt`, `rescue-reboot`. Or write it again: `NO_BACKUP=1 $S/deploy.sh <name> erase` |
| The first start hangs at a step | `/var/lib/t3os/<step>.log` on the PC |
| The host key changed | Stop. It is another machine, or the old key was not carried over |
