# My NixOS configuration

This is my personal NixOS configuration for my NixOS machines.

## Structure

The Nix configuration is structured as follows:

### Flake

My NixOS configuration is using flakes, which must be explicitly enabled in the nix config.

Furthermore, it is following the so called "dendritic" pattern,
in which nix files define ["modules" of the flake-parts framework](https://flake.parts)
which are then combined to form multiple final system configurations for the different hosts.

### NixOS configuration

#### Core modules

| Module | Description |
| :---: | :--- |
| [Alerts](./nixos/core/alerts.nix) | Adds discord webhook notifications for system alerts |
| [Backup](./nixos/core/backup.nix) | Sets up [kopia](https://kopia.io/) for scheduled backup to central server |
| [Containers](./nixos/core/containers.nix) | Sets up [Docker](https://www.docker.com/) |
| **[Essential](./nixos/core/essential.nix)** | Configuration options shared across all hosts like enabling flakes and setting the right timeZone |
| [Facter](./nixos/core/facter.nix) | [Nixos-facter](https://github.com/nix-community/nixos-facter) derives hardware configuration from generated file |
| [Home Manager](./nixos/core/home-manager.nix) | Sets common [Home Manager](https://github.com/nix-community/home-manager) options |
| [Maintenance](./nixos/core/maintenance.nix) | Enables automatic upgrades and garbage-collection |
| [Network](./nixos/core/network.nix) | Installs [Tailscale](https://tailscale.com/) and other network quirks |
| [Options](./nixos/core/options.nix) | Defines custom options used and set by other modules |
| [Performance](./nixos/core/performance.nix) | Adjusts some performance-impacting settings based on the hardware of system |
| [Power Efficiency](./nixos/core/power-efficiency.nix) | Use PowerTOP to improve power efficiency |
| [Secrets](./nixos/core/secrets.nix) | Secret management via [agenix](https://github.com/ryantm/agenix) + [agenix-rekey](https://github.com/oddlama/agenix-rekey), required for all modules which import secrets. Also handles user passwords |
| [Security](./nixos/core/security.nix) | System hardening settings |
| [SSH](./nixos/core/ssh.nix) | Enables OpenSSH server |
| [Users](./nixos/core/users.nix) | Adds my user along with authorized SSH keys and shells |

#### Desktop modules

| Module | Description |
| :---: | :--- |
| [Desktop Environment](./nixos/desktop/desktop-environment.nix) | Setup KDE and standard apps |
| [Extra App Formats](./nixos/desktop/extra-app-formats.nix) | Support AppImages, Flatpaks and more unpatched apps |
| [Gaming](./nixos/desktop/gaming.nix) | Setup Steam, Heroic, and [Feral gamemode](https://github.com/FeralInteractive/gamemode) |
| [Secure Boot](./nixos/desktop/secure-boot.nix) | Switch to Lanzaboote bootloader and enable TPM2 support |

#### Extra modules
Modules to be enabled on a case-by-case basis for selected hosts

| Module | Usecase | Description |
| :---: | :---: | :--- |
| [Intrusion Detection](./nixos/extra/intrusion-detection.nix) | Exposed servers | Detect and alert on potential system intrusions using [Falco](https://falco.org/) |
| [Intrusion Prevention](./nixos/extra/intrusion-prevention.nix) | Exposed servers | Detect and block malicious connections using [CrowdSec](https://docs.crowdsec.net/) |

#### Profiles

Combined set of modules + configuration for specific use-cases

| Profile | Description |
| :---: | :--- |
| [Bootstrap](./nixos/profiles/bootstrap.nix) | Minimal set of modules for initial deployment |
| [Desktop](./nixos/profiles/desktop.nix) | Modules for desktop/laptop setups |
| [Server](./nixos/profiles/server.nix) | All modules relevant for headless servers |
| [WSL](./nixos/profiles/wsl.nix) | Modules relevant for a [NixOS-WSL](https://github.com/nix-community/NixOS-WSL) setup |

#### Systems

Final configurations for specific hosts, using the appropriate profile + host-specific configuration settings

| System | Uses profile | Description | Notes |
| :---: | :---: | :--- | :--- |
| [Blueberry](./nixos/systems/blueberry/configuration.nix) | Server | Raspberry Pi 3b+ | |
| [Broccoli](./nixos/systems/broccoli/configuration.nix) | Desktop | Dual-boot PC | |
| [Orange](./nixos/systems/orange/configuration.nix) | Server | Virtual cloud server | |
| [PC WSL](./nixos/systems/pc-wsl.nix) | WSL | WSL setup on my PC | |
| [Pepper](./nixos/systems/pepper/configuration.nix) | Desktop | HP Laptop | Defect USB controller: no USB2 or webcam |
| Misc: [Setup images](./nixos/systems/setup-images.nix) | Bootstrap | CD installer and SD card images for initial deployments | |


## Deploy to new host

1. Build one of the [setup images](./nixos/systems/setup-images.nix), flash to storage media
2. Boot host and wait for it to be reachable via ssh
3. Perform the necessary partitioning and formatting steps
4. Define new host in `nixos/systems/<hostname>/configuration.nix`, save the output of `nixos-generate-config --show-hardware-config` on new host unmodified as `nixos/systems/<hostname>/hardware-configuration.nix` and import it
5. Reboot into the new system
6. Generate facter file on new host:

```bash
# Your machine
ssh <user>@<host> 'sudo nix --extra-experimental-features "nix-command flakes" run nixpkgs#nixos-facter -- -o facter.json'
ssh <user>@<host> sudo chown <user> facter.json
mkdir -p ./secrets/hosts/<hostname>
scp <user>@<host>:facter.json secrets/hosts/<hostname>/facter.json
git -C ./secrets add hosts/<hostname>
```

7. Rekey relevant secrets via host-key:

```bash
# Your machine
mkdir -p ./secrets/hosts/<hostname>
scp <user>@<host>:/etc/ssh/ssh_host_ed25519_key.pub ./secrets/hosts/<hostname>
git -C ./secrets add hosts/<hostname>
nix develop
agenix rekey
git -C ./secrets add rekeyed/<hostname>
```

8. Copy over nixos configuration to host:

While we could also deploy remotely, this way we have a local copy and auto-upgrades work.
First copy over the flake to the host into your preferred location.
Then run `./promote-to-etc-nixos.sh` on the host to copy it into `/etc/nixos`.

```bash
# Your machine
rsync -a --progress -e ssh --exclude='result*' --exclude='*.img' ./ <user>@<host>:~/nixos
ssh <user>@<host> 'cd ~/nixos && ./promote-to-etc-nixos.sh'
```

9. Connect to host and switch to the new configuration:

```bash
# New host
cd /etc/nixos
# Recommended to use terminal multiplexer like tmux to allow detaching from long running switch process
<tmux>
nh os switch . --hostname <hostname> <--ask>
```

10. Restart system to apply boot changes: `sudo reboot`


## Update existing host

```bash
# Your machine
rsync -a --progress -e ssh --exclude='result*' --exclude='*.img' ./ <user>@<host>:/etc/nixos
```

Then connect to host and switch to the new configuration:

```bash
# Existing host
cd /etc/nixos
<tmux>
nh os switch . <--ask>
```


## Building an aarch64 SD bootstrap image

There are multiple ways to build the aarch64 SD bootstrap image below.

Result image artifact will be available in `./result/sd-image/`.
You can decompress it via `unzstd -o nixos-bootstrap-sd-aarch64.img result/sd-image/<img-name>.img.zst` 

### 1. Build on native aarch64 linux host (fast)

If you have a fast native aarch64 nix build host available, you can just build the image directly on it without needing to set up any emulation or cross-compilation.

```bash
nix build .#images.bootstrap-sd-aarch64
```

### 2. Using binary emulation on x64 linux host (medium)

- Positive: While binary emulation is slower than cross-compilation, here we can use the nix cache which has precompiled binaries for aarch64
- Negative: You need to set up binary emulation on your host system

On NixOS enable the binfmt wrapper for aarch64 in your configuration.nix:

```nix
boot.binfmt.emulatedSystems = [ "aarch64-linux" ];
```

Reboot the system, then build:

```bash
nix build .#images.bootstrap-sd-aarch64
```

### 3. Cross-compilation on x64 linux host (slow)

- Positive: Using this you can cross-compile from x64 without needing to have binary emulation set up
- Negative: But you will need to compile EVERYTHING from scratch for the target platform which is very slow

```bash
nix build .#images.bootstrap-sd-aarch64-from-x64
```


## Secrets

Secrets are stored in private repo submodule `nix-secrets` placed in the `secrets` directory.
You may remove it or replace it with your own secrets repo if you want to use this setup for yourself.

### Setting up yubikey age-identities in WSL
1. Install `agenix-pugin-yubikey` in Windows via `cargo install age-plugin-yubikey`
2. In WSL: `mkdir -p ~/.config/age`
3. Connect primary yubikey
4. In WSL: `age-plugin-yubikey.exe --identity --slot 1 > ~/.config/age/yubikey-primary.txt`
5. Disconnect primary yubikey, connect backup yubikey
6. In WSL: `age-plugin-yubikey.exe --identity --slot 1 > ~/.config/age/yubikey-backup.txt`

### Editing secrets
```bash
nix develop
agenix edit secrets/master/...
```

### Rekeying secrets
```bash
nix develop
agenix rekey
```
After rekeying don't forget to add rekeyed keys to the (submodule) repo.
