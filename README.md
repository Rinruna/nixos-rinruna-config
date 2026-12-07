# nixos-rinruna-config

My NixOS config for an AMD machine w/ intergrated GPU(`nixos-rinruna`, user `rinneko`):
Umbriel + Noctalia + Noctalia Greeter desktop, CachyOS kernel, Secure Boot via
Lanzaboote.

## Highlights

- **Umbriel + Noctalia + Noctalia Greeter** — Wayland compositor, desktop shell,
  and login greeter. `desktop.nix` enables `programs.umbriel`,
  `programs.noctalia`, and `services.displayManager.noctalia-greeter`, with
  Num Lock and passwordless appearance sync for `rinneko`. The
  `.config/umbriel` and `.config/noctalia` dotfiles are heavily based on
  [ech678/Nyxuri](https://github.com/ech678/Nyxuri).
- **CachyOS kernel** — prebuilt `linuxPackages-cachyos-latest-lto-zen4` from
  [xddxdd/nix-cachyos-kernel](https://github.com/xddxdd/nix-cachyos-kernel)
  (`release` branch, kept cached).
- **Secure Boot** — [Lanzaboote](https://github.com/nix-community/lanzaboote)
  with keys managed by `sbctl`.
- **honk** — transparent proxy engine (dae successor) with the embedded doona
  web UI at `http://localhost:9527/`; runtime config lives in `~/.config/honk`.

## Layout

| Path | Purpose |
| --- | --- |
| `configuration.nix` | Main system configuration, packages, services, users |
| `desktop.nix` | Portals, Umbriel, Noctalia, Noctalia Greeter  |
| `steam.nix` | Steam, Jovian Decky Loader, gamescope, protonplus |
| `fcitx5.nix` | Fcitx5 input method and Rime Ice |
| `fonts.nix` | Fonts |
| `gamecontroller.nix` | Gamepad keepawake user service and udev rules |
| `yubikey.nix` | YubiKey PIV/OpenPGP, udev rules, and GPG agent |
| `boot.nix` | Kernel, Plymouth, Lanzaboote |
| `honk.nix` | honk transparent proxy |
| `home.nix` | file links |

`fileSystems.nix`, `firewall.nix`, and `.config/honk/` are intentionally
gitignored.


## Secure Boot with Lanzaboote

`boot.nix` already enables Lanzaboote, disables systemd-boot, and installs
`sbctl`. Do the following once, on a machine that already boots NixOS in UEFI
mode with systemd-boot.

> Keep a recovery USB or be ready to clear the keys in firmware. Secure Boot can
> leave an unbootable system if something goes wrong.

1. **Create your keys** (stored in `/var/lib/sbctl`):

   ```bash
   sudo sbctl create-keys
   ```

2. **Rebuild** so Lanzaboote signs the boot chain and builds the UKIs:

   ```bash
   sudo nixos-rebuild switch --flake /etc/nixos#nixos
   ```

3. **Verify** the signatures:

   ```bash
   sudo sbctl verify
   ```

   `BOOTX64.EFI`, `systemd-bootx64.efi` and the `nixos-generation-*.efi` UKIs
   should be signed. Raw kernel files are expected to be unsigned.

4. **Enter firmware Setup Mode** and enroll your keys.

   - **ThinkPad**: BIOS → Security → Secure Boot → *Reset to Setup Mode*.
     Do **not** pick *Clear All Secure Boot Keys* (it drops `dbx`).
   - **Framework**: Administer Secure Boot → delete entries under PK/KEK/DB.
   - **ASUS / others**: erase the existing Platform Key, or set OS Type to
     *Windows UEFI Mode* if your board needs it.

   Save and exit.

5. **Enroll the keys** after booting back into NixOS:

   ```bash
   sudo sbctl enroll-keys --microsoft
   ```

   Add `--firmware-builtin` on Framework (and some other laptops) to keep the
   vendor keys needed for firmware updates.

6. **Reboot** and confirm:

   ```bash
   bootctl status
   ```

   It should report `Secure Boot: enabled (user)`.
