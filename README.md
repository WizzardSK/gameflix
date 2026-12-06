# Gameflix

![obrázok](https://github.com/user-attachments/assets/c90a7c26-1828-481c-a236-f56d0b19f936)

**Demo: https://wizzardsk.github.io/**

Play retro games directly from public online sources.

The library covers **200+ systems** with **1000+ ROM collections** from sources Internet Archive. Thumbnails are fetched from GitHub repositories.

I made this project for my own personal needs, to have the same setup on all my machines.

## Dependencies

| Tool | Purpose | Required |
|------|---------|----------|
| [mount-zip](https://github.com/niclas-ahden/mount-zip) | Mounts zipped disc images (PSP, PS2, PC Engine CD, etc.) instead of unpacking them | Optional (without it fuse-archive, downloaded by the launcher, mounts the zip; without FUSE it is unpacked with unzip) |
| [fuse-archive](https://github.com/fdegros/mount-archive) | Mounts non-solid `.rar` / `.7z` archives (No-Intro DS) at once, unpacking only what the core reads. A solid archive (7-Zip's default, one compressed stream) cannot be read that way quickly, so the launcher unpacks it once with 7z into `~/.cache/gameflix/unpacked/` and keeps it (delete that folder to free the space) | No: when it is not installed, the launcher downloads a static build from [bin/](bin) (x86_64, aarch64; built by `.github/workflows/fuse-archive.yml`) |
| [ratarmount](https://github.com/mxmlnkn/ratarmount) | The same, used when fuse-archive cannot run (about half as fast) | Optional |
| 7z or bsdtar | Unpacking `.rar` / `.7z` when neither can mount them | Optional |
| curl / wget | Bootstrap fetch, ROM, core and firmware downloads | Yes |
| unzip / zip | Archive extraction at launch | Yes |
| [RetroArch](https://www.retroarch.com/) | Main emulation frontend | Yes |

## Quick start

On **Linux**, register the `play://` URL scheme handler in one step:

```bash
bash <(curl -Ls https://raw.githubusercontent.com/WizzardSK/gameflix/main/webflix.sh)
```

On **Windows**, see [Windows setup](#windows) for the PowerShell installer.

Open <https://wizzardsk.github.io/> in your browser and click a game thumbnail to launch it. ROMs download per-game on click; no local install of the web interface is needed. If a click starts nothing because the launcher is not installed, the page shows these install steps (`launcher-help.js`).

## How it works

`webflix.sh` registers the `play://` URL scheme handler with the OS. Clicking a thumbnail on <https://wizzardsk.github.io/> then triggers:

1. Browser hands `play://<platform>/<source>/<rom>` to the OS
2. OS launches `~/retroarch.sh` (3-line bootstrap)
3. Bootstrap fetches the full launcher from <https://wizzardsk.github.io/retroarch.sh>
4. Launcher downloads the ROM into `~/share/roms/` with curl, using the Internet Archive S3 keys from `rclone.conf` for restricted items (NoIntro / MAME-SL / TOSEC)
5. Launcher fetches the core if it is not installed, and then any firmware that core needs and the system directory does not have (see [Firmware](#firmware))
6. ROM launches via the matching RetroArch core or standalone emulator

### Firmware

A core that needs a BIOS lists the exact files in its `.info`, and a missing one is not an error message — it is a black screen, or a core that exits without drawing anything. The Linux launcher reads that list and fetches what is missing into RetroArch's system directory, from three sources in order:

1. **libretro's own system zips** (`buildbot.libretro.com/assets/system`) — support files the project distributes itself, such as Dolphin's `codehandler.bin`, PPSSPP's atlas or ScummVM's engine data. One zip usually settles every file a core is missing.
2. **A RetroArch BIOS pack on the Internet Archive** — laid out as a system folder, so a name from the `.info` is a path in the pack. Covers PS1, Mega CD, Game Boy/GBA boot ROMs, Lynx, PC Engine CD, Atari ST, blueMSX machines and more.
3. **MAME sets** — for firmware entries that are `.zip` files (flycast's Naomi and Atomiswave boards, SAME CDi's `cdimono1.zip`), and for BIOS files MAME keeps under another name, matched by CRC: the 3DO, ColecoVision, Odyssey 2 / Videopac+, Channel F, Famicom Disk System, Kickstart 1.3, the DS BIOS and firmware, BK monitors, Atari 7800, Dreamcast boot ROM.

For `mame_libretro`, the launcher also fetches into `~/share/bios` every ROM set a machine needs: its own, its parent's, its BIOS and the ROM devices of its default configuration and of the cards the list plugs in (a keyboard, a disk controller), as listed in [mame_deps.tsv](mame_deps.tsv). That file is written by [gen_mame_deps.py](scripts/gen_mame_deps.py) from the `-listxml` of the core's MAME version. The sets come from a recent non-merged set first and from the merged set as a fallback; the merged set is older than the core, and machines whose ROMs changed since would not start from it. Software named in a list's core arguments (Family BASIC, a BASIC cartridge, a FreeDOS disk) and every software-list XML of the machine are fetched too.

The listings are cached under `~/.cache/gameflix` for a month, and nothing is fetched at all when the files are already there. Anything no source has — the Amiga 3.x and CD32 Kickstarts, Satellaview's `BS-X.bin`, the Palm ROMs, BK's BASIC and FOCAL — is named on stderr with the path to drop it in, rather than passed over in silence.

Windows (`retroarch.ps1`) fetches the MAME sets, software and lists the same way, but not the firmware of other cores yet.

### Windows

Windows uses [retroarch.ps1](retroarch.ps1) (launcher) and [webflix.ps1](webflix.ps1) (installer) — PowerShell counterparts of the Bash pair. Setup is per-user and needs **no administrator rights**.

#### 1. Install an emulator

- [RetroArch](https://www.retroarch.com/) — required. After installing, open **Online Updater → Core Downloader** and grab the cores for the systems you want to play (e.g. `Nestopia` for NES, `Snes9x` for SNES). The launcher finds `retroarch.exe` automatically if it's on your `PATH` or in a common location (portable `C:\RetroArch-Win64`, Program Files, Steam, `%LOCALAPPDATA%\Programs\RetroArch`).

#### 2. Register the `play://` handler

Open **PowerShell** (Start → type "PowerShell" → Enter) and run:

```powershell
irm https://raw.githubusercontent.com/WizzardSK/gameflix/main/webflix.ps1 | iex
```

Prefer a double-click? Download [mount.bat](mount.bat) and run it — same result, no terminal.

This writes `rclone.conf` to `%APPDATA%\rclone\`, installs a small bootstrap, and registers `play://` under `HKCU`. (No execution-policy change is needed — the one-liner runs the script as text.)

#### 3. Play

Open <https://wizzardsk.github.io/> and click a game. The ROM downloads into `%USERPROFILE%\share\roms\` and launches in the matching core. Single-file ROMs (NES, SNES, GB, …) load straight from the `.zip` — nothing extra needed.

#### 4. CD images (PSP, PS2, Dreamcast, …)

Multi-file disc images (`.cue`/`.bin`, `.gdi`) need the whole archive visible. The launcher tries, in order:

1. [Pismo File Mount](https://pismotec.com/pfm/) (`pfm.exe`) — **recommended**: tiny, free, no Python; mounts zip/iso in place as a folder, no extraction
2. [7-Zip](https://www.7-zip.org/) (`7z.exe`) — extracts the whole archive to `%TEMP%\gameflix-iso\` (cached for reuse); uses disk space. When 7-Zip is not installed, the launcher downloads `7z.exe` and `7z.dll` (7-Zip 26.06, reads `.7z`, `.rar` and zip) from [bin/windows-x64](bin/windows-x64) into `%LOCALAPPDATA%\gameflix\bin`
3. [ratarmount](https://github.com/mxmlnkn/ratarmount) + [WinFsp](https://winfsp.dev/) — optional, mainly a Linux tool; kept for parity

Install **one** of these only if you play CD-based systems. For cartridge consoles you can skip this step.

#### Troubleshooting

The launcher runs in a hidden window, so on failure it shows a **pop-up dialog** with the cause and writes a full transcript to `%LOCALAPPDATA%\gameflix\launch.log`. Common fixes:

- *"retroarch.exe not found"* → add it to `PATH`, or set `GAMEFLIX_RETROARCH` to its full path. The launcher also re-reads `PATH` from the registry (a `PATH` edit only reaches already-running programs after the next logon) and looks for `RetroArch\` / `RetroArch-Win64\` on every drive, not just `C:`
- A MAME game shows only a **black screen** → check `launch.log`. MAME systems need their own ROM set in `%USERPROFILE%\share\bios` (e.g. `aes.zip` for Neo Geo AES), which the log warns about; the software-list XML the core needs is downloaded automatically into `<RetroArch>\system\mame\hash`
- *"Core '…' not found"* → install that core via RetroArch's Online Updater, or set `GAMEFLIX_CORES` to your cores folder
- Other paths/executables are overridable via environment variables read at the top of `retroarch.ps1`: `GAMEFLIX_ROMS`, `GAMEFLIX_BIOS`, `GAMEFLIX_CORES`, `GAMEFLIX_RETROARCH`, `GAMEFLIX_MOUNT`

The launcher reads its platform→core mapping from `launch.tsv` (generated by `generate.sh` from `platforms.csv`, served alongside the web interface).

### Internet Archive keys

`webflix.sh` writes [rclone.conf](rclone.conf) to `~/.config/rclone/` (`webflix.ps1` to `%APPDATA%\rclone\`). The launchers do not run rclone; they only read the `[archive]` section's S3 keys from it to download restricted items. rclone itself is used only by `generate.sh` and `gamelist.sh`, which mount the archive.org items to list them.

### Generating the web interface

[generate.sh](generate.sh) is the developer script that builds the interface served at <https://wizzardsk.github.io/>. It:

- Reads platform definitions from [platforms.csv](platforms.csv) and system names from [systems.csv](systems.csv)
- Generates HTML pages for each platform with game thumbnails
- Builds the full `retroarch.sh` launcher with correct core mappings for each system
- Generates `gamelist.xml` files for EmulationStation compatibility
- Filters out unwanted ROM versions (BIOS, prototypes, demos, betas, alternate versions) by default

Generation takes around 30 minutes on slower machines (e.g. ARM Chromebook). End users don't run this — the pre-built version is hosted on GitHub Pages and the bootstrap fetches it on every launch.

## Web interface features

- **Search** — text filter with instant results
- **Thumbnail types** — switch between Snaps, Titles, Boxarts, and Logos
- **Thumbnail sizes** — 80px / 120px / 160px / 240px / 320px
- **ROM filtering** — hide/show Prototypes, Betas, Demos, Alternate versions, Pirated, Aftermarket, and more
- **Platform backgrounds** — each system page has a themed background
- **Lazy loading** — thumbnails load on demand with fade-in effect

## Fantasy consoles

Gameflix includes special support for fantasy console platforms. Most of these games are played directly in the browser via their official web players; TIC-80 is the exception, because tic80.com sends `X-Frame-Options: SAMEORIGIN` and so cannot load inside the gameflix frameset — its carts are fetched from tic80.com and run in `tic80_libretro` through the normal `play://` launcher instead.

| Platform | Source | Player |
|----------|--------|--------|
| [TIC-80](https://tic80.com) | TIC-80 API | `tic80_libretro` (cart from tic80.com/cart) |
| [PICO-8](https://www.lexaloffle.com/pico-8.php) | Lexaloffle BBS | lexaloffle.com |
| [Voxatron](https://www.lexaloffle.com/voxatron.php) | Lexaloffle BBS | lexaloffle.com |
| [WASM-4](https://wasm4.org) | wasm4.org | wasm4.org/play |
| [LowresNX](https://lowresnx.inutilis.com) | LowresNX community | lowresnx.inutilis.com |

Game data for fantasy consoles is scraped by scripts in the [fantasy/](fantasy/) directory, run by `gamelist.sh` each time the site is built.

## Batocera Linux

For [Batocera](https://batocera.org/), copy [custom.sh](batocera/share/system/custom.sh) to your system folder (`/userdata/system/`) in the shared drive. It runs automatically at boot and:

1. Waits for network connectivity
2. Downloads and installs required tools (httpdirfs, fuse-zip, mount-zip, ratarmount)
3. Mounts the Myrient ROM library and bind-mounts platform folders to `/userdata/roms/`
4. Downloads pre-built gamelists and fantasy console archives
5. Updates EmulationStation configuration and reloads it

Thumbnails are downloaded on-demand when a game is selected in EmulationStation (handled by [game.sh](batocera/game.sh)).

AMD64 version also supports zipped libraries for fantasy platforms.

## Recalbox (unmaintained)

For Recalbox, copy [custom.sh](recalbox/share/system/custom.sh) to your system folder in the shared drive. It runs automatically at boot. Supports armv7l, aarch64, x86_64, and i386 architectures.

Recalbox version is no longer maintained as I no longer use it.

## Project structure

```
gameflix/
├── generate.sh          # Main web interface generator (developer-only)
├── webflix.sh            # Installs play:// scheme handler bootstrap
├── mount.sh             # Remote one-liner wrapper for webflix.sh
├── gamelist.sh           # GitHub Actions CI/CD script
├── retroarch.sh          # ROM launcher prefix (start of assembled script)
├── retroarch.end         # ROM launcher execution logic (end of assembled script)
├── retroarch.ps1         # Windows ROM launcher (reads launch.tsv)
├── webflix.ps1           # Windows play:// handler installer
├── mount.bat             # Double-click Windows installer (wraps webflix.ps1)
├── launch.tsv            # Generated platform→core/ext/src table (Windows launcher)
├── platforms.csv         # Master database of ROM collections (760+ entries)
├── systems.csv           # System short names → display names (145 entries)
├── rclone.conf           # Internet Archive S3 keys (launchers) and rclone remotes (generate.sh)
├── platform.js           # Platform page generator (JS)
├── script.js             # Filtering and UI logic
├── script2.js            # Lazy loading for thumbnails
├── style.css             # Dark theme styling
├── fantasy/              # Fantasy console scrapers and data
│   ├── pico8.sh          # PICO-8 scraper
│   ├── voxatron.sh       # Voxatron scraper
│   ├── wasm4.sh          # WASM-4 scraper
│   └── lowresnx.sh       # LowresNX scraper
├── batocera/             # Batocera-specific files
│   ├── custom.sh         # Boot script
│   ├── game.sh           # On-demand thumbnail downloader
│   ├── messSystems.csv   # MAME MESS system configs
│   └── ...               # Pre-compiled binaries and ES configs
└── recalbox/             # Recalbox-specific files (unmaintained)
    ├── custom.sh         # Boot script
    └── ...               # Binaries and configs
```

## Resources

- ARM64 libretro cores: https://github.com/christianhaitian/retroarch-cores
- BIOS files: https://github.com/PIBSAS
