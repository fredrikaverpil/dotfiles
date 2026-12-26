# rpi5-homelab

The setup has taken inspiration from:

- [Raspberry Pi 5 on NixOS wiki](https://wiki.nixos.org/wiki/NixOS_on_ARM/Raspberry_Pi_5)
- [nvmd/nixos-raspberrypi](https://github.com/nvmd/nixos-raspberrypi)

## Hardware

- [Raspberry Pi 5](https://www.raspberrypi.com/), 16 GB RAM
- [Argon One V5 Dual M.2 NVMe](https://argon40.com/products/argon-one-v5-case-for-raspberry-pi-5)
- [Crucial P3 Plus PCIe Gen4 NVMe M.2 Internal SSD](https://www.crucial.com/products/ssd/crucial-p3-plus-ssd),
  1TB + 2TB
- 64 GB SD Card with Raspberry Pi OS 64-bit

## Preparations

### Install Argon One V5 Dual M.2 NVMe case

> [!WARNING]
>
> It seems the Argon installer bash script adds a bunch of `dtparams` that
> messes up power consumption to NVMe SSDs and/or Wi-Fi. Do NOT install it.

Install the Argon V5 Dual M.2 NVMe case. The installation explicitly mentions:

```ini
dtoverlay=dwc2,dr_mode=host
```

All in all, this is what I have in the `[all]` section:

```ini
[all]
dtparam=nvme
dtparam=pciex1
dtoverlay=dwc2,dr_mode=host
```

### Prepare bootloader on Raspberry Pi 5

- Ensure NVMe SSD is connected intended for the NixOS system.
- Boot Raspberry Pi OS from SD card.
- Update and upgrade: `sudo apt update && sudo apt full-upgrade -y`
- Enable PCIe: Edit `/boot/firmware/config.txt` and make sure `dtparam=pciex1`
  is in there. Reboot.
- Verify NVMe detection: `lsblk` should show `/dev/nvme0n1`.
- Update Bootloader (EEPROM) - Crucial for NVMe Boot:
  `sudo rpi-eeprom-config --edit`
  - Change `BOOT_ORDER` to `0xf461` so either USB or SD Card takes precedence.
  - Add `PCIE_PROBE=1`.
  - Save and exit.
- Reboot.

The boot order can be translated like this:

- 4 = USB
- 6 = SD card
- 1 = NVMe

### Write NixOS installer onto NVMe SSD

On the rpi5, in Raspberry OS booted off the SD card, install Nix and enable
flakes/nix-command:

```sh
sh <(curl -L https://nixos.org/nix/install) --daemon
```

Edit `/etc/nix/nix.conf` and add the following:

- `experimental-features`: add flakes support
- `trusted-users`, `extra-substituters` and `extra-trusted-public-keys`: needed
  for `nvmd/nixos-raspberrypi` build cache

```conf
experimental-features = nix-command flakes

trusted-users = root nixos fredrik
extra-substituters = https://nixos-raspberrypi.cachix.org
extra-trusted-public-keys = nixos-raspberrypi.cachix.org-1:4iMO9LXa8BqhU+Rpg6LQKiGa2lsNh/j2oiYLNOQ5sPI=
```

Restart `nix-daemon` or reboot.

## Deploy with nixos-anywhere

From another develpment machine (e.g. macOS), `cd` into this repo. We will now
deploy the `flake.nix` using `nixos-anywhere`. This is a one-time step for the
very first installation which includes NVMe SSD partitioning.

Install nixos-anywhere on the machine:

```sh
nix profile add nixpkgs#nixos-anywhere
```

Now we need to enable `root` password on the rpi5. Make sure the rpi5 is running
the Raspberry OS from SD Card. From the rpi5:

```sh
# SSH into rpi5
ssh root@raspberrypi.local

# Set root password
sudo passwd root
sudo sed -i 's/#PermitRootLogin prohibit-password/PermitRootLogin yes/' /etc/ssh/sshd_config
sudo systemctl restart ssh

# Add Nix to system PATH permanently
echo 'export PATH="/root/.nix-profile/bin:$PATH"' >> /etc/bash.bashrc
echo 'source /root/.nix-profile/etc/profile.d/nix.sh' >> /etc/bash.bashrc

# Also add to /etc/environment for system-wide access
echo 'PATH="/root/.nix-profile/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"' >> /etc/environment

# Install nixos-install
nix-env -iA nixpkgs.nixos-install-tools

# Exit shell
exit
```

Now, let's install NixOS onto the rpi5 remotely. From the development machine,
run:

```sh
# Use disko to partition and format the storage
nixos-anywhere --flake .#rpi5-homelab --build-on remote --phases disko root@raspberrypi.local

# Note: use `gparted` on the rpi5 to e.g. fully remove partitions.

# Build and deploy the NixOS configuration
nixos-anywhere --flake .#rpi5-homelab --build-on remote --phases install root@raspberrypi.local
```

Finally, remove the SD card from the rpi5 and reboot. It should now be possible
to SSH into the new system:

```sh
ssh fredrik@<ip-to-rpi5-homelab>
```

Change the password using `passwd`.

The install above skips stowing the dotfiles, as `~/.dotfiles` is not cloned
yet. Clone it and rebuild from it:

```sh
git clone https://github.com/fredrikaverpil/dotfiles.git ~/.dotfiles
sudo nixos-rebuild switch --flake ~/.dotfiles#rpi5-homelab
```

### Connect to Wi-Fi (optional)

This host normally runs on Ethernet, and the install flow above assumes it. Wi-Fi
is a fallback. Credentials are deliberately kept out of this (public) repo, so
there is no declarative SSID/password in the flake — WiFi is connected
imperatively via NetworkManager, which then persists the connection across
reboots.

Because this is a headless box, connecting Wi-Fi requires a local console
(attach a keyboard and monitor); if you can already SSH in over Ethernet you do
not need this step. From a local session:

```sh
# Using NetworkManager with wpa_supplicant backend
nmcli device wifi list # scan and show available networks
nmcli device wifi connect "YOUR_SSID" password "YOUR_PASSWORD"

# Alternative: use text-based UI for network configuration
nmtui

# Verify connection
ip a # verify connection and get IP
systemctl is-enabled sshd  # check if sshd is enabled
systemctl is-active sshd  # check if sshd is running
```

The saved profile is pinned to the interface name (`interface-name=wlan0`), and
that name can change on a nixpkgs bump — systemd 260 renamed the radio `wlan0`
→ `wld0`, after which the Pi silently stopped reconnecting on boot. Unpin it so
the profile keeps working across renames:

```sh
sudo nmcli connection modify "YOUR_SSID" connection.interface-name ""
```

## Post-install setup

### Second NVMe SSD for media storage

```sh
# Check so drive is visible
lsblk

sudo parted /dev/nvme1n1 mklabel gpt
sudo parted /dev/nvme1n1 mkpart primary ext4 0% 100%
sudo mkfs.ext4 -L "homelab-data" /dev/nvme1n1p1

# Check outcome
lsblk -f
```

After mounting (via `nixos-rebuild switch`:

```sh
# We will assume containers will run as `$(id fredrik)`
sudo chown -R fredrik:users /mnt/homelab-data
```

### Configure Tailscale VPN

After the system is deployed and running, set up Tailscale for secure remote
access:

```sh
# SSH into the Pi (local network)
ssh fredrik@<ip-to-rpi5-homelab>

# Set up Tailscale VPN
sudo tailscale up

# Follow the authentication URL provided
# Verify Tailscale is working
tailscale status
```

### Access Methods

**LOCAL NETWORK ACCESS:**

- SSH: `ssh fredrik@192.168.1.X` (Pi's local IP)
- Services: Direct access via local IP and ports

**REMOTE ACCESS VIA TAILSCALE (SECURE):**

- SSH: `ssh fredrik@rpi5-homelab` (Tailscale hostname)
- Services via SSH tunnels:

  ```sh
  ssh -L 9000:localhost:9000 fredrik@rpi5-homelab  # Portainer
  ssh -L 8096:localhost:8096 fredrik@rpi5-homelab  # Jellyfin
  ssh -L 2283:localhost:2283 fredrik@rpi5-homelab  # Immich
  ssh -L 3001:localhost:3001 fredrik@rpi5-homelab  # Gatus
  ssh -L 9090:localhost:9090 fredrik@rpi5-homelab  # Cockpit
  ssh -L 4567:localhost:4567 fredrik@rpi5-homelab  # LaraPaper
  ```

- Then access via: http://localhost:9000, http://localhost:8096, etc.
- Or direct Tailscale access: http://rpi5-homelab:9000 (if enabled)

**MONITORING:**

- Check Tailscale status: `tailscale status`
- View Tailscale logs: `journalctl -u tailscaled -f`
- Check fail2ban status: `systemctl status fail2ban`
- View banned IPs: `fail2ban-client status sshd`
- Unban an IP: `fail2ban-client set sshd unbanip <IP>`

### Start Immich and Gatus

Their containers are created at boot but not started. Start them in Portainer
(all four `immich_*` containers for Immich), or over SSH:

```sh
docker start gatus
docker start immich_redis immich_postgres immich_machine_learning immich_server
```

They stay stopped after a reboot, or a rebuild that changes their service.

### Set up LaraPaper (TRMNL server)

[LaraPaper](https://github.com/usetrmnl/larapaper) serves screens to the TRMNL
e-ink display, on <http://rpi5-homelab.local:4567>.

1. Register the first account right away: whoever gets there first owns the
   server. Signup closes after that.
2. Enable **Permit Auto-Join** in the header.
3. Hold the TRMNL's button for 5 seconds to reopen its Wi-Fi portal, choose
   **Custom Server** and enter `http://<ip-to-rpi5-homelab>:4567`. Give the Pi a
   DHCP reservation, so the address stays the same.

Proton calendar share links contain the decryption key: enter them in the web
UI only, never in this public repo.

`/var/lib/larapaper/app.env` holds the generated `APP_KEY`. The database and
images live in the Docker volumes `larapaper_database` and `larapaper_storage`.

### Configure Cloudflare Tunnel

The homelab uses Cloudflare Tunnel to securely expose services like Immich to
the internet. This provides HTTPS, DDoS protection, and hides your home IP
address.

#### Create Cloudflare Tunnel

1. **Log into Cloudflare Dashboard**:
   - Go to your domain → **Zero Trust** → **Networks** → **Tunnels**
   - Click **Create a tunnel**

2. **Configure Tunnel**:
   - Name: `homelab-tunnel`
   - Choose **Cloudflared** connector
   - Copy the tunnel token (starts with `eyJ...`)

3. **Add Public Hostname**:
   - Subdomain: `my-service`
   - Domain: `yourdomain.com`
   - Service: `HTTP://localhost:1234`
   - Save tunnel

#### Configure Pi

1. **Create tunnel directory**:

   ```sh
   sudo mkdir -p /etc/cloudflared
   sudo chmod 755 /etc/cloudflared
   ```

2. **Save tunnel credentials**:

   ```sh
   # Create tunnel.json with your tunnel token
   sudo nano /etc/cloudflared/tunnel.json
   ```

   Paste the tunnel token JSON (from Cloudflare dashboard)

3. **Set domain**:

   ```sh
   # Replace with your actual domain
   echo "yourdomain.com" | sudo tee /etc/cloudflared/domain
   ```

4. **Set permissions**:

   ```sh
   sudo chmod 640 /etc/cloudflared/tunnel.json
   sudo chmod 644 /etc/cloudflared/domain
   sudo chown root:cloudflared /etc/cloudflared/tunnel.json
   sudo chown root:root /etc/cloudflared/domain
   ```

#### Start Service

```sh
# Enable tunnel service
sudo systemctl enable cloudflared

# Start tunnel service
sudo systemctl start cloudflared

# Check status
sudo systemctl status cloudflared

# View logs
sudo journalctl -u cloudflared -f
```

#### Access Your Services

- Go to `https://my-service.yourdomain.com`
- Automatic HTTPS with Cloudflare certificate
- Works from anywhere on the internet
- No VPN required for users

#### Troubleshooting

- **Service won't start**: Check `/etc/cloudflared/tunnel.json` exists and has
  valid JSON
- **Domain errors**: Verify `/etc/cloudflared/domain` contains your domain name
- **Connection issues**: Check tunnel status in Cloudflare dashboard
- **502 errors**: Ensure Immich is running on port 2283

#### Security Benefits

- **IP Hidden**: Home IP is not exposed
- **DDoS Protection**: Cloudflare absorbs attacks
- **No Port Forwarding**: Router stays secure
- **Automatic HTTPS**: SSL certificates managed by Cloudflare
- **Access Control**: Optional authentication via Cloudflare Access

## Syncthing hub

The homelab is the always-on hub that keeps the `personal` Obsidian vault in
step across devices with [Syncthing](https://syncthing.net)
([`syncthing.nix`](syncthing.nix)). The vault stays on hardware I own; no cloud
holds it, except on plumbus (below). Settings every device shares (device IDs,
options, vault path, ignore patterns) live in
[`nix/shared/syncthing.nix`](../../shared/syncthing.nix), so devices cannot
drift.

| Device | Dials the hub over | Accepted from |
| --- | --- | --- |
| renoir | Tailscale (`rpi5-homelab`) | the tailnet |
| plumbus | Tailscale (`rpi5-homelab`) | the tailnet |
| wily | the LAN (`rpi5-homelab.local`, mDNS) | the LAN; it has no Tailscale |

- **Only the hub accepts connections.** It listens on `:22000`, opened in the
  firewall for wily on the LAN (`tailscale+` is trusted already). Each device
  is accepted only from its own network (`allowedNetworks`), and only known
  device IDs at all. The laptops listen on `127.0.0.1:22000` and dial out, so
  they expose nothing. Discovery, relays and NAT traversal are off everywhere,
  so nothing is reachable from the internet.
- **History lives here only:** staggered versioning keeps old versions in the
  vault's `.stversions/` for a year. It keeps only changes that arrive from
  other devices, and shares the disk with the vault, so it is no backup.
- **Conflicts:** the newer change wins; the other is kept as
  `*.sync-conflict-*` and syncs to every device until deleted. The kaizen
  [sync plugin](../../../kaizen/nix/plugins/sync/README.md) shows them.
- **plumbus keeps its vault in iCloud** (Obsidian's iCloud folder), so the
  iPhone reaches it; plumbus bridges iCloud and Syncthing. Its Syncthing runs
  from home-manager (launchd). iCloud may evict files to dataless placeholders;
  Syncthing reads them back in when it needs them.
- **GUI and API:** on `127.0.0.1:8384` on every device. Reach the hub's with
  `ssh -L 8385:localhost:8384 fredrik@rpi5-homelab`, then
  <http://localhost:8385>.

Adding a device: run `syncthing generate` on it, so its device ID is known
before the first start and the key never leaves it. Add the ID to
`nix/shared/syncthing.nix`, the device and its `allowedNetworks` to the hub's
`syncthing.nix`, and a host `syncthing.nix` that dials the hub. Start it with
an empty vault folder: an outdated copy brings moved notes back at their old
paths on every device.

## Backup Configuration

Automated restic backups for Immich to Hetzner Storage Box using two separate
services: backup upload and validation.

**Setup**:

```sh
~/.dotfiles/nix/hosts/rpi5-homelab/scripts/setup-restic-backup.sh
```

After completing the setup script steps, run the following from the
rpi5-homelab:

```sh
# Copy key (requires Hetzner box password) onto Hetzner box
cat ~/.ssh/id_ed25519.pub | ssh -p23 uXXXXX@uXXXXX.your-storagebox.de install-ssh-key

# Connect to test the SSH connection (optional)
ssh uXXXXX@uXXXXX.your-storagebox.de -p 23
exit  # exit back to rpi5-homelab

# Initialize restic repo with encryption password
sudo bash -c 'restic init --repo "$(grep RESTIC_REPOSITORY /etc/restic/immich-config | cut -d= -f2)" --password-file /etc/restic/immich-password'
```

### Manual Operations

**Run backup**:

```sh
sudo systemctl start restic-backups-immich.service
```

**Run validation**:

```sh
sudo systemctl start restic-validation-immich.service
```

**Check status**:

```sh
# Backup service
sudo systemctl status restic-backups-immich.service
sudo systemctl status restic-backups-immich.timer

# Validation service
sudo systemctl status restic-validation-immich.service
sudo systemctl status restic-validation-immich.timer
```

**View logs**:

```sh
# Backup logs
sudo journalctl -u restic-backups-immich.service --since "today" --no-pager
sudo journalctl -u restic-backups-immich.service -f

# Validation logs
sudo journalctl -u restic-validation-immich.service --since "today" --no-pager
sudo journalctl -u restic-validation-immich.service -f

# Both services
sudo journalctl -u restic-backups-immich.service -u restic-validation-immich.service --since "today" --no-pager
```

**List snapshots**:

```sh
sudo -E restic -r $(grep RESTIC_REPOSITORY /etc/restic/immich-config | cut -d= -f2) --password-file /etc/restic/immich-password snapshots
```

### Validation & Testing

**Test backup integrity**:

```sh
sudo /etc/homelab/scripts/validate-immich.sh --validate
sudo /etc/homelab/scripts/validate-immich.sh --validate --snapshot abc123
```

**Download backup files**:

```sh
sudo /etc/homelab/scripts/validate-immich.sh --save
sudo /etc/homelab/scripts/validate-immich.sh --save --snapshot abc123
```

### Restore Operations

**Production restore** (DESTRUCTIVE):

```sh
sudo /etc/homelab/scripts/validate-immich.sh --restore
sudo /etc/homelab/scripts/validate-immich.sh --restore --snapshot abc123
```

### Troubleshooting

**Check repository health**:

```sh
sudo -E restic -r $(grep RESTIC_REPOSITORY /etc/restic/immich-config | cut -d= -f2) --password-file /etc/restic/immich-password check
```

**Service-specific issues**:

```sh
# Backup service issues
sudo journalctl -u restic-backups-immich.service --since "today" --no-pager

# Validation service issues
sudo journalctl -u restic-validation-immich.service --since "today" --no-pager

# Manual validation test
sudo /etc/homelab/scripts/validate-immich.sh --validate
```

**Common issues**:

- **Backup fails**: Check disk space and Hetzner connectivity
- **Validation fails**: Check PostgreSQL container availability, run manual test
- **Both services fail**: Check restic configuration and network connectivity
- **Partial success**: Backup works but validation fails - investigate
  validation logs
