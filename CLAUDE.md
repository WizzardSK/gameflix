# gameflix – notes for Claude

## Conventions

- Commits: author `WizzardSK <42868978+WizzardSK@users.noreply.github.com>`,
  no `Co-Authored-By` / `Claude-Session` trailers, no Claude signature anywhere.
- Comments in the scripts (`retroarch.end`, `retroarch.ps1`, `generate.sh`, `menu.sh`) are one line each (27.12.2026, the user's wish: shorter scripts); the details belong in this file.
- Push straight to `main` here. The site is `WizzardSK/wizzardsk.github.io`
  (`main`). Its "Gamelists updater" workflow (Sundays, or run by hand with
  `gh workflow run update.yml -R WizzardSK/wizzardsk.github.io`) clones this
  repo, runs `gamelist.sh` and commits the result there, with `gamelist.zip`
  for Batocera. Run it after a change here to deploy it.
- `gh workflow run update.yml -R WizzardSK/wizzardsk.github.io -f main_only=true`
  rebuilds only `main.html`, `systems.html` and `index.html` (`menu.sh`, with
  the deployed menu's game counts), in seconds. `menu.sh` copies the markup of
  `generate.sh`: change both together.
- `gh workflow run update.yml -R WizzardSK/wizzardsk.github.io -f platform=<key>`
  (23.12.2026) rebuilds one platform of `platforms.csv`: `generate.sh` with
  `ONLY=<key>` mounts and lists only its sources, `scripts/deploy_platform.py`
  copies its page and swaps its lines in the deployed `retroarch.sh`,
  `urls.sh` and `launch.tsv`, `menu.sh` rebuilds the front page with its new count, and
  its folder in `gamelist.zip` is replaced. A new platform works the same way
  (23.12.2026): its lines go in after those of the platform before it in
  `systems.csv`, its menu line is added, and `mame_deps.tsv` is copied along.
  Changes to `retroarch.end`, `platform.js` and the other shared files still
  need a full run.

## Site-wide search

- The menu's second box ("Search all systems...", `generate.sh` and `menu.sh`) opens `search.html#<text>` in the main frame (script.js). It loads `search.tsv` once (~5 MB, ~1.7 MB gzipped): the header line lists the systems (`page|Name`), then `systemindex<TAB>title`, a title being the name without its `(...)`/`[...]` tags, once per system. Every word must occur in the title (case and accents ignored); up to 100 titles per system, the system's name opens its page filtered by the whole query. A title opens `<page>.html?q=<title>`, which fills the page's filter (script.js). The results page has no box of its own, the menu's is the only one (1.1.2027, the user's wish); Esc there or in the menu's box goes back to main.html and empties both menu boxes.
- `scripts/search_index.py <site>` writes it from the deployed pages (the names as the page shows them, per generate*Links type); the site's `update.sh` runs it at every deploy, one-platform and main-only runs too (1.1.2027).

## How a click on the site starts a game

- A page link is `play:///<platform>/<list>/<rom>`. `webflix.sh` / `webflix.ps1`
  register the handler, and the handler fetches the launcher from the site
  (`https://wizzardsk.github.io/retroarch.sh`, `retroarch.ps1`).
- `generate.sh` builds the deployed `retroarch.sh` from three parts:
  - `retroarch.sh` from this repo (the header),
  - a `case` table generated from `platforms.csv`
    (`*"/platform/list/"*) core=...; ext=...; src=...;;`),
  - `retroarch.end` (all the logic).
- It also writes `launch.tsv` (read by the Windows launcher).
- Deploying without running all of `generate.sh`, which mounts archives:
  - Rebuild the deployed `retroarch.sh`: its tail is the previous
    `retroarch.end`. Swap it for the new one and check with `bash -n`.
  - After changing cores in `platforms.csv`, apply the same change to the core
    column of the deployed `retroarch.sh` and `launch.tsv`.
  - Copy `retroarch.ps1` to the site (`mame_deps.tsv` is made by `generate.sh`, 31.12.2026).
- `generate.sh` escapes `$` in list names inside the case patterns. Before that
  fix, `Demo [$B]` never matched.

## MAME (mame_libretro) – what the core needs

- Core 0.289 from the buildbot.
- Pass `-rompath "<rom dir>;~/share/bios;<system>/mame/bios;<system>/mame/roms"`.
  The core ignores `-rp`, so the BIOS was never found.
- The core's cmd parser knows only double quotes.
  - The launcher re-quotes the table's shell-style arguments.
  - A `"` is written as `\x22`: MAME posts `autoboot_command` through a Lua
    string, so Lua escapes apply.
  - Single quotes were being typed as text.
- The core prepends the content folder to any argument that follows a switch
  and contains a `.` without a `:`. So autoboot commands must not contain a
  dot: `*TAPE\nCHAIN""\n`, not `*T.\nCH.""`.
- TOSEC, No-Intro and Redump images: pass the full quoted path. MAME cannot
  load an image from inside a zip, so the zip is mounted into ~/iso like the
  CD systems' (gameflix_open_archive / Mount-Archive; unpacked into the mount
  folder only without a mount tool), never unpacked beside it (6.12.2026).
  `-gameflix_pad`'s .img goes beside the downloaded zip, as the mount is
  read-only. A MAME set or softlist entry goes by its short name.
- System ROMs:
  - `mame_deps.tsv` lists per driver its own zip, the parent's, the BIOS chain,
    the ROM devices of the default config and those of plugged slot cards.
    Column 3 lists the driver's software lists.
  - `generate.sh` makes it at every run (31.12.2026, no file in the repo: the user's wish) with `scripts/gen_mame_deps.py <listxml> <launcher>`, ~30 s. The input is `mame${mame_ver}lx.zip` from the GitHub releases of mamedev/mame (`device_ref`, `slotoption devname`, device `romof`); a one-platform run adds the deployed launcher's drivers. A failed fetch leaves the site's copy.
  - When the core's MAME version changes, change `mame_ver` in `generate.sh`.
- ROM sources:
  - First choice is the recent non-merged set
    `mame-roms-non-merged-latest_202609`. Its members can be fetched singly and
    need no auth.
  - Fallback is `mame-merged`, which is MAME 0.268, older than the core.
  - `~/share/bios/.gameflix-recent` records the sets that came from the recent
    set, so old merged zips are fetched once more.
- Software lists: the XML always comes from libretro/mame master, for every
  list of the driver. Never use a system MAME's `hash/`, which is another
  version.
- CHD softlists (`mame-software-list-chds-2/<list>/<entry>/`):
  - The entry is a folder, so the launcher mirrors its `.chd` files.
  - If the CHD name differs from the list XML, the launcher links it under the
    expected name.
- Software named in core arguments is fetched into `~/share/bios/<list>/`.
  Examples: `famicom famibs30`, `m5_cart:basici`, `to7 -cart basic`,
  `pce -cart scdsys`.

## MAME start scripts (`lua/`)

- Many machines only start a game after keys are typed, a tape is played and
  RUN typed once it has run out. A fixed `-autoboot_command` types too early
  or too late; the snap capture (capall) worked out recipes per platform, and
  they are carried over here (the rule: every recipe found there goes here).
- `platforms.csv` takes two pseudo switches, which the launchers (bash and
  PowerShell) turn into `-autoboot_script` with a file written beside the
  `.cmd`; MAME never sees them:
  - `-gameflix_lua NAME`: `lua/NAME.lua` as it is.
  - `-gameflix_tape 'PRE|POST|T|WAIT|GAP|BOOT'`: `lua/tape.lua` filled in.
    Type PRE at T emulated seconds, play the tape, type POST two seconds after
    it has run out (or after WAIT s with no tape: a disk loaded by a typed
    command). GAP types one character every GAP s (keyboards that drop keys);
    BOOT is typed at 2 s. PRE/POST use Lua escapes (`\n`, `\r`), a plain `"`;
    no `|` or `;`.
  - Two more spec fields, `...|MODE|PREFIX`: MODE (`+`-separated, no comma:
    the table's commas are field separators) lets the game change PRE/POST
    inside `tape.lua`: `usage` (the software list's usage note for the item,
    parsed as capall does), `cpc` / `dragon` / `coco` (the disk directory's
    program), `ml` (CoCo/Dragon/MC-10 machine-code tape: CLOADM/EXEC).
    PREFIX is typed before PRE (MSX boot prompts, FM-7, PHC-25 "1").
  - Every script gets `@GAME@` (the image: the plain file, or a
    software-list entry's first file unzipped beside the `.cmd`), `@HASH@`
    (the list XML) and `@ITEM@`. Scripts that read the image: `pc80run`
    (D88 directory), `adamrun`, `arcrun` (key-field typer + directory),
    `apple1` (load range from the usage note / TOSEC name), and the
    memory loaders `trsbas`, `cgrun`, `rksrun`, `mzrun`.
  - `-gameflix_nomedia`: the ROM is not put on the command line (the memory
    loaders; MAME would refuse a `.bas` on a device).
  - Not carried over: pc98dos (needs a written MS-DOS boot disk), bkrun
    (needs the tape decoded by bkwav2bin.py), Apple I programs that need
    Integer BASIC and MZ-700 BASIC programs (no BASIC files to load).
  - Tested 22.11.2026 in MAME 0.264 standalone on the VCS (scripts filled by
    the launcher's own function), two entries each: CPC, Dragon, CoCo, ADAM,
    Apple I, Colour Genie, PC-8001, PET, MSX, Jupiter Ace, Specialist, TRS-80
    start; Archimedes types its command (start not seen in 100 s); Super-80
    and MZ-700 machine code stayed on a blank screen (same commands as
    capall).
  - `-gameflix_rk be|le[:T]`: `lua/rk.lua` for a Radio-86RK family tape
    (Radio-86RK, Mikrosha: big-endian; Specialist, Partner: little-endian).
    The launcher reads the start address from the first two bytes of the
    zip's first file, I loads the tape, G<addr> runs it when it ran out.
    Tested 22.11.2026: Radio-86RK Xonix.
- `generate.sh` copies `lua/` to the site; the launchers fetch
  `https://wizzardsk.github.io/lua/NAME.lua` into the cache (refetched after
  7 days).
- The script argument goes after the ROM: the table's last switch (`-cass`)
  takes the next word. The core prefixes the content folder to the name
  ("Parse path failed" in its log is harmless).
- Tested 22.11.2026 through the launcher: Galaksija, PMD 85, BBC tape, Oric,
  TRS-80 tape (needs eight Returns before CLOAD: the prompts and BASIC's start
  eat keys). C128 takes no screenshot even without a script (not checked
  further).

## Firmware (Linux launcher)

- Sources, in order:
  1. buildbot system zips,
  2. the IA BIOS pack,
  3. MAME sets.
- `firmware.tsv` lists every BIOS, firmware and runtime that is not in a core's .info: StudyBox, V.Flash, N-Gage, Symbian, all portux platforms (firmware, EABI runtime, GP2X Python/JamVM/Fenix). Columns and syntax are in its header. Both launchers read it from the site, refreshed weekly: `gameflix_firmware <id>` (retroarch.end) and `Install-Firmware <id>` (retroarch.ps1). A new platform's firmware is a row there, not a function (30.12.2026). archive.org's login is used only when a download fails without it; with it the Symbian 7z member stalled.
- The `mame` rows of `firmware.tsv` (read by `gameflix_mame_firmware`; `mame_firmware.tsv` until 31.12.2026) map a file name to a MAME set and member, matched
  by CRC (libretro `System.dat` against the 0.289 listxml). It covers:
  - 3DO, ColecoVision (`coleco`), Odyssey 2 / Videopac+, Channel F,
  - FDS (`fc_disksys`), Kickstart 1.3 (`a500`), NDS (melonDS only),
  - BK monitors, 7800, `dc_boot`.
- No known source: Amiga 3.x/CD32 Kickstarts, BS-X (Satellaview/Sufami), Palm
  ROMs, BK BASIC10/FOCAL10, FreeDOS HDD CHDs.
- MAME system ROMs come from `mame-roms-non-merged` (MAME 0.289: base folder 0.281 plus update folders). The launchers (gameflix_mame_sys_url / Get-MameSysUrl) ask archive.org for the set in every update folder at once (HEAD, 1.5-3 s each, in parallel) and take the newest that has it, else the base; the folder names are `mame_sys_upd` / `$MameSysUpd`, to extend when the core's MAME changes (0.286 has no folder of its own: `0.285 to v0.287`). Since 31.12.2026 (the user's wish), before it `mame_latest.tsv` from `scripts/gen_mame_latest.py`; tested on apple2gs, macqd605, neogeo (0.289 folder) and pippin (base) with the same results as the file. The older "latest" set `mame-roms-non-merged-latest_202609` had apple2gs with megaii.chr where 0.289 wants `344s0047.bin`. Sets fetched before are listed in `.gameflix-recent`, from 0.289 in `.gameflix-0289`, so each is fetched once more (6.12.2026).
- ROMs newer than every set: lisa, smc777, pc9801.

## Other launcher behaviour

- With `ext`, the image is picked by type: the list's own extension first,
  then cue/gdi/m3u/ccd/chd/cdi/iso/bin/img, then the largest file.
  NonRedump lists mix types.
- A single-file `.7z` is passed on as that file. A multi-file one (Wii U NUS)
  is passed as its folder.
- A file that is not an archive is passed as it is (3DS `.cci`).
- J2ME runs on `squirreljme_libretro`, as the user decided.
  - freej2me has no Linux buildbot build.
  - SquirrelJME's libretro boot is still a `sjme_todo` stub (nanocoat
    `boot.c`), so it runs nothing yet.

## Atari VCS - `atarivcs`

- Source: the store archive `atari-vcs-complete-store-archive-2026`,
  `Atari-VCS-Software/games`. Each entry is a folder holding one package zip.
  The launcher mirrors it like a CHD softlist folder and mounts the zip
  read-only into `~/iso` (gameflix_open_archive: mount-zip, else fuse-archive
  `-o lazycache`, which gameflix downloads), so the zip stays. Only with no
  mount tool at all it unpacks to `<entry>/game` once and deletes the zip; an
  entry unpacked like that earlier runs from `game/`.
- `bundle.ini` decides what runs:
  - `Launcher=stella` / `prosystem`: that libretro core with `Exec`.
  - `dosbox`: `gameflix-dosbox.conf` beside the package, a copy of the
    package's conf whose relative `mount C C` lines point at the real folder
    (absolute path, case matched: the folder is `c`). From the read-only mount
    each such drive gets `mount -t overlay <drive> "<entry>/gameflix-overlay"`
    and the game runs in `dosbox_libretro` (DOSBox-X); from an unpacked
    `game/` in `dosbox_pure_libretro`.
  - `chrome` (AirConsole): `xdg-open` on the URL.
  - none: a Linux x86-64 program (Unity, SDL) or a shell script. It runs
    directly on x86-64 and through box64 elsewhere.
- box64 comes from Debian (sid arm64), with x86-64 libstdc++, libgcc_s, bash
  and libtinfo (trixie amd64), into `~/.cache/gameflix/box64`. A script runs
  under the x86 bash (`BOX64_BASH`).
- The game runs inside RetroArch's process tree (the atarivcs core), so on a musl host (postmarketOS) it uses the glibc of RetroArch's own environment: on the aarch64 Chromebook the glibc rootfs RetroArch runs in since 29.12.2026 (no flatpak; box64's native OpenAL needs `libopenal1` there). Tested 29.12.2026: Bloo Kid through box64, menu at 60 fps.
- Tested 31.10.2026 on the aarch64 Chromebook:
  - native: Bloo Kid (SDL2), A Path to the Princess (Unity, 3D), Alice
    Sisters (script);
  - emulator packages: Dogfight (DOSBox), Adventure (2600), Asteroids (7800).
- The Windows launcher refuses the platform.
- Entry names have no extension and use `_ ` for a colon. `generate.sh` writes
  them out with an explicit display name.

## Bandai Pippin - `pippin`

- Redump and NonRedump (zips with cue/bin): `livadix_libretro` (WizzardSK/livadix-libretro, release `libretro-latest`, Linux x86_64/aarch64 + Windows), fetched like GSplus. The launchers (gameflix_pippin_rom / Install-PippinRom) put MAME's four Kinka 1.0 chip dumps and the development ROM into `system/livadix`; the core takes no other ROM version. Tested 22.12.2026 on the aarch64 Chromebook through the deployed bash launcher and RetroArch: Tamagotchi CD-ROM (core, ROMs and disc fetched, the program starts after about two minutes). PowerShell is untested (no pwsh here).
- MAME's CHD list runs in the same core since 22.12.2026 (it reads CHD): the entry is a folder, and the launchers hand over the `.chd` in it. Save states work too.
- MAME is not used: 0.289, the libretro core's version, starts no game: its driver (MACHINE_NOT_WORKING) has a CD drive that is on no SCSI bus, and no controller. MAME master after 0.289 has the drive on the MESH SCSI bus and the AppleJack pad, and no longer marks the machine as not working; the games should start once libretro/mame is synced to it (22.12.2026, read from the sources, not run).
- Sets: `pippin`, `cuda` (in `mame_deps.tsv`, which `generate.sh` makes). The default BIOS is the retail Kinka 1.3, which starts Apple-signed discs only; `-bios vgm` is the development ROM.
- Art: Commons "Pippin-Atmark-Console-Set.png" (Evan-Amos, public domain), the background on a dark red gradient. Logo: Commons "PIPPIN.svg" (public domain).
- Snaps: WizzardSK/Bandai_-_Pippin (22.12.2026), our own, taken with the Livadix core (100 s per disc, a few clicks); the CHD list's entries have copies under their short names. None for: Gundam 0079 and L-Zone (stop at the flash storage prompt), Internet Kit Ver. 2.0 (out of memory), TV Works Ver. 2.1 / WebViewer / Atmark Town 1.0 (blank screen), Key Assign Software (a floppy), Racing Days (no such disc in the Redump lists).

## Apple Macintosh CDs - `macintosh`, list Redump CD

- Source: `apple-macintosh-redump-2` (Redump dat of 13.11.2026, 1347 discs, zips with cue/bin), since 23.12.2026; before it `REDUMP_Apple_-_Macintosh` (1236 discs): 1230 of them are in the new item under the same names with the same images (only the zips differ), 6 were renamed by Redump (Batman - Arkham Asylum (France) is now the Europe release, MDK (Europe) -> MDK (USA, Europe), Sam & Max Hit the Road (USA) (Alt) -> (USA, Japan), and two spelling fixes).
- One list since 23.12.2026 (the user's decision; before it the same discs were in three lists, one per machine): `livadix_libretro macintosh_auto`, Livadix's Macintosh (Automatic), which picks the machine per disc from its HFS volume: Mac OS Extended -> Power Macintosh G3 (if `78f57389.rom` and `macintosh-g3.img`/`.chd` are there, else the 6100), mostly PowerPC-only applications -> Power Macintosh 6100, 68k or fat ones -> Quadra 605; installers and utilities do not count, and a disc of only installers goes to the 6100 when it holds PowerPC-only software (QuickDraw 3D, Game Sprockets, shared libraries) or dates from 1997 on. The log line `Macintosh (Automatic):` names the pick and the counts. The user picks another machine through the core's Machine option, saved in the disc's own options file. Checked 23.12.2026 through the core in a ctypes harness on the VCS: Marathon (Japan), The Ultimate Doom, SimCity 2000 Special Edition -> Quadra 605; Bugdom (installers, QuickDraw 3D, GameSprockets) -> 6100.
- The launchers (gameflix_livadix_mac / Set-LivadixMac) put into `system/livadix` the Quadra 605 ROM `ff7439ee.rom` (MAME set `macqd605`), the 6100's `9feb69b3.rom` (`pmac6100`), the G3's `78f57389.rom` (archive.org `macroms`) and System 7.5.5 = MAME's `mac755.chd` as `macintosh.chd`, which the core unpacks into `macintosh.img` once (shared by the Quadra and the 6100). No ready Mac OS 9 disk exists to fetch for the G3: that is the user's `macintosh-g3.img`. A disc's options file (`config/Livadix/<disc>.opt`) is made from `Livadix.opt` with `livadix_machine = "macintosh_auto"`; one that names a machine already (the user's pick, or the three lists') is kept as it is.
- Before 22.12.2026 the list ran in `mame_libretro macqd605 -ramsize 32M -hard mac755 -cdrm` (MAME at about 70 % speed on the Chromebook, Livadix's Quadra at full speed). Not the Quadra 700: MAME 0.289 masks its RAM by size - 1, so 20M/36M stay black, with 8M System 7.5.5 did not find the CD, and it starts in black and white.
- Tested 22.12.2026 (the three lists): the desktop with the CD in RetroArch on the Chromebook through the bash launcher, Ultimate Doom's CD on the 6100 and the G3. PowerShell untested.

## Nokia N-Gage - `ngage`

- Core `eka2l1_libretro` (WizzardSK/eka2l1-libretro), not on the buildbot:
  both launchers fetch it from the fork's latest release
  (`eka2l1_libretro_linux-<arch>.so`, `_windows-x86_64.dll`, the `.info`)
  and look for a newer release once a day, as for FlashEm.
- Device: the N-Gage QD firmware laid out for EKA2L1 on archive.org
  (`n-gage-rom-eka-2-l-1-windows-x-86-64`, 83 MB zip, `N-GageROM/Data/{drives,roms}`
  and `N-GageROM/devices.yml`), copied into `system/eka2l1/` when there is no
  `devices.yml` yet.
- Source: No-Intro `NokiaN-Gage201808/ROMS.zip`, one zip per game card (the
  MMC's `system/apps/...`). The core takes the zip as it is: it copies the
  card onto drive E before the phone boots and launches the game. The
  original dumps run (Puyo Pop tested; the firmware item's readme saying
  only cracked ones do is out of date). Tested on the Chromebook: Snakes,
  Bomberman, Puyo Pop.
- Console image and background: Wikimedia Commons "Nokia-NGage-LL.png"
  (Evan-Amos, CC0), the background on a dark gradient. Logo: Commons
  "N-Gage console logo.svg" (public domain).

## Nokia Symbian^3 - `symbian`

- Source: `symbian-games` (353 `.sisx`, S60v3/v5/Symbian^3 packages). `generate.sh` leaves its "GPSP [BIOS].zip" and "The Adventures of Tintin [Cache].zip" out of the list.
- Core `eka2l1_libretro`, as the N-Gage. The phone is a Nokia C7-00 (Symbian^3): its firmware (`C7.rom` + `C7.RPKG`, 116 MB 7z in archive.org `images-1_202601`, member of `Symbian OS rom.zip`) goes in `system/eka2l1/firmware/C7-00` (gameflix_symbian_firmware / Install-SymbianFirmware; 7z, bsdtar or fuse-archive). The core (libretro 1afc5f9d4, 24.12.2026) installs every dump in `firmware/` and its folders once as a device of its own, beside the N-Gage (`installed.txt` there lists them), and Device Automatic picks the C7 for a package whose SISX names S60 5th edition or Symbian^3. The launcher fetches nothing once `installed.txt` lists `C7.rom`.
- Tested 23.12.2026 on the VCS with the core's Linux build: Angry Birds, Cut the Rope and Tetris HD reach their menus; Doodle God needs Nokia In-App Purchase (iapclientapi.dll), which the firmware lacks. The launchers' firmware fetch is untested.
- Art: Commons "Nokia N8 (front view).jpg" and "Nokia N8 (double-sided view).jpg" (public domain; Commons has no free picture of the C7), the background on a dark blue gradient. Logo: Commons "Symbian logo.svg" (public domain).

## VTech V.Flash - `vflash`

- Core `flashem_libretro` (WizzardSK/flashem-libretro), not on the buildbot:
  both launchers fetch it from the fork's latest release
  (`flashem_libretro_linux-<arch>.so`, `_windows-x86_64.dll`, and the
  `.info`), under the plain core name.
- Boot ROM: `system/flashem/70004.bin` (German) or `vflash_us.bin` (US). No
  BIOS pack has them; the launchers fetch the US NOR dump
  (`vtech-vflash-nor-dump`, `A29L160ATV@TSOP48.BIN`, md5 60b1ef08...) as
  `vflash_us.bin` when neither is there.
- Source: `v-flash-v-smile-pro-redump` (Redump, 51 discs, cue/bin; the core
  wants the cue: an .iso lacks the raw sector bytes the console checks).
- Console image: Wikimedia Commons "V.Flash Console FreeBG.png" (Jzh2074,
  CC BY 4.0), scaled to 424x283. Logo: text, as Hi-kara's.
- Background: Wikimedia Commons "V.Flash Console.jpg" (Hotaru3, CC BY-SA 4.0;
  console, pad and a disc), cropped to 16:9 and scaled to 1280x720.

## Common Source Code Project - `pasopia`, `pasopia7`, `familybasic`, `multi8`, `pc8201`, `mz80b`, `fp1100`

- Core `csp_libretro` (WizzardSK/csp-libretro), one core for Takeda's
  machines, fetched from the fork's latest release like FlashEm and EKA2L1.
  The table's core column names the machine: `csp_libretro pasopia`.
- The launchers (gameflix_csp_roms / gameflix_csp_setup, Install-CspRoms /
  Set-CspGame) hold one table: the machine's MAME set and the members that
  become CSP's ROM names, its Manufacturer and Machine, and what to type.
  They write the game's own core options file
  (`config/Common Source Code Project/<content name>.opt`) and, for a tape,
  `<content>.autotype` beside it, which the core types on the machine's
  keyboard (`@N` waits until frame N, `!play` presses the tape's Play,
  `!wait` waits until the tape has stopped, `!key N` presses a key - which
  the core's per-frame keyboard state overrides, so unused). Disks start by
  themselves.
- ROMs from the MAME non-merged set into `system/csp/<machine>/`: Pasopia
  tbasic.rom/5t_2716.ic79 -> TBASIC.ROM/FONT.ROM; Pasopia 7 basic/bios and
  the upper 2 KB of 2732.ic146 as FONT.ROM (the lower half is blank); Multi 8
  basic/font/kanji; PC-8201 `3256a41-3b1 n 82 basic.rom0` (that name) ->
  IPL.ROM; MZ-80B ipl/mzfont; FP-1100 basic/sub1-3. Family BASIC V3 from the
  No-Intro NES (Headered) set as BASIC_V3.NES.
- Recipes (TOSEC, tested 30.11.2026 through the launcher's own functions):
  - Pasopia: `0` to "How many files", `CLOAD`, `RUN` (typed while loading, it
    waits in the keyboard buffer). Derby, Golf, Caterpillar. The two
    compilations (26-minute tapes) end in ?TP Error / a black screen; the
    Inufuto "Tape 1 of 2" stops at its loader.
  - Pasopia 7: `0` (disk drives), `0`, `CLOAD`, wait, `RUN`; its DSKs boot.
  - Multi 8: `CLOAD"name"` with the name from the .cas header (after ten 0xd3
    bytes) typed in lower case - the core types for Caps Lock on, which is
    off, so lower case arrives as upper; wait, `RUN`. BASE runs; the Cross
    Chase .cas files are raw z88dk binaries, not tapes, and do not load.
  - PC-8201: Return (BASIC in the menu), `RUN"CAS:"`. The Pyun.
  - MZ-80B: nothing, the IPL loads the tape (Inufuto MZTs).
  - FP-1100: `RUN"CAS0:"` for the WAV; the D88s boot.
  - Family BASIC: the TOSEC tapes have the opposite polarity to the one the
    Famicom keyboard reads (?TP ERROR in CSP and MAME alike), so the core gets
    `<name>.csp.wav` with every 8-bit sample turned over. V3 (V2.1 starts with
    a name prompt); `LOAD`, Play, wait for the tape, `RUN`. Two-part games
    (`[prg]` + `[bg]`) only get the program.
- Left out: Epson PX-4/PX-8 (CSP has no ROM capsule slot; MAME's lists hold
  utilities, TOSEC mostly Cross Chase builds), Basic Master Jr (the typed
  letters never arrive, only Return; 2 games), NEC PC-2001 (no ROM in the
  MAME set).
- Snaps: the RetroArch window halved to the machine's 640x400, Family BASIC
  256x240, PC-8201 480x128.
- Console pictures: Commons "Pasopia with monitor.jpg" (Darklanlan, CC0; the
  keyboard unit cut out), "Pasopia 7.jpg" (Yagshi, CC0), "NEC PC-8201 001
  JPN.jpg" (ignis, CC BY-SA 3.0), "Sharp MZ-80B at Osaka Science Museum.jpg"
  (Darklanlan, CC BY 4.0), "Nintendo-Famicom-Family-Basic-Keyboard-wCart.jpg"
  (Evan-Amos, public domain). Commons, Openverse and archive.org have no free
  photo of the Multi 8 or the FP-1100, so (the user decided) copyrighted ones:
  Multi 8 from AKIBA PC Hotline's "retrohard" column (Impress, article
  1242024, retropc1.jpg; the wood around it cut away), FP-1100 from the Home
  Computer Museum (homecomputermuseum.nl, a PNG already cut out). Logos: Commons "PASOPIA
  logo.svg" (public domain), the others as text.

## Sega Lindbergh - `lindbergh`

- Core `linuxloader_libretro` (buildbot: Linux x86_64 and aarch64, Windows).
  On aarch64 the core runs the game through FEX-Emu, which the user installs.
- Source: `SegaLindbergh` ("Clean Game Data"), one zip per dump with
  `disk0/`, `disk1/` ... as on the cabinet. The core takes the dump as it is.
- The game writes beside its program. The bash launcher mounts the zip
  read-only (gameflix_open_archive) and lays fuse-overlayfs over it (the
  installed one, else the static v1.18 release build downloaded into
  `~/.cache/gameflix/bin`): writes go to `<zip without .zip>/gameflix-upper`
  (work dir `gameflix-work`), merged at `~/.cache/gameflix/lindbergh`, and the
  zip stays (6.12.2026, tested on a synthetic dump: program found, writes in
  the upper layer and kept over a second start). Without FUSE it unpacks the
  zip once into that folder and deletes it; a folder holding more than the
  two layer folders is such an unpack and runs as it is, without a download.
  The PowerShell launcher still unpacks once and deletes the zip.
- The content is the game's program: the largest 32-bit executable ELF,
  skipping `lib/`, `.so`, `.ko` and names with `test` (the core finds test
  programs itself). Checked on two local dumps: Virtua Tennis 3 (the game's
  program in `disk0/vt3_Lindbergh/`), Primeval Hunt (`disk0/prog/main.exe`).
- `[Server]` entries of that item are server programs, not games.
- Console image (`art/consoles/lindbergh.png`): es-theme-carbon has none, so it is
  carbon's Lindbergh logo rendered light grey on transparent (the page's
  background is #333), 424x283 like the other console pictures.
- Lindbergh and Chihiro thumbnails come from the MAME repo (systems.csv: MAME):
  MAME names their games without emulating them, and WizzardSK/MAME has
  snaps under the short names. generate.sh matches each title to a MAME set
  with a snap (game_key, mame_snap_of: exact title, a part of "A / B" or
  "X - Y", else a title that starts the other by up to 8 letters that are not
  a number, so Initial D Arcade Stage 4 is not Initial D Arcade Stage) and
  passes the short name as the third field. 16 Lindbergh and 6 Chihiro games
  get one. Snaps added to the MAME repo by hand (from the LaunchBox Games DB):
  initiad4 and primevah (MAME sets without a snap), lindbergh_harley and
  lindbergh_vf5fs (no MAME set; generate.sh maps their titles to them, and
  Initial D Arcade Stage 4 to initiad4). The rest from frames of YouTube
  gameplay videos (2.11.2026): 2spicy and ghostsev under their MAME sets,
  lindbergh_id5, _rtuned, _casino, _quiz, _quizlive, _mj4 mapped in generate.sh.
  vf5, letsgoju, psmash3 and rambo were MAME's "Screenless System" placeholder
  (18 KB, 320x240) and were replaced by YouTube video frames (3.11.2026; the
  auto frames i.ytimg.com/vi/<id>/hq1-3.jpg have no overlay text). Check a
  new match's snap for that placeholder.

## Open issues (from the per-list test, Sept 2026)

- About 35 lists are in formats MAME cannot load: Apple A2R/AIF/2MG
  (apple2ee), Astrocade PRG/WAV, SAM Coupé SAD, Colour Genie CGD, MZ-2000 MTW,
  GP32 FPK, 64DD NDD, FM Towns Redump `.7z`, parts of TRS-80.
  - `media_check.py` in the test harness lists them.
  - The user has not yet decided whether to hide them or find other cores.
- The TRS-80 Model 4 TOSEC lists are stale against `TOSEC-v2025-01-15`: the
  member names differ, so every download fails. The lists need regenerating.
- Some list entries need a different media switch per file (mixed TOSEC
  folders). Example: a disk image in a cassette list.
- Not verified here (headless test): black screens on Vectrex and Jaguar;
  PS2 (no GL context), Wii (core would not load), PSX CHD crash. Those crashes
  may just be the test environment.

## Testing the launcher

- A full test runs one game from every list on the site (1012 lists) through
  the real launcher and RetroArch, headless:
  - `HOME` is a temp dir holding `.config/rclone/rclone.conf`.
  - `retroarch` in `PATH` is a wrapper adding `--max-frames=1200
    --max-frames-ss`.
  - `mount-zip`, `ratarmount` and `umount` are stubs that extract into
    `~/iso`.
  - Runs use `dbus-run-session -- xvfb-run`.
- For each list, pick an entry with the list's most common extension and skip
  `[BIOS]` files. The first entry is often unrepresentative.
- Keep `HOME` short. Very long paths crash PUAE ("buffer overflow detected").
- Give each parallel worker its own `~/iso`. Sharing it produced false
  failures.
- Read MAME logs by "NOT FOUND (tried in …)". Ignore `OPTIONAL` and
  `NO GOOD DUMP KNOWN` lines.
- For autoboot lists, look at the screenshots. A black or empty screen after
  "RAN" can still mean a mistyped command.

## DEC Rainbow 100 (MAME)

- `lua/rainbow.lua` (TOSEC games: CP/M in A, `B:` and `STORY`) and `lua/rainbowboot.lua` (disks that boot themselves). The keyboard-language menu's cursor starts on an empty row: seven Ups reach United States, Select is held 0.8 s. Down + Select would pick Belgium (AZERTY: A is the key Q).
- Both scripts remove the NVRAM when the machine stops (a saved language skips the menu and starts A by itself, so the keys would come at the wrong time) and hard-reset once if an old one is found. `-nonvram_save` does not work in the libretro core.
- `-gameflix_pad N` (retroarch.end / .ps1) fills the ROM with E5 to N bytes as `.img`: TOSEC's `.cpm` are cut-off CP/M disks, 409600 bytes when whole.
- On the aarch64 Chromebook the core crashes about two minutes into Rainbow; on x86_64 it works.
- Applications, OS and MAME lists: the item is in A, `-flop3 cpm8021 -flop4 msdos211 -ramsize 512K` (Concurrent CP/M needs 256K+). `rainbowboot.lua` starts items that don't boot by themselves from C (CP/M) or D (MS-DOS) by `@ITEM@`. B stays free for a multi-disk item's second disk.
- Don't start: CP/M 1.1 and Rainbow 100 Diagnostics (System Load Incomplete); the p-System item (its boot disks are parts 2 and 3, not the first).

## Windows 3.x - `win3x`

- Source: eXoWin3x (`exowin3x_202107`, `eXo/eXoWin3x/`), 1138 games, one zip each (10 MB to 4 GB). A zip is the game's whole C: drive: its folder holds `WINDOWS\` (Windows 3.1), the Sound Blaster 16 drivers and the game, and CD games their images in `cd\`.
- How a game starts is in its `dosbox.conf`, which is not in the game's zip but in the collection's metadata zip (`Content/!Win3Xmetadata.zip`, `eXo/eXoWin3x/!win3x/<folder>/dosbox.conf`); archive.org serves single members of it. `[autoexec]`: `mount c .\eXoWin3x\<folder>`, often `imgmount d ...\cd\x.cue -t cdrom`, then `win runexit <exe>`.
- Both launchers (gameflix_exowin3x / `$exoWinDir`) mount the zip (gameflix_open_archive / Mount-Archive; unpacked into the mount folder without a mount tool) and keep it, fetch the conf into `gameflix-dosbox.conf` beside the zip (`<zip without .zip>/`) with every `.\eXoWin3x\...` path made absolute to the mount (bash matches each part without case: the conf says `cd`, the folder may be `CD`), add `mount -t overlay c "<zip without .zip>/gameflix-overlay"` after `mount c` (Windows writes WIN386.SWP and INIs there), copy an `imgmount c` disk image beside the zip once, and start it with `dosbox_libretro` (DOSBox-X, the WizzardSK/dosboxx-libretro release; its overlay crash on Windows 3.1's swap file is fixed in 1f359d6cc). A game unpacked by an earlier launcher (a folder other than gameflix-overlay beside the zip, the zip deleted) runs from that folder. eXo itself runs these games in DOSBox ECE (0.74 with community patches), Alternate Launcher offers ECE SVN and SVN.
- Tested 5.12.2026 on the aarch64 Chromebook through the bash launcher: 3D Maze (Windows desktop, game window), Gearheads (CD image, title menu). The PowerShell part is untested (no pwsh here).
- Art: the DOS pictures with a Windows 3.1 screenshot (3D Maze) on their screens; logo as text.

## Windows 9x - `win9x`

- Source: eXoWin9x (`exowin9x-full`, `eXoWin9x/eXo/eXoWin9x/<year>/`, three lists 1994/1995/1996), 664 games, one zip each (26 KB to 7 GB). The zip holds the game's folder: its own hard disk (`<game>.vhd`, D: in Windows, where the game is installed) and its CD images or zips.
- Windows is a base disk shared by all games, from `eXo/util/utilWin9x.zip`: `EXTWin9x.zip` is stored in it uncompressed, and its members `emulators/dosbox/x98/parent/*.vhd` are deflated. Both launchers fetch a base disk by byte range and inflate it (bash: gzip with a header and the member's CRC/size as trailer, so gzip checks it; PowerShell: DeflateStream, size checked). Ranges, CRCs and sizes are in `gameflix_exowin9x_base` / `$baseDisks`. Use: W98-C 544 games, W98-C-Net 59, win98jap 20, W98-C-Net2 8, Win95DX8 3, Win98Chinese 1.
- How a game starts is in `Play.conf` in `Content/!Win9Xmetadata.zip` (`eXo/eXoWin9x/!win9x/<year>/<game>/Play.conf`). `[autoexec]`: `vhdmake -f -l .\emulators\dosbox\x98\parent/W98-C.vhd .\emulators\dosbox\x98\W98-C.vhd` (a fresh differencing C: at every start; it stores the parent relative to itself, so both stay in one tree), `IMGMOUNT c`, `IMGMOUNT d` the game's VHD, CD images, `MOUNT e` a zip (DOSBox-X turns it into a FAT disk at BOOT), `BOOT -l c`.
- The launchers do not unpack the zip (6.12.2026): it is mounted (bash: `gameflix_open_archive` into ~/iso, mount-zip, else unpacked there; PowerShell: Pismo/ratarmount, else 7-Zip or Expand-Archive into the mount folder) and kept. The game's VHD in the mount is the parent of a differencing disk `<zip without .zip>/<game>.vhd` beside the zip, made once by a `vhdmake -l` line put before its `IMGMOUNT d` (without `-f` it keeps an existing one); Windows writes there. A game unpacked by the earlier launcher (its folder beside the zip has `<top>/*.vhd`) still runs from that folder and is not downloaded again. The launchers write `gameflix-dosbox.conf` (beside the zip, in that folder) with `.\emulators\...` made absolute to `<system>/eXoWin9x/emulators/...` (Windows: `%LOCALAPPDATA%\gameflix\eXoWin9x`) and `.\eXoWin9x\<year>\...` to the game's folder in the mount, and start it with `dosbox_libretro`.
- Core: `dosbox_libretro` = DOSBox-X (WizzardSK/dosboxx-libretro, renamed from dosbox-libretro 6.12.2026, branch `dosbox-x`), DOSBox Pure has no differencing VHDs. Until libretro/dosbox-libretro#158 puts it on the buildbot, both launchers take it from the fork's `libretro-latest` release (like FlashEm); the daily check also replaces an older buildbot `dosbox_libretro`.
- 29 games have `Play.cfg` instead (86Box/PCBox): no conf, the launcher says so. Network games (W98-C-Net*) boot without the NE2000 (no slirp in the core).
- Tested 6.12.2026 on the aarch64 Chromebook through the bash launcher functions and RetroArch: Lights (1995) runs on the Windows 98 desktop; with the mounted zip, Puzzle Bobble 2x (1996) plays from its CD in the mount, and a second start keeps the differencing disk. The PowerShell part is untested (no pwsh here).
- Art: the Windows 3.x pictures with the Windows 98 desktop (Lights on eXoWin9x's wallpaper) on their screens; logo as text.
- Snaps: WizzardSK/Microsoft_-_Windows_9x (6.12.2026), 608 of 664 from `Content/XOWin9xMetadata.zip` (`Images/Windows 9x/Screenshot - Gameplay`, else Game Title / Game Select / Game Over), matched to the game folder through the LaunchBox XML `xml/all/1994-1996.9x` (ApplicationPath folder -> Title; image names are the title with some characters as `_`, so compared on letters and digits only), JPEGs saved as PNG, sizes kept. The other 56 have no screenshot there.

## Sony PlayStation 4 - `ps4`

- Removed 20.12.2026: archive.org darkened all 26 items of the "PS4 FPKG Collection [English]" (`ps4-fpkg-collection-english-a` … `-z`, `is_dark`, 404), so the lists came out empty; no lawful replacement (PS4 homebrew on GitHub is tools and ports needing the original game). The snap repo WizzardSK/Sony_-_PlayStation_4 is left as it is.

## Apple IIGS - eXoAppleIIGS (`apple2gs`, list eXo)

- Source: `eXoAppleIIGS` (eXoAppleIIGS v1.0, `eXo/eXoAppleIIGS/`), 460 games, one zip each (the game's folder with its disk images), 1 GB in all, not restricted.
- eXo runs 376 games in GSplus, 10 in GSPort and 74 in MAME (`eXo/util/utilAppleIIGS.zip` -> `appleIIGS.txt`). GSplus's `config.txt` names each drive's image (`s5d1`/`s5d2` 3.5", `s6d1`/`s6d2` 5.25", `s7d1`.. SmartPort hard disks); a MAME game's `exception.bat` sets `DISK1`/`DISK2` (hard disks) and `DISK3` (3.5"). Both are in `Content/!AppleIIGSmetadata.zip` (`eXo/eXoAppleIIGS/!appleiigs/<game>/`), fetched member by member.
- The launchers (gameflix_exoiigs / Install-ExoIIgs, table switch `-gameflix_exoiigs`) unpack the zip beside itself and delete it (the games write to their disks), fetch `exception.bat`, else `config.txt`/`config1.txt` as `gameflix-exo.txt`, and run every game in `mame_libretro` as eXo runs its MAME games: `apple2gs -ramsize 8M -gameio joy -sl7 cffa2 -hard1/-hard2` (the first two hard disks; 4 games have more) and `-flop3/-flop4` for the 3.5" disks, `-flop1/-flop2` for 5.25". MAME takes a raw ProDOS hard disk only as `.hdv`: a `.po` hard disk gets a `.hdv` link (bash) or copy (PowerShell). The CFFA2 ROM is the set `a2cffa2`.
- Snaps: WizzardSK/Apple_-_IIGS, from `Content/XOAppleIIGSMetadata.zip` (`Images/Apple IIGS/Screenshot - Gameplay`, else Game Title / Game Select / Game Over), matched through `xml/all/Apple IIGS.xml` (ApplicationPath folder -> Title, compared on letters and digits), all 460 found; 289 added (6.12.2026), the other 171 names already had a snap; wider than 704 scaled to 640.
- GSplus (6.12.2026): the games eXo starts in GSplus (their setup is a `config.txt`) run in `gsplus_libretro` (fork WizzardSK/gsplus-libretro, release `libretro-latest`, Linux x86_64/aarch64 + Windows), which reads the GSplus config itself; the launchers (gameflix_exoiigs_gsplus / Install-ExoIIgsGsplus, before the core is resolved) write it beside the disks as `<game>.kegs` and build `system/gsplus/ROM.03` (apple2gs: 341-0728 + second, then first 64 KB of 341-0748) and `ROM.01` (apple2gsr1: 342-0077-b). Games with `exception.bat` stay in MAME. The zip is kept and unpacked only once (the disks are written to). Arkanoid II (ROM 01, hard disk) tested through the bash launcher; PowerShell untested.
- Tested 6.12.2026 on the aarch64 Chromebook through the bash launcher and RetroArch (MAME 0.289): Police Quest (hard disk), Charlie Brown ABCs (two 3.5" disks), The Bard's Tale (hard disk + 3.5"), Alien Mind (a MAME game, .hdv). The PowerShell part is untested (no pwsh here).

## Voltmace Database - `database`, Palson CX 3000 Tele Computer - `cx3000tc`

- MAME software lists on `mame_libretro` (VC 4000 family; cx3000tc is a clone of vc4000). Tested 23.12.2026 in MAME 0.264 on the VCS, two cartridges each. Left out after the same test: Toshiba Visicom (green screen), Applied Concepts GGM (LED chess computer), Coleco Total Control 4 (no list in mame-sl).
- Art: Commons "Videomaster Database Games-Computer.jpg" (Derek Andrews, CC BY-SA 4.0), the table cut away; "Palson CX 3000 F1c.jpg" (console) and "Palson CX 3000 F1.jpg" (background) by José Antonio Ortigueira Amor (CC BY 4.0). Logos as text.

## Fukutake StudyBox - `studybox`, FamicomBox, TI talking toys, I Can Play Piano

- StudyBox: No-Intro's set (`.study` = Mesen's STBX tape format) on `mesen2_libretro` (MesenCE), which finds it by its STBX header although `.study` is not in its extension list. Its BIOS is `system/StudyBox.bin` (256 KB), fetched by `gameflix_studybox_bios` / `Install-StudyBoxBios` from the set's `[BIOS] StudyBox (Japan) (Unl).nes`. Tested 25.12.2026 through the launcher: BIOS fetched, Enjoy English 02 shows the StudyBox title page. Snaps: WizzardSK/Fukutake_Publishing_-_StudyBox (27.12.2026), our own, RetroArch shots on the VCS (virtual kwin, Mesen, frame 3000 with Start/A pressed), 256x240, 12 of 12: each tape's title page.
- FamicomBox (MAME `famibox` list) is a list of the `famicom` platform: NES-type cartridges, run on `famicom -cart`. The famicom machine searches its `nes` list first, which has entries of the same short names (1943), so the row carries `-gameflix_slname`: the launchers name the entry with its list (`famibox:1943`). Tested 25.12.2026: 1943.
- `snspell`, `snread`, `lantrans` (Texas Instruments Speak & Spell, Speak & Read, Language Translator) and `icanpian` (Fisher-Price I Can Play Piano): MAME software lists, tested 25.12.2026 through the launcher (displays and the piano's menu show). Left out after the same test: Touch & Tell (only the empty grid, the overlay card is not emulated), Toshiba Visicom (green screen in 0.289 too, also with Studio II keypad presses), Game & Watch (No-Intro has bare MCU ROMs without the screen artwork MAME needs).
- Art (25.12.2026): Speak & Spell from Commons "TI SpeakSpell no shadow.jpg" (Bill Bertram, CC BY-SA 2.5), Speak & Read from "TI Speak & Read, bottom angled.jpg" (Joe Haupt, CC BY-SA 2.0), StudyBox from "Studybox.jpg" (Clerk, CC BY-SA 3.0; cut out as a convex hull, the photo's background is uneven), each on a gradient. Commons has no free picture of the Language Translator or I Can Play Piano, so (27.12.2026, the user asked for better pictures) copyrighted ones: the Language Translator from the Datamath Calculator Museum (datamath.org `Speech/Images/LanguageTranslator_ZOOM.jpg`, cut from its teal backdrop), I Can Play Piano from the Amazon product photo in archive.org `fisher-price-i-can-play-piano-roms` (`41eV8qPukaL.jpg`, cut from white). Their backgrounds stay the emulated display / main menu. Logos as text.

## DAI - `dai`, Tangerine Microtan 65 - `microtan`, Tandy 1000 - `t1000`, Sanyo MBC-55x - `mbc55x`; more MAME lists for Laser and ZX Spectrum

- MAME software lists on `mame_libretro`, machines with driver status "good" in MAME 0.289 whose list gameflix did not have yet. Tested 25.12.2026 through the launcher on the aarch64 Chromebook, one entry each:
  - `dai` (dai_cass): the tape script presses Enter (past the language prompt), types LOAD, plays the tape and types RUN; Nautilus starts after ~140 s of tape.
  - `microtan` (mt65_snap): `-snapshot`, Space Invasion starts at once. mt65_cass left out (the entries need TUG or other loaders first).
  - `t1000` (Tandy 1000 booter disks): King's Quest boots.
  - `mbc55x`: the disks boot MS-DOS 2.11; Enter twice past the date/time prompts and `DIR`, the game is typed by the player (Zork).
  - `laser310` gets vtech2_cass (Laser 350/500/700) on `laser500`: CLOAD, the tape (~4 min for Cross Snake), RUN.
  - `zxspectrum` gets timex_dock (TS-2068 cartridges, `-cart`; Horace Goes Skiing) and pentagon_cass (Enter on the 128 menu's Tape Loader, then the tape; Boulder Mix).
- Left out after the same test or a look at the list: Pyldin-601 (the system/archive disks stop at UniDOS's date prompt and the keyboard takes no typed input), Mindset (one entry, stays in the configuration screen), Atari 400 cassettes (`-sio cassette`: "Invalid image"), Commodore P500 disks (two entries, DLOAD is not typed), and lists of system or business disks only (ABC 806/830/832/838, CBM 8096/8296, Sord M5 disks, TO7/70 BASIC cartridge, Excalibur 64 boot disk).
- mame-sl became an access-restricted item on 25.12.2026 (401 without the IA S3 key, like ni-roms): the launchers send the rclone key. A zip member once came back truncated (4.3 of 8.3 MB, DAI acrobat) and MAME could not open it; fetched again it was whole.
- Art: Commons "InData DAI computer (left angle view) (T Conté) (white bg).jpg" (Thomas Conté, CC BY-SA 2.0; convex hull, the white case on white), "Tangerine Microtan 65 In System Rack (white bg).jpg" (Ian Dunster, CC BY-SA 3.0), "Tandy 1000 computer no background.png" (Jud McCranie, CC BY 4.0), "Sanyo MBC555.jpg" (MBlairMartin, CC BY-SA 4.0; the front panel, rounded). Logos as text.

## Atari ST - `atarist`, Atari STE - `atariste`

- Every TOSEC `Atari/ST/` folder that hatari reads is a list of `atarist` (27.12.2026, the user's wish): besides Games/Demos/Educational also Games IPF/DIM/PRG/TOS, Applications, Compilations, Coverdisks, Diskmags and the 19 PD Collections. Left out: RAW, SCP and HFE flux dumps, Docs, Online Magazines (HTML), Operating Systems, Drivers, Save Disks. Collections/Falcon is a list of `falcon`.
- `atariste` is its own system since 27.12.2026 (the user's wish). TOSEC has no STE folders: software for the STE is marked `[STE]` or `(STe)` in its name (`[f STE]` is an ST program fixed to run on the STE, it stays in `atarist`). Each `atariste` list (Games, Games STX, Demo [ST], Demo [TOS], Applications, Compilations Apps, Compilations Demos, Compilations, Diskmags) has the same source as an `atarist` list and only these entries; `generate.sh` (`ste_re`, `ste_twin`) leaves them out of the `atarist` list with that source. 67 + 4 games, 339 + 1 demos, 46 applications, compilations and diskmags (27.12.2026). Snaps: the Atari ST repo (systems.csv third column `Atari - ST`), the names are the same.
- STE lists and PRG/TOS lists run in `hatarib_libretro` (hatariB, built-in EmuTOS). Both launchers write the content's options file `config/hatarib/<name>.opt` when there is none: `atariste` `hatarib_machine = "2"`, `<etos192uk>`, 4 MB (Bitroll says "not enough memory" with the default); Falcon machine 5 / TT machine 4; other hatariB lists `<etos1024k>`. A `.prg`/`.tos` is copied as `C:\RUN.PRG`/`RUN.TOS` into `<name>.hd/C` beside it with an empty `C.gem` (GEMDOS drive) and started by an `.m3u`'s `#AUTO` line. The disk lists of `atarist` stay on `hatari_libretro` (the user's tos.img).
- Tested 27.12.2026 on the VCS (RetroArch, virtual kwin) as the launcher sets them up: PHF Rally 2 (PRG) and Bitroll (STe TOS demo) run; Dynabusters [STE] is a disk of files (DYNABUST.PRG started from the desktop), Cross Chase (TOS, text) shows its grey screen, The 1992 Xmas Demo [STE] stays black under EmuTOS.
- STE art: Commons "Atari 1040 STE.jpg" (console, cut out of its dark backdrop) and "Atari 1040 STE und SC 1224.jpg" (background, Bitroll on the monitor), both Stefan Didam, CC BY-SA 3.0. Logo: the Atari ST logo with an E drawn to match its T.

## Atari Falcon - `falcon`

- Its own system since 27.12.2026 (the user's wish). Lists: Games (202) and Demos (523) from the Atari Falcon Archive (archive.org `atari-falcon_202301`, `Atari Falcon.zip`, `Atari Falcon/ARCHIVE/`), TT (4 programs from `atari-tt`, `Atari TT.zip`, `Atari TT/tos306uk/`: Neurobot, Men at War, M_Player, MultiCon), PD Collection (TOSEC Collections/Falcon), and TOSEC Applications/Demos/Diskmags/Compilations: the TOSEC ST entries marked `[Falcon]`/`(Falcon)` (TT Applications: `[TT]`), left out of the `atarist` lists with the same source (`st_pick`/`st_drop` in generate.sh, the same mechanism as the STE split).
- An archive entry is a folder of the zip. The lists are the zips themselves (since 30.12.2026, no list files: the user's wish): `archive:atari-falcon_202301/Atari Falcon.zip` (Games, Demos) and `archive:atari-tt/Atari TT.zip` (TT). `generate.sh` makes the entries from the zip's files: every folder `<section>/<group>/<folder>` under `Atari Falcon/ARCHIVE/` (GAMES, DEMOS) or `<folder>` under `Atari TT/tos306uk/` that holds a program (`.prg/.tos/.app/.ttp/.gtp`), with its files' sizes summed, and writes that folder as the inner prefix so `src` ends in it. A game is shown by its folder's name, a demo as `folder (group)`, which are the snaps' names. It also writes `falcon_files.tsv` (key = last folder of src + entry, program, files `|`-separated) into the build, copied to the site (also by a one-platform run), and the launchers (gameflix_falcon / the PowerShell block) fetch the entry's files one by one into `C/` beside the list path. The program's own folder is GEMDOS drive C (`C/<progdir>.gem`, `#AUTO:C:\<program>`), as TOS starts it there and the data paths are relative to it. The program is picked by name since 31.12.2026 (the user's decision; the file was in the repo before, its programs picked by the batch test): the only one, else not install/setup/config/patch/editor/menu/readme/RGB, then a VGA build, then a name sharing its first four letters with the folder's, then the shallowest, then `.TOS` before others. Checked 31.12.2026 against the batch test's 42 entries with several programs: better 10 (the old pick stopped at EmuTOS's "cannot find" or crashed), same 28, worse 4 (Genuwax GWSHORT, MSteen Plasma, Sanity Terminal, DHS 4men 1.0). The same 725 Falcon entries as before; the TT list has 10 (its 6 system tools too).
- hatariB, Falcon machine 5, EmuTOS 1024k, 14 MB, VGA monitor; TT lists machine 4, 10 MB (see the hatariB block in retroarch.end).
- Tested 27.12.2026 on the VCS: every archive entry in RetroArch through falbatch.py (as the launcher sets them up, shot at frame 3000); the first 242 sorted automatically: 221 picture, 19 blank, 2 few colours. Snaps follow from those shots.
- Snaps: WizzardSK/Atari_-_Falcon (27.12.2026), our own from that batch (named by the list title, 640x480 halved), 456 of 725 archive entries. Left out: 177 stop at EmuTOS's "cannot find the folder or file" (the #AUTO program was not found; not yet understood, it is not the folder depth), 48 + 15 show only the desktop, 29 black/blank. Those entries are still listed (they may run when started by hand).
- Art: Commons "Atari Falcon 030 (xparent bg).png" (LosHawlos, CC BY-SA 3.0) and "Atari Falcon 030 displayed during an enthusiast meeting in Gdansk.jpg" (Wojciech Pędzich, CC BY-SA 4.0). Logo as text.

## Oric-1 - `oric1`

- Its own system since 29.12.2026 (the user's wish). TOSEC has no Oric-1 folder: its `Oric-1 & Oric Atmos` lists hold both, and the entries with `Oric-1` in their name (`(Oric-1)`, `[Oric-1 Program Book]`, `Oric-1 48K ...`) are the Oric-1's. The `oric1` lists (Games [TAP], Edu [TAP]) have the same sources as those lists and only these entries (`oric1_games` in generate.sh). The `oricatmos` platform has no Games lists, so nothing is left out there. MAME's `oric1_cass` list stays in `oricatmos` (on `orica`).
- Core `oricutron_libretro oric1` (as Telestrat): the content's options file gets `oricutron_machine = "oric1"`, the ROM is `basic10.rom` from MAME's `oric1` set (already in the launchers' Oricutron mapping). Oricutron loads a tape by itself. The RetroPad's D-pad presses the cursor keys, or I J K L with the core option `oricutron_dpad = "ijkl"` (libretro 74b913d, 29.12.2026); the launchers write it into the options file of the Cross Chase builds, which are played with I J K L. A/B = Space, Y = Ctrl, X = Esc, Start = Return; the keyboard is passed through whole.
- Tested 29.12.2026 on the VCS through the core in a ctypes harness (basic10.rom only): 15 of 16 tapes run (Alien Storm, Anagram, Arithmetic, Canonnade, the nine Cross Chase builds, IJK's Backgammon and Reverse); Meteor Run, a type-in, stops at Ready (RUN not typed). Left out: Games [DSK], whose only Oric-1 entry (Xenon 1, SEDORIC 3.0) says "DOS is altered !" on the Oric-1 ROM. The launchers are untested.
- Snaps: WizzardSK/Tangerine_-_Oric-1 (29.12.2026), our own from that run (frame 9000), 240x224, 14 of 15 site keys (named up to the first parenthesis, year included).
- Art: Commons "Oric1.jpg" (CC BY-SA 3.0), the white backdrop flood-filled away; the background Canonnade on a dark blue gradient. Logo as text.

## Oric Telestrat - `telestrat`

- Its own system since 29.12.2026 (the user's wish). TOSEC `Tangerine/Oric Telestrat/` (v2021-12-11), four lists: Games, Demos, Applications, OS (all `[DSK]`). Games has two Cross Chase `.prg` (Orix programs), which the core does not take.
- Core `oricutron_libretro` (WizzardSK/oricutron-libretro, release `libretro-latest`, Linux x86_64/aarch64 + Windows, made 29.12.2026 from the CI build of a6a4d4ea0), fetched like GSplus. The table's core column names the machine (`oricutron_libretro telestrat`); the launchers write the content's options file `config/Oricutron/<name>.opt` with `oricutron_machine` when there is none.
- ROMs in `system/oricutron/roms`: `telmon24.rom`, `teleass.rom`, `hyperbas.rom` from MAME's `telstrat` set (bash: gameflix_mame_firmware maps them, with `basic10`/`basic11b`/`pravetzt` from `oric1`/`orica`/`prav8d`, for the core's .info firmware list; PowerShell: Set-OricGame). The core needs no `.sym`/`.pch`.
- Tested 29.12.2026 on the VCS through the core in a ctypes harness (the three ROMs only): Mefies-Toi de Mephisto, QVC 4.2/4.3, Oric Animations and STRATSED reach their screens; Hypercat stops on "valeur incorrecte (ligne 4)". The launchers are untested.
- Snaps: WizzardSK/Tangerine_-_Oric_Telestrat (29.12.2026), our own from that run (frame 3000), 240x224 like the Oric Atmos repo, 6 site keys (named up to the first parenthesis, year included).
- Art: Commons "Oric Telestrat Transparent BG.png" (CC0), the background Mefies-Toi de Mephisto on a dark red gradient. Logo as text.

## Benesse Pocket Challenge V2 - `pcv2`

- No-Intro `Benesse - Pocket Challenge V2.zip` (61 `.pc2`, Benesse's educational cartridges) on `mednafen_wswan_libretro` (Beetle Cygne takes `.pc2`). A list of `wswan` until 27.12.2026, its own system since (the user's wish: another device, its own No-Intro platform). No-Intro's Pocket Challenge W (76) is left out: no emulator.
- Snaps: WizzardSK/Benesse_-_Pocket_Challenge_V2 (27.12.2026), our own, RetroArch shots on the VCS (virtual kwin display, ~40 s with Start/A pressed every second), 224x144 native, 60 of 61 (Chuugaku Chiri - Rekishi Pack (2BD400) gave no shot); named as the site looks them up (up to the first parenthesis), so 39 files.
- Art: no free picture exists (Commons, Openverse): the console picture is a frame of a YouTube review (XdA709_tl4E at 540 s, the blue PCV2 on a white table), the table flood-filled away, a snap on its LCD tinted like the LCD; copyrighted. Background: a snap tinted and pixel-scaled on a dark navy gradient. Logo as text.

## Yamaha Copera - `copera`

- No-Intro "Yamaha - Copera.zip" (8 `.ic1` cartridges) on `picodrive_libretro`. Copera support (Sega Pico + YMZ263B MMA, OPL3 and ADPCM, matched by CRC32 in `carthw.cfg`) is on the `copera` branch of WizzardSK/picodrive and in a PR to libretro/picodrive (25.12.2026): until it is merged and on the buildbot the games do not start. Tested with the fork's CI arm64 build: titles and FM/ADPCM sound. mame-sl `copera` (also Alice in Oshare-Land) left out until then; MAME's driver has no OPL3.
- Snaps: WizzardSK/Yamaha_-_Copera (25.12.2026), our own from the fork's build, 320x224 like the PICO repo; 6 of 8. Copera no Chikyuu Daisuki and Mike to Asobou stay black up to 7200 frames (probably waiting for the pen or a page).
- Art: Commons has no free picture of the Copera: the console picture (27.12.2026) is a frame of Yamaha's 1994 TV commercial (archive.org `youtube-7BcvxNYEeaA`, at 3 s: the open Copera with Melody Land beside a TV), the yellow backdrop keyed out; copyrighted. The background stays the emulated Melody Land title. Logo as text.

## GamePark GP2X - `gp2x`, GP2X Wiz - `wiz`, Caanoo - `caanoo`

- Source: the openhandhelds mirror `openhandhelds032019/openhandhelds.zip` (one 22 GB zip of the whole site, top folder `openhandhelds/`). `generate.sh` (`oh_games`, `oh_game`) keeps only the zips under each device's `dl.openhandhelds.org/<device>/uploads/Home/<Device> - Games/Games - Freeware/<category>/` (GP2X 450, Wiz 120, Caanoo 120; the Caanoo's .rar/.7z uploads are left out, the core takes .zip) and shows the zip's name. All of them are listed (31.12.2026, the user's wish: no list file), also those that showed nothing in the core; the 222 that did were in the former `openhandhelds_skip.tsv`, to be fixed in the core one by one.
- Core `portux_libretro` (WizzardSK/portux-libretro, release `libretro-latest`, Linux x86_64/aarch64, Windows, Android), fetched like GSplus; it takes the zip and starts the `.gpe` in it.
- Dynamically linked games need the device's firmware libraries. The launchers (gameflix_gph_firmware / Install-GphFirmware) fetch GPH's firmware zip from the same mirror into `system/portux/firmware` (GP2X `F100_4.0.0_080307.zip` 28 MB, Wiz `Wiz_1.1.0_090617.zip` 87 MB, Caanoo `v1.6.1_rev167_caanoo.zip` 37 MB), and the core unpacks it at its next start: the GP2X's `gp2xfs.tar.gz` into `system/portux/rootfs`, the Wiz's `wiz_ubifs.img` and the Caanoo's `yaffs2_rfs.img` into `firmware/fw/<device>` (where the engine looks; the Wiz gets its DRM stubs). Caanoo games and EABI Wiz homebrew also need the EABI runtime (Debian Wheezy armel + magiceyes' SDL shim, from upstream zdiemer/magiceyes' `release-assets`): the core's release has it as `portux_rootfs-eabi.zip`, unpacked into `system/portux/rootfs-eabi`. Static games run without any of it.
- Tested 25.12.2026 on the aarch64 Chromebook: GP2X Mad Bomber through the bash launcher and RetroArch (game, core and firmware fetched, rootfs staged, game loaded); Wiz New Super Pang and Caanoo L'Abbaye des Morts / Epic Freefall in the core through its smoke host (firmware installed by the core, menus shown). The Wiz/Caanoo launcher fetch and PowerShell are untested.
- Snaps: WizzardSK/GamePark_Holdings_-_GP2X (25.12.2026), our own from the core's smoke host (2100 frames, a few presses, the frame with the most colours). 29.12.2026: the 77 GP2X zips still without a snap were run again in the current core (3000 frames): KQ2X, Abduction (libretro bcdd356 + 7d587e9: the blitter's strides are signed, Abduction blits bottom-up with -3200 and faulted the host; present reads an upper-RAM framebuffer past the fbdev window) and SuperTux (libretro 1274572..1a50495: the game sees its folder as /mnt/sd, as on the device; the host cache path overflowed its 100-byte path buffer) got snaps, the other 74 showed nothing (no picture, a crash back to the firmware menu, noise or an endless loading screen; NetHack, Sachunsung, Znumbers, DROD and Garden do no better in upstream magiceyes 0.6.0).
- Script launchers on SD-card runtimes (29.12.2026): a `.gpe` that runs Python (`/mnt/sd/python/python`), JamVM (`$Q/bin/jamvm`) or Fenix (`cd runtime; ./fxi ../games/...`) needs that runtime. Both launchers read the zip's `.gpe` and fetch only what it names from the openhandhelds mirror's `gp2x - Development/Utilities/` into `system/portux/firmware`: `python-gp2x-2.2.4.zip` (Python 2.4 + pygame, 19 MB), `java-GP2X-Runtime-1.0b2.0.zip` (10 MB), `fenixb6.zip` (1.3 MB); the core (branch mmsp2adc) unpacks them into `fw/gp2x-sd`, maps `/mnt/sd/...` there, gives a Fenix game the SD card's `runtime/` and `games/` beside its `.gpe`, and unpacks a BennuGD game's bundled `bgd-runtime_r265GP2X.zip`. Python ran the game's script as an interactive session until the core answered isatty() with "not a terminal" for files. Fenix's profiler asserted on a guest clock that went back after a long synchronized slice (the time a guest reads no longer runs backwards), and BennuGD's bgdi wrote through NULL when glibc's realpath met a host symlink that lstat reported and readlink hid (lstat follows it now). Tested 29.12.2026 on the VCS through the core's smoke host (libretro 5ccf048): balluz, duckmaze, mopesnake (Python), Boomshine2x, Pipes 2.0/2.1 (Java), squaregame2x (Fenix), Starship Soldier (BennuGD) reach their titles, menus or play. Still skipped: geoQuiz (F200 touch screen, black), Ninjas (its .dcb names a Windows path for its graphics), AnotherGame2x (its .dcb is missing from the zip), Liquid Counter (compiles its .prg with bgdc first). The launchers' fetch is untested.
- Art: GP2X from Commons "GP2X-F200-Photo1.png" (Nicosmos, CC BY-SA 3.0; the reflection cut off), Wiz "Gp2xwiz 2.jpg" (Karl aus dem nördlichen Horn, public domain), Caanoo "CAANOO.jpg" (Elvis untot, CC BY-SA 3.0; cut out by its dark body), each on a dark gradient. Logos: Commons "GP2X logo.svg", "GP2X Wiz logo.svg", "Caanoo logo.svg" (public domain).

## Dingoo A320 (Dingux) - `dingoo`

- Source: the openhandhelds mirror, `dl.openhandhelds.org/dingoo/uploads/Home/Dingoo - Games/Games - Freeware/<category>/*.zip` (`oh_games` in generate.sh, like the GPH handhelds). 139 zips there, all listed since 31.12.2026; 64 showed a picture, the other 75 did not: Dingoo OS native games (`.sim`/`.app`), zips with no program, and Dingux games that showed nothing in the core (ports wanting the original game's data such as OpenTitus, Wolf4D, OpenBOR without paks; crashes).
- Core `portux_libretro`: its MIPS (o32, uClibc 0.9.30, SDL 1.2 fbcon) layer runs the Dingux binary in the zip (`.dge` or a bare MIPS ELF). MIPS titles always run with asynchronous timing (the synchronized model corrupted their memory at random, 26.12.2026).
- Firmware: the launchers (gameflix_gph_firmware / Install-GphFirmware) fetch "Dingux Filesystem and GMENU2X setup pack.zip" (38 MB, `Dingoo - Applications/System Apps/` in the same mirror) into `system/portux/firmware`; the core stages its root filesystem into `firmware/fw/dingux` at its next start.
- Snaps: WizzardSK/Dingoo_Technology_-_Dingoo_A320 (26.12.2026), our own from the core's smoke host (1800 frames, a few presses, the frame with the most colours), 320x240 native, 64 of 64.
- Tested 26.12.2026 on the VCS through the core's smoke host (all 113 Dingux zips). The launcher fetch is untested.
- Art: Commons "Dingooblack.jpg" (EzequielBrz, public domain), cut out by its dark body, on a dark blue gradient. Logo as text.

## GCW Zero (OpenDingux) - `gcw0`

- Source: archive.org `RG350` (102 `.opk`, mostly emulators). The 13 games among them that show a picture in the core are listed (`gcw0_games` in generate.sh): apricots, Biniax2, blockrage, CaveStory, freedink, oda_freedoom, opentyrian_r1055, puzzletube, SameGoo, SDLQuake2, snowman, spout, supertux. Left out: griffon (stays on its loading bar), OpenBOR (engine without paks), MineSweeper (BREAK at start), smw_gcw0 (missing data), KOF, stringrolled, dividead, hocoslamfy, AstroLander, powder (no picture).
- Core `portux_libretro`: an `.opk` (a gzip squashfs) is unpacked into `<saves>/portux/cache/opk/<name>` and the Exec= of its `default.gcw0.desktop` runs on the console's libraries (uClibc 0.9.33 NPTL, SDL 1.2 fbcon), asynchronous timing like every MIPS title. Sound goes through the console's own alsa-lib, which the core serves as one ALSA card (`/dev/snd/controlC0`, `pcmC0D0p`). No analog stick yet.
- Firmware: the launchers fetch archive.org `opendingux-rescue-cd-v0.3` (`opendingux-rescue-cd-v0.3.iso`, 70 MB, May 2014) into `system/portux/firmware`; the core stages lib, usr/lib and the ALSA config of the console's rootfs (inside the ISO's xz cpio, in a FAT32 image) into `firmware/fw/gcw0`. The 2023 OpenDingux update OPK is not usable: its SDL draws only through KMS/DRM.
- Snaps: WizzardSK/Game_Consoles_Worldwide_-_GCW_Zero (26.12.2026), our own from the core's smoke host, 320x240, 13 of 13.
- Tested 26.12.2026 on the VCS through the core's smoke host (the ISO as firmware, the `.opk` as content). The launcher fetch is untested.
- Art: Commons "GCW Zero Front.png" (Andreas Bjerkeholt, CC BY-SA 4.0), cut out as a convex hull, on a dark green gradient. Logo: Commons "GCW Zero logo.svg" (public domain).

## Anbernic RS-90 (OpenDingux) - `rs90`

- Source: the two native RS-90 games that exist as GitHub releases, one list each (`github:` sources): Homing Fever (`zear/HomingFever@v0.1.1`, `homingFever.opk`) and Snek (`whatwareweb/rs90-snek@v0.1`, `snake.opk`). `rs90_games` in generate.sh keeps only the `.opk` (Homing Fever's release also has a screenshot). GitHub has no other RS-90 game (emulators, a DOOM fire demo and an OBJ viewer).
- Core `portux_libretro` (MIPS layer), the `.opk`'s `default.rs90.desktop` on OpenDingux 2022 (musl, SDL 1.2 on KMS/DRM, 240x160). Needs libretro 0443478 (nanosleep read its request after zeroing the remainder, so SDL_Delay never slept and Snake spun) and 26ee72a (the KMS plane refreshed between commits: Snake draws into the buffer it committed once).
- Firmware: the launchers fetch OpenDingux's `rs90-update-2022-09-21.opk` (GitHub OpenDingux/buildroot release `od-2022.09.22`, 35 MB) into `system/portux/firmware`; the core stages its rootfs's libraries, ALSA configuration and the udev entries for the buttons into `firmware/fw/rs90`. While it is installed, an `.opk` that also has an rs90 build runs that one (the GCW Zero list's OPKs have none).
- Snaps: WizzardSK/Anbernic_-_RS-90 (26.12.2026), our own from the core's smoke host on the VCS, 240x160 native, 2 of 2.
- Tested 26.12.2026 on the VCS through the core's smoke host (the update OPK as firmware). The launchers' fetch is untested.
- Art: no free picture of the RS-90 exists (Commons, Openverse), and no store still lists it: the console picture (27.12.2026) is a frame of a YouTube review of the "Retromini" (the RS-90's sales name; video E1qvv-UiOZo at 185 s), the blue mat keyed out, Homing Fever pasted on its screen; copyrighted. Logo as text; the background Homing Fever on a dark blue gradient.

## Palm webOS - `webos`

- Source: archive.org `webosappcatalog` (the HP/Palm App Catalog backup, `.ipk` packages at the item's root). Most of it is web apps (HTML/JS for Luna); only the PDK games (native ARM, SDL 1.2 + libpdl) run in the core. The 145 that show a picture are listed in `webos.tsv` (package file, title from the catalog's metadata, titles that occur twice getting their version or package id; third column the options below; one file since 31.12.2026, before `webos_games.tsv` and `webos_opts.tsv`), and `generate.sh` shows only those, under those titles.
- Core `portux_libretro` (device 3 with webOS paths): the `.ipk` is unpacked into `<saves>/portux/cache/ipk/` and the app's `appinfo.json` main runs on rootfs-eabi with the core's `libpdl.so` and SDL shim (Palm's `SDL_WebOsHook*`, multi-touch as the mouse). Two core options matter: `portux_webos_device` (HP TouchPad 1024x768 webOS 3.0.5, or Palm Pre 320x480 webOS 2.2.4 for the phone apps) and `portux_webos_rotation` (Automatic follows PDL_SetOrientation on a portrait picture, right for most phone games; TouchPad games say nothing reliable). libretro 44e06b0 (26.12.2026).
- The third column of `webos.tsv` (the options file's lines separated by `|`; `generate.sh` writes it out as `webos_opts.tsv`, package file and options, which the launchers read from the site) gives 88 phone apps the Pre and 34 games their rotation; the launchers (bash and PowerShell) fetch it from the site weekly and write it as the app's own options file (`config/Portux/<app>.opt`) when there is none yet. Phone apps: the catalog's games without TouchPad support, plus those whose picture in a TouchPad run was phone-sized. Rotations were read off the snaps.
- Firmware: the launchers fetch the TouchPad's webOS Doctor 3.0.5 (`webOSDoctors/webosdoctorp305hstnhwifi.jar`, 234 MB) into `system/portux/firmware`; the core stages its root filesystem into `firmware/fw/webos`. The EABI runtime is fetched again when it lacks `pandora/libpdl.so`.
- Snaps: WizzardSK/Palm_-_webOS (26.12.2026), our own from the core's smoke host on the VCS (2400 frames, a few presses), TouchPad pictures halved to 512x384, phone pictures 320x480 / 480x320, turned as the rotation option turns them, 145 of 145.
- Left out: catalog games that show nothing in the core (121 of 266 PDK apps). 10tons' engine games (Iron Worm, King Oddball, Swing Worm...) abort on a glibc double free; EA's Scrabble, Risk and Worms crash in stdio; the rest crash, wait on Luna services or draw nothing (not investigated one by one).
- Art: console a drawn TouchPad with Azkend HD on its screen; background Heroes of Kalevala HD on a dark brown gradient; logo Commons "Palm webOS logo.svg" (public domain) in light grey.

## OpenPandora Pandora - `pandora`

- Source: TOSEC `tosec-main/OpenPandora/Pandora/Games/OpenPandora Pandora - Games (TOSEC-v2022-06-08).zip`, one zip per package, each holding the `.pnd` (a squashfs image with its PXML appended).
- Core `portux_libretro` (no other emulator exists for the Pandora). It takes the zip, takes the `.pnd` out into `<saves>/portux/cache/pnd`, unpacks it there (the game's appdata too) and runs the PXML `<exec>` command through its launcher-script follower, on rootfs-eabi (Debian armel glibc 2.13) with the Pandora build of its SDL shim (`rootfs-eabi/pandora/libSDL-1.2.so.0`: video, sound, and the controls as the Pandora's keys: d-pad = cursor keys, A/B/X/Y = Home/End/PgDn/PgUp, L/R = RShift/RCtrl, Start/Select = LAlt/LCtrl, stick click = Return).
- The libraries rootfs-eabi lacks (SDL_mixer, SDL_image, libts-1.0, libmad...) come from the Pandora firmware: the launchers fetch SuperZaxxon 1.76 (`openpandora-superzaxxon-firmware/SuperZaxxon176.zip`, 250 MB) into `system/portux/firmware`, and the core stages its `lib/` and `usr/lib/` (bare UBIFS `rootfs.img`) into `firmware/fw/pandora` (~156 MB) at its next start. The rootfs-eabi zip is fetched again when its `pandora/` dir is missing (copies from before 25.12.2026).
- Tested 25.12.2026 on the VCS through the core's smoke host: Sqrxz 3 (640x480, sound, keys through its title and intro), Blockrage. GLES2 games are not supported (the shim has GLES1.1 only).
- Snaps: WizzardSK/OpenPandora_-_Pandora (25.12.2026), our own from the core's smoke host, scaled to 320x240, 67 of 112 (27.12.2026; Tubularix (Qt 4, X11 paint engine) since libretro d9fcb0c (the stand-in Xlib draws: GCs, polygons, lines, arcs, clipping, bitmaps, XGetImage); Deadly Caves since libretro 788dffc (the launcher script's cp), Skull and one more Wesnoth since the X11 work of 27.12.; Excellent Bifurcation since libretro 7aac464 (X11 events, XImage pixel functions), BeastieWorker since 9c3474f, Retrobattle since b1a7ce0, Super Geometry Dust since b6c5ab2; Forget-Me-Not's 6 versions since libretro 41042b0 + abe5952: the host's alsa.conf no longer leaks into the guest, and the ALSA control accepts SUBSCRIBE_EVENTS, without which libbass's mixer setup crashed; the 12 Battle for Wesnoth versions show their loading screen, which they never leave), named by the site key (title up to the year). The rest: GLES/X11 games (no GLES for X11 yet), games needing the original game's data (CorsixTH, VVVVVV), and crashes.
- List openhandhelds (27.12.2026): the Pandora games of the openhandhelds mirror (`openhandhelds032019/openhandhelds.zip`, `dl.openhandhelds.org/pandora/uploads/Home/Pandora - Games/`, 237 `.pnd`/`.zip`), each run in the core's smoke host on the VCS (2400 frames, a few presses); 82 showed a picture; since 31.12.2026 (the user's wish: no list file) `generate.sh` (`pandora_oh_re`) lists every `.pnd`/`.zip` of that folder, under the file name. Left out besides the 140 without a picture: CorsixTH (2), Exult, Freedink, OpenBOR (missing data or files), KOBO Deluxe, Formido, Komi (loading screens), Fargoal, Kronos, nSpeed, QNetWalk, Road Fighter, Ttt, Stundenglas (black, a bare menu, or DOSBox's prompt). Snaps in the same repo, named by the file name, 320x240.
- Art: console from Commons "PandoraFront.JPG" (Michael Mrozek, CC BY 1.0; cut out of its white backdrop), logo "Logo Pandora-Spielekonsole.svg" (public domain).

## RetroFW - `retrofw`

- Source: `github:retrofw/retrofw.github.io@repack`, the RetroFW team's GitHub release of 19 `.opk` repacked from the Dingoo and GCW Zero for RetroFW (26.12.2026). archive.org has no RetroFW collection, and the openhandhelds mirror (March 2019) has no `.opk`. A `github:<owner>/<repo>@<tag>` source is listed by `generate.sh` from the GitHub API (the release's files, each one game, with their sizes), and the launchers get the release's download URL as `src`. The StarterPack 2.0 zips (`Games.Pack.zip` 434 MB, `Ports.Pack.zip`) are not used: GitHub cannot serve a member of a zip, so a game would mean the whole pack.
- The 13 that show a picture in the core are listed (`retrofw_games` in generate.sh). Left out: griffon (stays on its loading bar), barbiesa, shooter, skifree (Python), fruity, xump (started through scripts the core does not follow yet).
- Core `portux_libretro`, the `.opk`'s `default.retrofw.desktop`. Firmware: the launchers fetch RetroFW 2.3's `rootfs.squashfs` (GitHub release v2.3) as `retrofw-2.3-rootfs.squashfs` into `system/portux/firmware`; the core stages it into `firmware/fw/retrofw`.
- Snaps: WizzardSK/RetroFW_-_RetroFW (26.12.2026), our own from the core's smoke host on the VCS, 320x240, 13 of 13.
- Art: the RS-97 (the first RetroFW device) from DroiX's store listing (api.droix.store preview PNG, transparent; copyrighted, as Commons, Openverse and Flickr have no free picture of it), the reflection cut off and the Pac-Man on its screen replaced by RetroFW's boot logo (`RetroFW_320x240.png` from retrofw/retrofw.github.io). Background: Vorton (from the snaps) on a dark orange gradient. Logo as text.

## MiyooCFW - `miyoo`

- Source: archive.org `miyoo-cfw-collection` (`Miyoo.CFW.Archive.Collection.zip`, 17.5 GB, a backup of the MiyooCFW Google Drive and GitHub releases), whose `Miyoo/Google Drive Backup/Emulators/` and `Other Ports/` hold the 2019 Miyoo ports as one zip each (the game's folder with its binary and data). `generate.sh` lists the whole zip like the openhandhelds mirror (`oh_games[miyoo]`) and keeps the 12 that show a picture in the core (`miyoo_games`): ASCIIpOrtal, Digger, Liero, Mr. Driller, Pang, Rise of the Triad, Tombstone City, Wolfenstein 3D (Emulators), Cave Story, Evil Australians, Hocoslamfy, OpenTyrian (Other Ports; Cave Story and OpenTyrian are in both folders, one copy each). Left out: ccdoom, C-Dogs, KOF (no picture), the emulators, bard (a text reader). Names are the zips'.
- Core `portux_libretro` (device 5, Miyoo: ARM with the uClibc loader, or a static EABI binary), libretro 0949b9d + 278fc1a (readv, readlinkat) + 9dacb41 (the kernel's 64-byte struct stat; 88 bytes broke uClibc's ld.so), 26.12.2026. Keys as MiyooCFW's table (A = LAlt, B = LCtrl, X = LShift, Y = Space, L = Tab, R = Backspace, Start = Return, Select = Esc).
- Firmware: the launchers fetch MiyooCFW's `rootfs.tar.xz` (GitHub MiyooCFW/sdcard, pinned to commit fb3b56c0, uClibc 1.0.28, Jan 2019) as `miyoocfw-rootfs.tar.xz` into `system/portux/firmware`; the core stages its `lib` and `usr/lib` into `firmware/fw/miyoo` (the xz has a CRC64 check: the core's xz decoder has CRC64 since 0949b9d). MiyooCFW 2.0's image is btrfs, which the core does not read.
- Snaps: WizzardSK/MiyooCFW_-_MiyooCFW (26.12.2026), our own from the core's smoke host on the VCS, 320x240, 12 of 12.
- Tested 26.12.2026 on the VCS through the core's smoke host (the tarball as firmware, the zips as content), and on the aarch64 Chromebook through the deployed bash launcher and RetroArch: Cave Story (game, firmware and core fetched, fw/miyoo staged, title menu). PowerShell untested.
- Art: no free picture of a BittBoy or PocketGo exists (Commons, Openverse): the console picture is the BittBoy's line drawing from its user manual (`Manuals/user-manual.jpg` in the same collection; copyrighted), the body light grey, Cave Story on its screen. Background: Wolfenstein 3D (from the snaps) on a dark purple gradient. Logo as text.

## Miyoo Mini (Onion OS) - `miyoomini`

- Source: `github:joyrider3774/miyoo_mini_games@v1.1`, joyrider3774's GitHub release of six Onion OS port zips (Blips, Blockdude, Formula1, Rubido, Sokoban, Znax), each `Roms/PORTS/Games/<dir>/` with the binary and its bundled libraries, and `Roms/PORTS/Shortcuts/<category>/<name>.notfound`, the launch script (GameDir, GameExecutable, Arguments).
- Core `portux_libretro` (device 7, Miyoo Mini: SigmaStar SSD202D, armhf glibc, `/lib/ld-linux-armhf.so.3`), libretro ef86ac5..ee93123 (31.12.2026): the core unpacks the zip into `<saves>/portux/cache/miyoomini/<zip>`, reads the shortcut and runs the program from its folder with its `lib/` first. The ports' stock libSDL (which needs the device's MI libraries) is replaced by the core's SDL shim; keys as the stock SDL's (A = Space, B = LCtrl, X = LShift, Y = LAlt, L1 = e, R1 = t, L2 = Tab, R2 = Backspace, Select = RCtrl, Start = Return, Menu = Esc).
- Runtime: `portux_rootfs-armhf.zip` from the core's release (Debian Buster armhf glibc 2.28 + the hard-float SDL/SDL_image/SDL_ttf/SDL_mixer stand-ins), unpacked into `system/portux/rootfs-armhf` (`portux-miyoomini` in `firmware.tsv`). It is in the core's release only from the first release after ee93123: until then the launchers' fetch fails.
- Tested 31.12.2026 on the VCS through the core's smoke host: all six reach their menus with sound (Formula1 its game screen).
- Snaps: WizzardSK/Miyoo_-_Mini (31.12.2026), our own from the core's smoke host, 6 of 6, 320x240 (the mode the ports ask for), named by the zip without `.zip`.
- Art: no free picture of the Miyoo Mini exists (Commons, Openverse): the console picture is drawn (a light grey body, Znax's menu on its screen); the thumbnail is it on a dark blue gradient, the background Znax's menu on the same gradient. Logo as text.

## FunKey S - `funkey`

- Source: our archive.org item `funkey-s-opk-games` (31.12.2026, the user's decision): the 35 games and game engines among the 116 `.opk` uploaded to the FunKey wiki (wiki.funkey-project.com, Miraheze), every version, copied there because the wiki answers GitHub's runners with nothing at times (the page came out empty on 27.12. and 31.12.). None holds commercial data (checked: the engines carry only their own files, PrBoom its prboom.wad). `funkey_games` in generate.sh names them; also those that need the original game's data or showed no picture are listed (the user's wish): Cave Story, VVVVVV, Wolfenstein 3D, Doom, PrBoom, Quake, Quake II, TyrQuake, CannonBall, Commander Genius, Divi-Dead. 8 show a picture in the core: Bibi, Crafti, Dinothawr, Ganbare Natsuki-san, Heboris, TriSpace, Worship Vector, XRick. Left out: the wiki's emulators and apps. The `wiki:` source type and its fallback listing are gone.
- Core `portux_libretro` (device 6, FunKey S: musl armhf, SDL 1.2 fbcon, 240x240 LCD), libretro 13b29c0 (device, SDK staging, `.funkey-s.desktop`) + a495a3b (ARM open flags on x86 hosts: ARM O_LARGEFILE is x86 O_NOFOLLOW) + f048399 (TPIDRURO per thread) + 73f8b35 (ALSA configuration) + 3a6c7de (membarrier: musl's dlopen otherwise waited on every thread, Bibi) + a9cd8b2 (staged again when the ALSA configuration is missing), 26.12.2026. Keys as fkgpiod.conf maps them (letter keys), Select = Fn.
- Firmware: the launchers fetch FunKey-OS 2.3.0's SDK (`FunKey-sdk-2.3.0.tar.gz`, 223 MB, GitHub release) into `system/portux/firmware`; the core streams it and stages the sysroot's shared libraries and ALSA configuration into `firmware/fw/funkey` (63 MB). The firmware update (`.fwu`) holds an ext2 image, which the core does not read.
- Snaps: WizzardSK/FunKey_Project_-_FunKey_S (26.12.2026), our own from the core's smoke host on the VCS, 240x240 native, 8 of 8.
- Tested 26.12.2026 on the VCS through the core's smoke host (the SDK as firmware, the `.opk` as content), and on the aarch64 Chromebook through the deployed bash launcher and RetroArch: Heboris (game from the wiki, SDK and core fetched, fw/funkey staged, the demo plays). PowerShell untested.
- Art: the grey FunKey S from the wiki's "FunKey Colors (Transparant).png" (CC BY-SA 4.0, the wiki's licence), Heboris on its screen; background XRick on a dark blue gradient; logo the wiki's "FunKeyS Logo.png" in light grey, embedded in an SVG.

## LeapFrog Didj - `didj`

- Source: archive.org `leapfrog-didj-.lfp-worldwide-romset` (`Leapfrog Didj .lfp Worldwide Romset.zip`, 16 `.lfp`, one folder named as the zip: `generate.sh` and `ia_ziplist.py` strip a top folder named as the zip and keep it as the launcher's inner prefix, 28.12.2026).
- Core `portux_libretro` (device `didj`, own firmware dir `fw/didj`, libretro 3f2a333): the `.lfp` is the cartridge, the firmware's RealAppManager runs with it at `/Cart`. Firmware: the launchers fetch the ten system packages of the 1.32 update (`didjfirmware132`, `DIDJ-0x000E0003..000C-*.lfp`) into `system/portux/firmware`; the core unpacks the root filesystem (JFFS2 in 0003) and the packages into `fw/didj` at its next start. The EABI runtime is needed too (`rootfs-eabi/didj/libopengles_lite.so`, the GLES library's replacement): without it the screen stays black after the splash.
- Tested 28.12.2026 on the VCS through the core's smoke host: fresh firmware install, Sonic to gameplay. Didji Racing and Jetpack Heroes stopped on an assert once the game started ("MDLs not available for this profile"): it is LTM::CAvatars, which asserts when `/Didj/Data/Avatars` is missing; the core makes Avatars, CYO and MDL since libretro 13b4bcb (29.12.2026). Snaps: all 16 since 29.12. (Didji Racing from the 800x480 frame's bottom-left 320x240, as the others). The launchers' fetch is untested.
- Art: Commons "LeapFrog Didj.jpg" (CC BY-SA 4.0), cut out of the wooden table, the strap removed, Sonic on its screen; background Sonic on a dark blue gradient; logo the "didj" on the same photo, light grey on transparent, embedded in an SVG.

## LeapFrog Explorer - `lexplorer`

- One platform since 31.12.2026 (the user's wish): the Leapster Explorer, LeapPad Explorer and LeapPad2, which were three (`lexplorer`, `lpad`, `lpad2`). The core picks the device by the package (meta.inf's `Device=`, else the PackageID: LST3/MULT Leapster Explorer, LPAD LeapPad Explorer, PADS LeapPad2), so the content's folder does not matter. Lists: Leapster Explorer and LeapPad Explorer (the `leapster-explorer-roms` item, split by `lexplorer_games` / `lpad_games`), Cartridges (all 86 dumps of `leapster-explorer-cartridges`; `leap_carts.tsv`, which gave each its platform, is gone). `portux-lexplorer` in `firmware.tsv` holds all three devices' firmware rows, so the first start fetches all of them. Snaps: WizzardSK/LeapFrog_-_Explorer (the three repos' 177 snaps together, Leapster 320x240, the LeapPads 480x272); the old repos are left as they are. Art: the Leapster Explorer's pictures; the logo as text (31.12.2026).

### Leapster Explorer

- Source: archive.org `leapster-explorer-roms` (111 `.tar`, the games' folders as installed in `/LF/Bulk/ProgramFiles`); `generate.sh` (`lexplorer_games`) keeps the 45 for the Leapster Explorer and the one marked Multi, not those for the LeapPad Explorer (`lpad`). Finding Dory is left out (`lexplorer_drop`): a PADS package, the firmware says "This cartridge is not supported on this platform".
- Core `portux_libretro` (device `lexplorer`, libretro c6fafb2): the `.tar` is unpacked into the core's cache and shown as the one installed app; the firmware's AppManager starts the game itself (libretro ceed1a0: AppManager's argv names the package's AppSo, as LoadNewApp takes it; before, the game started when its menu icon was tapped, around frame 5500). Native games render through the host's GLES with Mesa's glthread off (it read the game's client vertex arrays after the call returned: missing triangles), libretro 78a3039; heap growth in 1 MiB steps (the region registry filled page by page and other threads lost the heap), 28.12.2026. The profile and settings are shared by all games (`saves/.../AppManager/LF/Bulk`), so the first-start setup (language, date, name, grade) is done once. Flash games run in the firmware's player, native ones (App.so) need the EABI runtime's `rootfs-eabi/didj/libopengles_lite.so` (GLES passed to the host).
- Firmware: the launchers fetch `Firmware Base.lfp`, `Language Pack.lf2` and `Language Pack EN.lf2` (archive.org `didj-leapsterexplorer-leappadexplorer/EnglishLeapsterExplorer/`, 1.4.11) into `system/portux/firmware`; the core installs the UBIFS root filesystem and the language packs (bzip2 tars) into `fw/lexplorer` at its next start. Without LanguagePack_en the firmware shows nothing (a "critical folder" check).
- Sound: the firmware's ALSA plugdmix needs SysV semaphores, which the engine lacks; the core writes a plug straight to the card instead. Without sound the menu waited for its voice and never took a tap.
- Tested 28.12.2026 on the VCS through the core's smoke host: fresh install from the three files, setup, menu, Jewel Train (Flash) and Ben 10 Ultimate Alien (native) to their menus. The launchers' fetch is untested.
- Art: no free picture exists (Commons has only the first Leapster; Openverse only photos of children): the console picture is cut from the LeapFrog Connect disc's welcome screen (archive.org `leapster-explorer`, `IMAGES/welcome_screen_bg.png`; copyrighted), Ben 10 Ultimate Alien's menu on its screen; the thumbnail is that picture on a dark green gradient, the background the menu itself.
- Snaps: WizzardSK/LeapFrog_-_Leapster_Explorer (28.12.2026), our own from the core's smoke host on the VCS (3000 frames, the most colourful frame from 900 on), 320x240, 34 of 41 site keys. Games with `CleanLaunch=1` in meta.inf (Toy Story 3, LeapSchool Reading, and Toy Story 3 for the LeapPad) start since libretro 320a9b4 (29.12.2026): AppManager loads them only while `/tmp/bam-wrapper` exists (BaseUtils::IsExternal; on the device it writes the file, exits and `/usr/bin/app` runs it), so the core writes it before the start. I Spy Spooky Mansion (Multi) has no `Device=` in meta.inf: the core goes by the PackageID's prefix since libretro 757d014 (LST3/MULT Leapster Explorer, LPAD LeapPad Explorer), snap 29.12. Letter Factory and Minnie Mouse Bow-tique (1st Playable's dslib engine) found no resource: dslib reads `game.rdt`'s name table after `lseek(fd, -4, SEEK_CUR)`, and the engine took the 32-bit offset as unsigned (4 GiB forward, the read hit EOF); fixed in libretro 7374af1, snaps 29.12. (Minnie's menu frames show black squares on some buttons, not looked into). Crayola Art Adventure has a snap since 29.12.

### LeapPad Explorer (formerly `lpad`)

- Source: the same item, the 59 packages marked `(LeapPad Explorer)` (`lpad_games` in generate.sh): Flash games (`loader.swf`), native books and games (`App.so`), video titles.
- Core `portux_libretro` (device `lpad`, libretro c9987aa..0ad8ef2, 28.12.2026): firmware 2.4.10, platform Madrid, 480x272. The core reads the package's meta.inf: `Device="LeapPadExplorer"` picks this device and the AppManager under `fw/lpad`, which starts the game directly. AppManager draws a frame (the package's `LPAD/<game>.png`, A8R8G8B8 with a transparent window at `buttonMap.json`'s x/y) with Pause/Home/Hint buttons; the 320x240 game goes under its window. Its LF1000 display driver shows one RGB layer, so the core finds the window by the frame's alpha and draws the game there, the frame over it (lf1000.c). Brio's kernel runs its timers on POSIX timers with an RT signal each, taken by one thread with sigwait (timer_create..timer_delete, rt_sigtimedwait in the engine).
- Firmware: the launchers fetch `FW Base.lfp` (its `firmware/sd/2ext4/3/rfs` is a GNU tar of the root filesystem), `Language Pack.lf2`, `Language Pack EN.lf2` and `Keyboard Widget.lf2` (`didj-leapsterexplorer-leappadexplorer/EnglishLeapPad1Explorer/`) into `system/portux/firmware/lpad`; the core installs them into `fw/lpad` (the widget into `LF/Bulk/ProgramFiles`, which AppManager's CriticalDoom.json requires; `/LF/doom` is its writable marker file). The EABI runtime is needed for native games. Video titles (`(Video)`, an App.so that only calls `CSystemData::FindWidget("MoviePlayerWidget")` and hands its VideoInfo.json over) need the movie player, `Video Player (XMV).lf2` from the same folder (folder `XMV`): the launchers fetch it too, the core installs it (also into an existing fw/lpad) and copies the firmware's installed apps beside the game, whose folder is all the game sees as ProgramFiles. The video plays on the YUV layer (libretro defc3cd, 29.12.2026): Sing-Along Read-Along tested on the VCS.
- Tested 28.12.2026 on the VCS through the core's smoke host: Jewel Train (Flash) to its menu inside the frame. Casey Cat Has a Hat (a native book) stops on a texture that fails to load after unmapped memory accesses (not yet understood; try it again after the GL thread fix below). T-Rex Rush loads its textures on a thread that never makes a GL context current (the device's GLES had one per process): with no host context there every glGenTextures gave 0 and the screen was white; such a thread gets a host context shared with the last one made current since libretro 2c5933f. Pixar Pals centres its 320x240 picture on the whole 480x272 surface: the core takes it from the centre when the margin left of it is black (5dd1af7). Snaps: all since 29.12.2026. The launchers' fetch is untested.
- Art: no free picture exists (Commons, Openverse): the console picture is the LeapPad drawing on the firmware's own connect screen (`var/screens/Madrid-Boot-StaticConnectScreen-01.png`; copyrighted), cut out, scaled 4x, turned to landscape (the D-pad on the left), Jewel Train in its frame on the screen; the thumbnail is that picture on a dark blue-purple gradient (the connect screen's colours), the background Jewel Train in its frame. Logo: "LeapPad Explorer" from a frame of LeapFrog's video in archive.org `leappad-explorer` (`Snapshot 631.png`), light grey on transparent, embedded in an SVG.

### LeapPad2 (formerly `lpad2`)

- Source: archive.org `leapster-explorer-cartridges` (86 cartridge dumps, one zip each holding the FAT32 volume labelled "Cartridge" as a `.bin`). `leap_carts.tsv` (platform, zip; read by `generate.sh` as `leap_cart`) gives each cartridge its platform by its package: the 13 PADS zips (Frozen in two versions) are this platform's: the LeapPad2 family's, which the Leapster and LeapPad Explorer refuse ("This cartridge is not supported on this platform"). Their meta.inf may still say `Device="LeapsterExplorer"` (Finding Dory): the core goes by the PADS prefix. The other cartridges are the Cartridges lists of `lexplorer` (46 LST3 + 18 MULT) and `lpad` (9 LPAD), since 30.12.2026: the same core path (the zip's `.bin`, unpacked into the cache, the cartridge's `lib/` as fallback), the platform's own firmware. Tested 30.12.2026 with the released core: Octonauts! (Multi) plays its intro video on the Leapster Explorer, Letters on the Loose shows its title on the LeapPad Explorer. One zip name has an accent (`livre animé`): keep the TSV in UTF-8.
- Core `portux_libretro` (device `lpad2`, libretro 76a49c5..02f5c1a, 30.12.2026): LF2000, platform VALENCIA, 480x272. The core takes the zip's `.bin` out into its cache, unpacks the game's folder as its package (`<cache>/lexplorer/<name>/<PackageID>`) and the cartridge's `lib/` beside it; a library the firmware has in neither /lib nor /usr/lib comes from there (Finding Dory's libCurricularTools.so). The Nexell EGL/GLES/VR5 libraries are the EABI runtime's glpass (`rootfs-eabi/didj/libopengles_lite.so`), so the runtime is needed. The firmware's critical folders (CriticalDoom.json: language packs, Keyboard/Camera/PhotoEditor/SneakPeek widgets, two Downloads packages) that no dumped set has are made empty by the core.
- Firmware: the launchers fetch only the Firmware Base `PAD2-0x00220004-001000.lfp` (archive.org `LF-Firmware-Collection`) into `system/portux/firmware/lpad2`; the core installs it into `fw/lpad2` at its next start.
- Tested 30.12.2026 on the VCS through the core's smoke host from a clean install with only that file: Finding Dory plays (sound), PJ Masks and Trolls reach their menus. The launchers' fetch is untested.
- Snaps: WizzardSK/LeapFrog_-_LeapPad2 (30.12.2026), our own from the core's smoke host on the VCS (9000 frames, the most colourful frame from 1800 on), 480x272 like the LeapPad Explorer's, 13 of 13 site keys. Paw Patrol Collection!'s bundle picker (two titles, drawn on DisplayMPI 2D layers without GL) showed since libretro a1f2a4c (30.12.2026): it waits with FBIO_WAITFORVSYNC as _IOW (6138776), draws into fb0's memory and pans fb1 to the same offset, so the LeapPad2's two RGB layers share one memory in the core.
- Art: the LeapPad Explorer's picture (the LeapPad drawing from the firmware's connect screen, which the LeapPad2 firmware has too; copyrighted) with PJ Masks' menu warped onto its screen; thumbnail on the same gradient, background PJ Masks' menu. Logo as text.

## Nokia Maemo - `maemo`

- Source: archive.org `maemo-fremantle-ovi` (a single tar of the Ovi Store mirror, `downloads.maemo.nokia.com/fremantle{,1.2}/ovi/*.deb`). The source is `archive:maemo-fremantle-ovi/maemo-fremantle-ovi.tar` (30.12.2026, no list file: the user's wish): `generate.sh` lists an `archive:*.tar` from archive.org's own listing of the tar (`download/<item>/<file>.tar/`, view_archive.php; reading 8 GB through the mount is no option), and archive.org serves single members (plain slashes work). `oh_games[maemo]` and `maemo_games` keep the 11 packages that show a picture in the core, shown under the file name: Angry Birds, Balloon Popper Free, Bounce, Cube (Offscreen), Galaga, PAC-MAN CE, Rock Paper Scissors, Seven Fortune, Siberdrome, SPB Brain Evolution, Zombie Markets Free. Offscreen Solitaire runs too but needs Nokia's closed liblocation, left out.
- Core `portux_libretro` (device 3, N900 mode for a `.deb`, 800x480): the package is unpacked into `<saves>/portux/cache/deb/`, the hildon .desktop's Exec (or its D-Bus service) runs on rootfs-eabi with the core's X11 and SDL shims and a session/system D-Bus in the engine. Qt games draw through Qt's X11 engine; several stop at a first dialog (Motion Gamer Pro's tips) and need a tap.
- Libraries: the core unpacks every `.deb` in `system/portux/firmware/maemo` into `firmware/fw/maemo` once. The games need about 280 packages (~330 MB): the SDK's and Extras' free packages (only on the Wayback Machine, repository.maemo.org is gone) and Qt 4.7.0 / Qt Mobility 1.0.2 of PR1.3. The 279 free ones are in our archive.org item `maemo-fremantle-free-libraries` (`maemo-fremantle-libs.zip`, the user's decision 30.12.2026), fetched by a `portux-maemo` row in `firmware.tsv` into `portux/firmware/maemo`. Qt 4.7.0, Qt Mobility and Nokia's closed libraries (liblocation) come from the N900's own firmware: a third `portux-maemo` row fetches PR1.3 (`RX-51_2009SE_20.2010.36-2_PR_COMBINED_MR0_ARM.bin`, 200 MB, archive.org `nokia_N900`) into `portux/firmware`, and the core (libretro e4781f0 + 6ef6253, 30.12.2026) stages `lib`, `usr/lib` and `opt` of its UBI rootfs into `fw/maemo` over the packages once (stamp `fw/maemo/.firmware`). Tested 30.12.2026 on the VCS with only the zip and the firmware: Balloon Popper, Cube and Siberdrome (libretro ca50c05: PulseAudio's PI mutexes) start; Zombie Markets opens a blank window (QML with a QGLWidget on X11, no GLES for X11 yet). The Community SSU's Qt 4.7.4 (Thumb-2) does not fit the rest (symbol lookup errors).
- Snaps: WizzardSK/Nokia_-_Maemo (30.12.2026), our own from the core's smoke host on the VCS (3000 frames, a few presses), 800x480 halved to 400x240, named by the package file without `.deb`.
- Art: Commons "Nokia N900-1.jpg" (Ilya Voyager, CC BY-SA 3.0), cut out of its white backdrop; the background Angry Birds on a dark blue gradient. Logo as text.

## Nokia N800 - `n800`

- Source: our archive.org item `maemo-diablo-n800-games` (31.12.2026, the user's decision): 19 game packages of the Maemo 4.1 Diablo Extras repository (from the Wayback Machine, repository.maemo.org is gone) that show a picture in the core, and the six data packages five of them need (anagramarama-data, -data-pt, cdogs-sdl-data, madbomber-data, smw-data-min, tworld-data). `generate.sh` lists the item's `*_armel.deb`, under the file name: Anagramarama, Barrage, Berusky, Biloba, Blob Wars, C-Dogs SDL, Crimson Fields, FloboPuyo, Fred, GNU Robbo, Hex-a-Hop, Kwarto, Mad Bomber, Othello, Pipepanic, Sopwith, Super Mario War, Tile World, Variations on Rockdodger.
- Core `portux_libretro`, the same N900 mode as `maemo` (the Diablo packages are hildon packages too) on the same libraries: `portux-n800` in `firmware.tsv` is the three `portux-maemo` rows plus the six data packages into `portux/firmware/maemo`, which the core unpacks with the others. The core also installs a game's `<package>-data*.deb` lying beside it (libretro 04a7111), for a mounted item.
- Tested 31.12.2026 on the VCS through the core's smoke host, all 47 Diablo game packages fetched from the Wayback Machine (2400 frames, a few presses), on the N900 libraries with the data packages: 19 showed a picture, 14 are listed. Left out: abuse (stops at its data dialog), formido (loading screen), maelstrom (small broken window), mmagnetic and mtetrinet (no game picture), and the 28 without a picture. A second run of the other 87 game packages of Diablo Extras (31.12.2026) added othello, smw-bin, sopwith, tworld and vor; simsu came out blank, wormux-data is truncated on the Wayback Machine.
- Snaps: WizzardSK/Nokia_-_N800 (31.12.2026), our own from that run, halved (400x240, 320x240 or 320x200 by the game's mode), named by the package file without `.deb`.
- Art: Commons "N800.png" (Troseph, CC BY-SA 3.0, already cut out), Mad Bomber on its screen; the thumbnail on a dark blue gradient, the background Mad Bomber's menu on it. Logo as text, like Maemo's.

## Nokia MeeGo - `meego`

- Core: portux_libretro (MeeGo Harmattan of the Nokia N9: the core sees a Harmattan package by its dependencies and runs it as `meego`).
- Source: archive.org `nokia-n-9-apps-package-meego`, one zip (`archive:...Nokia_N9_apps_package_meego.zip`, list Harmattan Games) whose folder `Nokia_N9_apps_package/Harmattan Games` holds the `.deb`s: `oh_games[meego]` keeps that folder's packages, `meego_drop` leaves out Doodlegod.deb and airattack.deb (broken in the zip itself, gzip CRC errors) and the non-games (dosbox, emumaster, fonts, themes, settings); 35 games, all listed (30.12.2026, the user's wish), not only the tested ones, under the file name (no list file, the user's wish). Tested to play: Angry Birds (touch through XInput 2), chro.mono, Numpty Physics. List MeeGo Repo: the folder `archive:maemomeegorepo/MeeGo 1.2 Harmattan/Games` (its `.deb`s but chessclock; SuperTux2 is a folder of two packages, left out), 13 games, some also in the first list.
- Firmware: `portux-meego` rows in `firmware.tsv`: the EABI runtime zip (its `rootfs-eabi/meego` holds the hard-float X11/SDL/GLES stand-ins) and the N9 firmware PR1.3 (`DFL61_HARMATTAN_40.2012.21-3_PR_LEGACY_001-OEM1-958_ARM.bin`, 1.2 GB, archive.org `dfl-61-harmattan-40.2012.21-3-pr-legacy-003-oem-1-958-arm`), which the core stages into `firmware/fw/meego` once (stamp `.firmware`).
- Snaps: WizzardSK/Nokia_-_MeeGo (30.12.2026), from the core's smoke host on the VCS, 800x480 halved to 400x240, named by the package file without `.deb`.
- Art: Commons "Blue Nokia N9.jpg" (Bytearray render, CC BY-SA 3.0), cut out of its wooden table as the convex hull of its blue body; the thumbnail on a dark blue gradient, the background Angry Birds' menu on it. Logo as text, like Maemo's.

## Sharp Zaurus - `zaurus`

- Source: archive.org `sharp-zaurus-collection` (`SharpZaurus.zip`, folder `ZaurusFeed`, 360 `.ipk`, mostly apps and libraries). `oh_games[zaurus]` and `zaurus_games` in generate.sh list its 25 games (Qtopia packages; bing, darkStar and sprint1x were dropped 1.1.2027: a port scanner, an HTML editor and a connection manager), under the file name, all of them, also those that do not run yet (31.12.2026, the user's wish: add the platform now and fix the games one by one).
- Core `portux_libretro` (device 0 with `MAGICEYES_DEVICE=zaurus`, set by the core for a Qtopia `.ipk`): the package is unpacked into the cache and its app runs with `-qws` (Qt/Embedded 2.3.2 as its own server) on a 640x480 framebuffer (the SL-C860's VGA screen, landscape), `/dev/ts` as the touch screen. libretro b986aab..9f16b0a (31.12.2026). Not in a core release yet.
- Firmware: `portux-zaurus` in `firmware.tsv` fetches Cacko 1.23 for the SL-C860 (archive.org `sharp-zaurus-sl-c-860-cacko-1.23`, 34 MB zip) as `portux/firmware/cacko123.zip`; the core stages its root (JFFS2 in `initrd.bin`), the default `/home` and `/var` tarballs and `/usr` (squashfs 2.1 `usr.bin`) into `firmware/fw/zaurus`.
- Tested 1.1.2027 on the VCS through the core's smoke host (libretro 6125791): 16 of the 25 show their game. libretro 5557463 runs packages in `opt/Qtopia` and an Exec that names a shell script (its last command); 6125791 sets `QWS_DISPLAY=LinuxFb:Vga:0`, because Sharp's Qt/Embedded repaints a window only when the server's DPI (from "Vga" in the display spec) equals the apps' 144 (Fifteen, Go, Minesweep and every other static app drew nothing). Still open: the Java apps (jcards, Rubik, SpaceMission, StrangeMazeN, TopGun: the launcher does not find the firmware's `/home/QtPalmtop/bin/evm`), Sokoban (needs `libstdc++-libc6.2-2.so.3`), xrick (needs libSDL), PrBoom (no menu entry, needs a WAD), Quake (no game data in the package). Touch has no visible effect yet.
- Snaps: WizzardSK/Sharp_-_Zaurus (31.12.2026, 13 more 1.1.2027), our own from those runs, 640x480 halved, named by the package file without `.ipk`.
- Art: Commons "Zaurus sl-c860.JPG" (Elvis, CC BY-SA 3.0), the SL-C860 with Qtopia on its screen, cut out of the wooden table; the thumbnail on a dark blue gradient, the background Snake's title on it. Logo as text.

## Samsung Orsay - `orsay`

- Source: archive.org `orsay-app-archive` (a backup of Samsung's Smart TV app store for the Orsay TVs, 2011-2015), `Games.zip` (2.9 GB, the top folder `Games/` stripped by the listing), one folder `<app ID>_<name>/<app ID>.zip` per app. 284 apps, most of them web apps (HTML/JS for the TV's browser); `orsay_games` in generate.sh keeps the 23 with a native `game.so` (checked 1.1.2027 by reading every app's zip), shown by the folder's name without the app ID. `Sports.zip` (same layout, 102 apps) is the second list with its 3 native ones (Pop Star Run off, Ostrich Fury, Cyberbike - Smart TV Edition); `Other.zip` has none (checked 1.1.2027). Education, Lifestyle, Information and Videos hold each app's store files beside a deflated app zip (7.7 GB together): all 1339 read through on the VCS 2.1.2027 (the inner zips streamed and inflated), the only native one is Unity Launcher 2013 (Information, a launcher, no game).
- Core `portux_libretro` (device 3 with `MAGICEYES_DEVICE=orsay`, set by the core for a zip holding `game.so` and `config.xml`), libretro b650d34..389d891 (1.1.2027): the app is unpacked into the cache and `orsayrun` (the EABI runtime's stand-in for Samsung's libmain "callgirl" loader) dlopens its `game.so` and calls `Game_Main`, on rootfs-eabi with the core's SDL shim (the Samsung SDL's `SDL_GLES_*`), wrappers for the unversioned `libSDL*.so` names, libpng 1.4 (the games were built against 1.4.1), the GPlayer pointer/gesture singletons, a TV-sized GL_EXTENSIONS and GLES 2 on the host. The 1920x1080 surface is shown box-averaged at 960x540. The pointer remote is the mouse (RetroPad A = Enter, B = Return, Select = Exit). In the core's libretro-latest release since 1.1.2027.
- Firmware: none; `portux-orsay` in `firmware.tsv` fetches the EABI runtime again when it lacks `pandora/orsayrun`.
- Tested 1.1.2027 on the VCS through the core's smoke host, all 23: play with sound Angry Birds, Family Band (all 3), Haunted Mine and Popstar 2 On Tour (these two Cyberbike games draw 1280x720 into the bottom left of the surface). Crash right after loading `game.so` (the apps bringing the 2013 libmain 55ab9824 or the 2014+ libmain 5839b215): Robbery Bob, Canimals (2), Smart Sports (2), Void Runner, Боевые Овцы, PartyTrivia; one still picture: Come on Baby (2), MONOPOLY, Cyberbike 2, Home Riders, Sweeper; faults in the game: Homerun Battle 3D, Extreme Hangman (2). Slow on the aarch64 Chromebook (Unicorn: ~12 fps, long loading).
- Snaps: WizzardSK/Samsung_-_Orsay (1.1.2027), our own, 640x360 from the smoke host's frames (the 720p games cropped), named by the app ID (the zip's name), 21 of 26 (2.1.2027 later: Home Riders, Battle Sheep, Void Runner (Unity; portux vd_vprintf + SHA-1/curl stand-ins, screen surface grows to the viewport), Robbery Bob (ES 1 emulated on its ES 2 context), Sweeper and PartyTrivia (Unity in game.so runs in resources/Data); missing Extreme Hangman x2, Smart Sports KR, MONOPOLY, Cyberbike 2; Come on Baby both after the app folder got its trailing slash, portux 0abfeb1; the 3 Sports games too; 2.1. later: Homerun Battle 3D, both Canimals and Smart Sports En after GLES 1 games got a GLES 1 context, portux 9fbb8fb).
- Art: Commons "Samsung UE65F9005STXXE front black 20130613.jpg" (Samsung Belgium, CC BY 2.0; a 2013 Orsay TV), cut out of its white backdrop, Angry Birds' title on its screen; the thumbnail on a dark blue gradient, the background that title on it. Logo as text.
