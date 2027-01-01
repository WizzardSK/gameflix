#!/bin/bash
shopt -s nocasematch;
# What the gamelist hides: bad dumps, hacks, demos, betas, extra disks...
hidden_re='\[(bios|a[0-9]{0,2}|b[0-9]{0,2}|c|f|h [^]]*|o ?.*|p ?.*|t ?.*|cr ?.*)\]|\((demo( [0-9]+)?|beta( [0-9]+)?|alpha( [0-9]+)?|(disk|side)( [2-9B-Z]).*|pre-release|aftermarket|alt|alternate|unl|channel|system|dlc)\)'
# ONLY=<platform> (update.sh's single-platform mode): only that platform's sources are mounted and listed.
platform_rows() { if [[ -n "$ONLY" ]]; then awk -F',' -v k="$ONLY" 'NR > 1 && $1 == k' platforms.csv; else tail -n +2 platforms.csv; fi; }
if [[ -n "$ONLY" ]] && ! awk -F',' -v k="$ONLY" 'NR > 1 && $1 == k {f=1} END {exit !f}' platforms.csv; then
  echo "generate.sh: no platform '$ONLY' in platforms.csv" >&2; exit 1
fi
urlenc() { local s="$1" out="" i c; for ((i=0;i<${#s};i++)); do c="${s:i:1}"; case "$c" in [a-zA-Z0-9._~/-]) out+="$c";; *) printf -v c '%%%02X' "'$c"; out+="$c";; esac; done; printf '%s' "$out"; }
declare -A sys thumb separator; sysorder=(); needsep=0; while IFS=',' read -r k v t; do if [[ -z "$k" ]]; then needsep=1; sepname="$v"; continue; fi; sys[$k]="$v"; thumb[$k]="$t"; sysorder+=("$k"); if [[ $needsep -eq 1 ]]; then separator[$k]="$sepname"; needsep=0; fi; done < <(tail -n +2 systems.csv)
declare -A sysroms; while IFS=';' read -r k rest; do [[ -z "$k" ]] && continue; sysroms[$k]+="$k;$rest;${thumb[$k]};${sys[$k]}"$'\n'; done < <(awk '{o="";i=1;n=length($0);while(i<=n){c=substr($0,i,1);if(c==","){o=o";";i++}else if(c=="\""){i++;while(i<=n){c=substr($0,i,1);if(c=="\""){if(substr($0,i+1,1)=="\""){o=o"\"";i+=2}else{i++;break}}else{o=o c;i++}}}else{o=o c;i++}};print o}' <(tail -n +2 platforms.csv ))
roms=(); for k in "${sysorder[@]}"; do [[ -n "$ONLY" && "$k" != "$ONLY" ]] && continue; while IFS= read -r line; do [[ -n "$line" ]] && roms+=("$line"); done <<< "${sysroms[$k]}"; done
mkdir -p ~/{gameflix,rom,gamelists,zip,zips,mount} ~/gamelists/{tic80,wasm4,lowresnx,pico8,voxatron,lutro,chailove,vaporspec,switch}
echo '<link rel="stylesheet" type="text/css" href="style.css" /><div id="filterBar"><input type="text" id="filterInput" placeholder="Filter..." style="width:100%;box-sizing:border-box"><input type="text" id="searchAll" placeholder="Search all systems..." style="width:100%;box-sizing:border-box;margin-top:4px"></div>' > ~/gameflix/systems.html
echo '<link rel="stylesheet" type="text/css" href="style.css" /><div id="topbar"><div id="navlinks"></div></div>' > ~/gameflix/main.html
echo "<link rel=\"icon\" type=\"image/png\" href=\"/favicon.png\"><title>gameflix</title><frameset border=0 cols='260, 100%'><frame name='menu' src='systems.html'><frame name='main' src='main.html'></frameset>" > ~/gameflix/index.html
for file in retroarch.sh retroarch.ps1 firmware.tsv webflix.ps1 style.css script.js platform.js launcher-help.js search.html; do cp $file ~/gameflix/$file; done
mkdir -p ~/gameflix/fonts && cp fonts/* ~/gameflix/fonts/
mkdir -p ~/gameflix/lua && cp lua/*.lua ~/gameflix/lua/ && awk -F'\t' '$3 != "" {print $1 "\t" $3}' webos.tsv > ~/gameflix/webos_opts.tsv && : > ~/gameflix/falcon_files.tsv
echo 'gameflix_lookup_src() { src=""; case "$1" in' > ~/gameflix/urls.sh
# Windows launcher data: KEY<TAB>core<TAB>ext<TAB>src (parsed by retroarch.ps1)
: > ~/gameflix/launch.tsv

# Mount IA items via rclone, then use ratarmount for zips
echo "=== MOUNTING IA ITEMS ==="
item_count=0
mount_start=$(date +%s)
mkdir -p ~/mount ~/dircache
cache=~/dircache
ia_ziplist="$PWD/scripts/ia_ziplist.py"  # authenticated HTTP fallback lister for archive:*.zip
mounted_file=$(mktemp)

# Mount each unique IA item once: archive:ni-roms -> ~/mount/ni-roms
while IFS= read -r path; do
  [[ "$path" != *:* || "$path" == https://* || "$path" == github:* || "$path" == tsv:* ]] && continue
  aftercolon="${path#*:}"; item="${aftercolon%%/*}"
  if ! grep -qx "$item" "$mounted_file" 2>/dev/null; then
    ((item_count++))
    mkdir -p ~/mount/"$item"
    rclone mount "archive:$item/" ~/mount/"$item" --daemon --no-checksum --no-modtime --attr-timeout 1000h --dir-cache-time 1000h --poll-interval 1000h --vfs-cache-mode minimal --allow-non-empty 2>/dev/null
    echo "$item" >> "$mounted_file"
    if ((item_count % 20 == 0)); then echo "Mounted $item_count items..."; fi
  fi
done < <(awk '{o="";i=1;n=length($0);while(i<=n){c=substr($0,i,1);if(c==","){o=o";";i++}else if(c=="\""){i++;while(i<=n){c=substr($0,i,1);if(c=="\""){if(substr($0,i+1,1)=="\""){o=o"\"";i+=2}else{i++;break}}else{o=o c;i++}}}else{o=o c;i++}};print o}' <(platform_rows) | cut -d';' -f2 | sort -u)
sleep 10
mount_end=$(date +%s)
echo "=== MOUNTING DONE: $item_count items in $((mount_end - mount_start))s ==="

# Pre-fetch directory listings
echo "=== PRE-FETCHING DIRECTORY LISTINGS ==="
prefetch_start=$(date +%s)
jobs_running=0
path_count=0
while IFS= read -r path; do
  h=$(echo -n "$path" | md5sum | cut -d' ' -f1)
  [ -s "$cache/$h.txt" ] && [ -e "$cache/$h.size" ] && continue
  (
    : > "$cache/$h.size"
    if [[ "$path" == github:* ]]; then
      # github:<owner>/<repo>@<tag>: the files of that release, each one game (RetroFW's repacked .opk), fetched from its download URL
      gh_spec="${path#github:}"
      curl -fsSL ${GITHUB_TOKEN:+-H "Authorization: Bearer $GITHUB_TOKEN"} "https://api.github.com/repos/${gh_spec%@*}/releases/tags/${gh_spec##*@}" |
        python3 -c 'import json,sys
for a in json.load(sys.stdin).get("assets", []): print(a["name"] + "\t" + str(a["size"]))' > "$cache/$h.gh" 2>/dev/null
      cut -f1 "$cache/$h.gh" > "$cache/$h.txt"; cp "$cache/$h.gh" "$cache/$h.size"; rm -f "$cache/$h.gh"
    elif [[ "$path" == tsv:* ]]; then
      # tsv:<file>: the list kept in the repo (entry, size, title; a "#src" line gives the download URL), the Atari Falcon Archive's game folders
      grep -v '^#' "${path#tsv:}" | cut -f1 > "$cache/$h.txt"; grep -v '^#' "${path#tsv:}" | cut -f1,2 > "$cache/$h.size"
    elif [[ "$path" == https://* ]]; then
      url="${path%%#*}"; subdir="${path#*#}"; [ "$subdir" = "$path" ] && subdir=""
      tmp=$(mktemp); wget -q "$url" -O "$tmp"
      # awk in the C locale throughout: zips name files in CP437 as often as in UTF-8, and in a UTF-8 locale those names were invalid multibyte data
      unzip -l "$tmp" 2>/dev/null | LC_ALL=C awk -v sz="$cache/$h.size" '$2 ~ /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/ && $3 ~ /^[0-9]{2}:[0-9]{2}$/ {match($0,/^ *[0-9]+ +[0-9-]+ +[0-9:]+ +/); name=substr($0,RLENGTH+1); sub(/^[a-z0-9_]+\//, "", name); print name; print name "\t" $1 > sz}' > "$cache/$h.txt"
      rm -f "$tmp"
    elif [[ "$path" == archive:*.tar ]]; then
      # archive:<item>/<file>.tar: the members from archive.org's own listing of the tar (Maemo's Ovi Store mirror, 8 GB: no reading it through the mount)
      ap="${path#archive:}"; curl -fsSL "https://archive.org/download/$ap/" 2>/dev/null | python3 -c 'import html,re,sys
for m,s in re.findall(r"<a href=\"[^\"]*\">([^<]+)</a><td><td>[^<]*<td id=\"size\">(\d+)", sys.stdin.read()): print(html.unescape(m) + "\t" + s)' > "$cache/$h.ta"
      cut -f1 "$cache/$h.ta" > "$cache/$h.txt"; cp "$cache/$h.ta" "$cache/$h.size"; rm -f "$cache/$h.ta"
    elif [[ "$path" == *:* ]]; then
      aftercolon="${path#*:}"
      localpath="$HOME/mount/$aftercolon"
      if [[ "$localpath" == *.zip ]]; then
        zb="${localpath##*/}"; zb="${zb%.zip}"   # a zip of one folder named as the zip (LeapFrog Didj set): that folder is the prefix too
        unzip -l "$localpath" 2>/dev/null | LC_ALL=C awk -v px="$cache/$h.prefix" -v sz="$cache/$h.size" -v zb="$zb/" '$2 ~ /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/ && $3 ~ /^[0-9]{2}:[0-9]{2}$/ {match($0,/^ *[0-9]+ +[0-9-]+ +[0-9:]+ +/); name=substr($0,RLENGTH+1); if (!seen) { seen=1; if (index(name,zb)==1) { print zb > px } else if (match(name,/^[a-z0-9_]+\//)) { print substr(name,RSTART,RLENGTH) > px } else { print "" > px } } if (index(name,zb)==1) name=substr(name,length(zb)+1); else sub(/^[a-z0-9_]+\//, "", name); if (name == "") next; print name; print name "\t" $1 > sz}' > "$cache/$h.txt"
        # Mounted listing came back empty (IA intermittently errors on the rclone mount for large restricted zips) -> read the ZIP central directory
        if [[ ! -s "$cache/$h.txt" && "$path" == archive:* ]]; then
          python3 "$ia_ziplist" "$path" "$cache/$h.txt" "$cache/$h.prefix" 2>/dev/null || true
        fi
      else
        zipcount=$(find "$localpath" -maxdepth 1 -name "*.zip" 2>/dev/null | wc -l)
        # the item's other files: a lone zip beside the games (ChihiroNetboot's "Chihiro BIOS.zip") is not a bundle of them
        othercount=$(find "$localpath" -maxdepth 1 -type f ! -name "*.zip" ! -name "__ia_thumb.jpg" ! -name "*_files.xml" ! -name "*_meta.xml" ! -name "*_reviews.xml" ! -name "*_meta.sqlite" ! -name "*_archive.torrent" 2>/dev/null | wc -l)
        if [ "$zipcount" -eq 1 ] && [ "$othercount" -eq 0 ]; then
          # single bundled zip — list its contents
          zipfile=$(find "$localpath" -maxdepth 1 -name "*.zip" 2>/dev/null | head -1)
          unzip -l "$zipfile" 2>/dev/null | LC_ALL=C awk -v px="$cache/$h.prefix" -v sz="$cache/$h.size" '$2 ~ /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/ && $3 ~ /^[0-9]{2}:[0-9]{2}$/ {match($0,/^ *[0-9]+ +[0-9-]+ +[0-9:]+ +/); name=substr($0,RLENGTH+1); if (!seen) { seen=1; if (match(name,/^[a-z0-9_]+\//)) { print substr(name,RSTART,RLENGTH) > px } else { print "" > px } } sub(/^[a-z0-9_]+\//, "", name); print name; print name "\t" $1 > sz}' > "$cache/$h.txt"
          echo "$path/$(basename "$zipfile")" > "$cache/$h.path"
        else
          # directory of files (each file = one ROM, even if many .zip files), without the files archive.org adds to an item
          ls -p "$localpath" 2>/dev/null | grep -viE '^__ia_thumb\.jpg$|_(files|meta|reviews)\.xml$|_meta\.sqlite$|_archive\.torrent$|\.(jpe?g|png|gif)$| BIOS\.zip$| \[(BIOS|Cache)\]\.zip$|^(media|history|launchbox|![a-z]+)/$' | sed 's|/$||' > "$cache/$h.txt"
          # the size of each: a file's from the listing, a folder's (a CHD set's entry, an Atari VCS package) summed by du
          find "$localpath" -mindepth 1 -maxdepth 1 -type f -printf '%f\t%s\n' 2>/dev/null >> "$cache/$h.size"
          while IFS= read -r d; do
            [[ -d "$localpath/$d" ]] && printf '%s\t%s\n' "$d" "$(du -sb "$localpath/$d" 2>/dev/null | cut -f1)" >> "$cache/$h.size"
          done < "$cache/$h.txt"
          # an empty file is no game (eXoDOS's !polish has 128 empty zips)
          awk -F'\t' '$2 == "0" {print $1}' "$cache/$h.size" > "$cache/$h.zero"
          if [[ -s "$cache/$h.zero" ]]; then
            grep -vxF -f "$cache/$h.zero" "$cache/$h.txt" > "$cache/$h.txt.tmp"; mv -f "$cache/$h.txt.tmp" "$cache/$h.txt"
          fi
          rm -f "$cache/$h.zero"
        fi
      fi
    else
      ls "$HOME/$path" 2>/dev/null > "$cache/$h.txt" || true
      find "$HOME/$path" -mindepth 1 -maxdepth 1 -type f -printf '%f\t%s\n' 2>/dev/null > "$cache/$h.size" || true
    fi
  ) &
  ((jobs_running++))
  ((path_count++))
  if ((path_count % 50 == 0)); then echo "Processing path $path_count..."; fi
  if ((jobs_running >= 20)); then wait -n; ((jobs_running--)); fi
done < <(awk '{o="";i=1;n=length($0);while(i<=n){c=substr($0,i,1);if(c==","){o=o";";i++}else if(c=="\""){i++;while(i<=n){c=substr($0,i,1);if(c=="\""){if(substr($0,i+1,1)=="\""){o=o"\"";i+=2}else{i++;break}}else{o=o c;i++}}}else{o=o c;i++}};print o}' <(platform_rows) | cut -d';' -f2 | sort -u)
wait
prefetch_end=$(date +%s)
echo "=== PRE-FETCH DONE: $path_count paths in $((prefetch_end - prefetch_start))s ==="

# Fetch MAME software list display names — short ROM names (e.g. "mslug") -> "Metal Slug (NGM-201 ~ NGH-201)"
echo "=== FETCHING MAME SOFTLIST NAMES ==="
mame_names_dir=~/dircache/mame-names
mkdir -p "$mame_names_dir"
mame_fetch_start=$(date +%s)
mame_jobs=0
while IFS= read -r softlist; do
  [[ -z "$softlist" ]] && continue
  cached="$mame_names_dir/$softlist.tsv"
  # a list fetched within the month is kept; an empty one (a failed fetch: tiki100 had no names for months) is tried again
  [ -s "$cached" ] && [ -z "$(find "$cached" -mtime +30)" ] && continue
  (
    src=""
    if [ -s "/usr/share/games/mame/hash/$softlist.xml" ]; then
      src="/usr/share/games/mame/hash/$softlist.xml"
    else
      tmp=$(mktemp)
      if curl -fsSL "https://raw.githubusercontent.com/mamedev/mame/master/hash/$softlist.xml" -o "$tmp" 2>/dev/null && [ -s "$tmp" ]; then
        src="$tmp"
      fi
    fi
    if [ -n "$src" ]; then
      awk '
        /<software name=/ { if (match($0, /name="([^"]+)"/, a)) name=a[1] }
        /<description>/ {
          if (match($0, /<description>([^<]+)<\/description>/, a) && name && a[1]) print name "\t" a[1]
          name=""
        }
      ' "$src" > "$cached"
    else
      : > "$cached"  # mark as tried so we don't retry
    fi
    [[ "$src" == /tmp/* ]] && rm -f "$src"
  ) &
  ((mame_jobs++))
  if ((mame_jobs >= 20)); then wait -n; ((mame_jobs--)); fi
done < <(awk -F',' -v k="$ONLY" '(k == "" || $1 == k) && ($2 ~ /^archive:mame-sl\// || $2 ~ /^archive:mame-software-list-chds-2\//) { n=$2; sub(/.*\//, "", n); sub(/\.zip$/, "", n); print n }' platforms.csv | sort -u)

# Fetch MAME arcade listxml (~19 MB zip → 322 MB XML, 50k <machine> entries)
arcade_mame_cache="$mame_names_dir/arcade-mame.tsv"
# Devices and BIOS sets (model1io, hd44780, ...) sit beside the games in some arcade folders; they are left out of the lists.
arcade_mame_nogame="$mame_names_dir/arcade-mame-nogame.txt"
# Clone -> parent set, for the snap of a clone that has none of its own
arcade_mame_parent="$mame_names_dir/arcade-mame-parent.txt"
if [ ! -e "$arcade_mame_cache" ] || [ ! -e "$arcade_mame_nogame" ] || [ ! -e "$arcade_mame_parent" ]; then
  (
    mame_tag=$(curl -sIL "https://github.com/mamedev/mame/releases/latest" 2>/dev/null | awk 'tolower($1)=="location:" { sub(/\r$/,""); n=split($2,p,"/"); print p[n] }' | tail -1)
    if [[ -n "$mame_tag" ]]; then
      mame_ver="${mame_tag#mame}"
      tmpzip=$(mktemp --suffix=.zip)
      if curl -fsSL -o "$tmpzip" "https://github.com/mamedev/mame/releases/download/$mame_tag/${mame_tag}lx.zip" && [ -s "$tmpzip" ]; then
        unzip -p "$tmpzip" "mame${mame_ver}.xml" 2>/dev/null | awk -v nogame="$arcade_mame_nogame" -v parent="$arcade_mame_parent" '
          /<machine name=/ { if (match($0, /name="([^"]+)"/, a)) name=a[1]; if (/isdevice="yes"|isbios="yes"/) print name > nogame; if (match($0, /cloneof="([^"]+)"/, c)) print name "\t" c[1] > parent }
          /<description>/ { if (match($0, /<description>([^<]+)<\/description>/, a) && name && a[1]) print name "\t" a[1]; name="" }
        ' > "$arcade_mame_cache"
      else
        : > "$arcade_mame_cache"
      fi
      rm -f "$tmpzip"
    else
      : > "$arcade_mame_cache"
    fi
    touch "$arcade_mame_nogame" "$arcade_mame_parent"
  ) &
fi

# Fetch FBNeo arcade dat (~14 MB, 8k <game> entries)
arcade_fbneo_cache="$mame_names_dir/arcade-fbneo.tsv"
if [ ! -e "$arcade_fbneo_cache" ]; then
  (
    tmpdat=$(mktemp)
    if curl -fsSL -o "$tmpdat" "https://raw.githubusercontent.com/libretro/FBNeo/master/dats/FinalBurn%20Neo%20(ClrMame%20Pro%20XML%2C%20Arcade%20only).dat" && [ -s "$tmpdat" ]; then
      awk '
        /<game name=/ { if (match($0, /name="([^"]+)"/, a)) name=a[1] }
        /<description>/ { if (match($0, /<description>([^<]+)<\/description>/, a) && name && a[1]) print name "\t" a[1]; name="" }
      ' "$tmpdat" > "$arcade_fbneo_cache"
    else
      : > "$arcade_fbneo_cache"
    fi
    rm -f "$tmpdat"
  ) &
fi

wait
declare -A mame_name
for tsv in "$mame_names_dir"/*.tsv; do
  [ -s "$tsv" ] || continue
  softlist=$(basename "$tsv" .tsv)
  while IFS=$'\t' read -r sn desc; do
    [[ -n "$sn" ]] && mame_name["$softlist:$sn"]="$desc"
  done < "$tsv"
done
declare -A mame_nogame
while IFS= read -r sn; do [[ -n "$sn" ]] && mame_nogame["$sn"]=1; done < "$arcade_mame_nogame"
declare -A mame_parent
while IFS=$'\t' read -r sn par; do [[ -n "$sn" ]] && mame_parent["$sn"]="$par"; done < "$arcade_mame_parent"
# Sets MAME no longer has, by the set whose snap they take (Magical Truck Adventure's old bad dump, in the Model 3 list)
mame_parent[mgtrkbad]=magtruck
# Sets MAME renamed since an older list's version, from progettosnaps' renameSET (scripts/gen_mame_renames.py)
declare -A mame_ren
rs=$(curl -fsSL https://www.progettosnaps.net/renameset/ 2>/dev/null | grep -o 'pS_renameSET_[0-9]*\.zip' | head -1); rt=$(mktemp)
[[ -n "$rs" ]] && curl -fsSL -o "$rt" "https://www.progettosnaps.net/download/?tipo=renameset&file=$rs" 2>/dev/null
while IFS=$'\t' read -r fo sn now; do [[ -n "$sn" ]] && mame_ren["$fo:$sn"]="$now"; done < <(unzip -p "$rt" allMAMErenamed.txt 2>/dev/null | python3 scripts/gen_mame_renames.py /dev/stdin); rm -f "$rt"

# Sega Lindbergh and Chihiro: MAME emulates neither
game_key() { local s="$1"; s="${s%% (*}"; s="${s%% [*}"; s=" ${s,,} "; s="${s// iii / 3 }"; s="${s// ii / 2 }"; s="${s// iv / 4 }"; s="${s//&/and}"; REPLY="${s//[^a-z0-9]/}"; }
declare -A mame_snap mame_by_key
# The MAME repo's snap names, from the GitHub API
gh_auth=()
[[ -n "${GITHUB_TOKEN:-}" ]] && gh_auth=(-H "Authorization: Bearer $GITHUB_TOKEN")
for try in 1 2 3; do
  mame_snap_list=$(curl -fsSL "${gh_auth[@]}" "https://api.github.com/repos/WizzardSK/MAME/git/trees/master:Named_Snaps" | grep -o '"path": *"[a-z0-9_]*\.png"' | sed 's/.*"path": *"//; s/\.png"$//')
  [[ -n "$mame_snap_list" ]] && break
  sleep 30
done
if [[ -z "$mame_snap_list" ]]; then
  echo "=== MAME SNAPS: the list of the MAME repo's snaps could not be fetched; stopping ===" >&2
  exit 1
fi
while IFS= read -r sn; do mame_snap["$sn"]=1; done <<< "$mame_snap_list"
for k in "${!mame_name[@]}"; do
  [[ "$k" == arcade-mame:* ]] || continue
  sn="${k#arcade-mame:}"
  [[ -n "${mame_snap[$sn]}" ]] || continue
  desc="${mame_name[$k]}"
  IFS='/' read -ra parts <<< "${desc%% (*}"
  for part in "${parts[@]}"; do
    game_key "$part"
    [[ -n "$REPLY" && -z "${mame_by_key[$REPLY]}" ]] && mame_by_key[$REPLY]="$sn"
  done
done
# Lindbergh games MAME has no set for (or names otherwise), with snaps in the MAME repo under lindbergh_* names
for a in harleydavidsonkingoftheroad=lindbergh_harley virtuafighter5finalshowdown=lindbergh_vf5fs initialdarcadestage4=initiad4 \
         initialdarcadestage5=lindbergh_id5 rtunedultimatestreetracing=lindbergh_rtuned seganetworkcasinoclub=lindbergh_casino \
         networktaisenquizanswerxanswer=lindbergh_quiz networktaisenquizanswerxanswerlive=lindbergh_quizlive \
         seganetworktaisenmahjongmj4=lindbergh_mj4 seganetworktaisenmahjongmj4evolution=lindbergh_mj4; do
  k="${a%%=*}"; sn="${a#*=}"
  [[ -n "${mame_snap[$sn]}" && -z "${mame_by_key[$k]}" ]] && mame_by_key[$k]="$sn"
done
echo "=== MAME SNAPS: ${#mame_snap[@]} short names, ${#mame_by_key[@]} titles ==="
mame_snap_of() {
  local title="$1" key k rest part
  for part in "$title" "${title#* - }"; do
    game_key "$part"; key="$REPLY"
    REPLY="${mame_by_key[$key]}"
    [[ -n "$REPLY" ]] && return
  done
  game_key "$title"; key="$REPLY"
  REPLY=""
  [[ ${#key} -lt 6 ]] && return
  # a title that starts the other, by a few letters that are not a number (Initial D Arcade Stage 4 is not Initial D Arcade Stage)
  for k in "${!mame_by_key[@]}"; do
    rest=""
    if [[ "$key" == "$k"* && ${#k} -ge 6 ]]; then rest="${key#"$k"}"; elif [[ "$k" == "$key"* ]]; then rest="${k#"$key"}"; else continue; fi
    if [[ -n "$rest" && ${#rest} -le 8 && "$rest" != [0-9]* ]]; then
      REPLY="${mame_by_key[$k]}"; return
    fi
  done
}
# VGMPlay soundtracks without a MAME snap of their own: their game's snap, in that system's repo or the MAME set's (scripts/vgmplay_snaps.py on the deployed pages)
declare -A vgm_snap
if [[ -z "$ONLY" || "$ONLY" == vgmplay ]]; then
  vt=$(mktemp); python3 scripts/vgmplay_snaps.py https://wizzardsk.github.io "$vt" >&2
  while IFS=$'\t' read -r vn vs; do [[ -n "$vs" ]] && vgm_snap["$vn"]="$vs"; done < "$vt"; rm -f "$vt"
fi
# GPH handhelds from the openhandhelds mirror (one zip of the whole site): the games are the zips under each device's freeware categories.
declare -A oh_games=(
  [gp2x]='dl.openhandhelds.org/gp2x/uploads/Home/gp2x - Games/Games - Freeware/'
  [wiz]='dl.openhandhelds.org/wiz/uploads/Home/WIZ - Games/Games - Freeware/'
  [caanoo]='dl.openhandhelds.org/caanoo/uploads/Home/Caanoo - Games/Games - Freeware/'
  [dingoo]='dl.openhandhelds.org/dingoo/uploads/Home/Dingoo - Games/Games - Freeware/'
  [miyoo]='Miyoo/Google Drive Backup/'
  [maemo]='maemo-fremantle-ovi/mirror/downloads.maemo.nokia.com/'
  [meego]='Nokia_N9_apps_package/Harmattan Games/'
  [zaurus]='ZaurusFeed/'
)
# Miyoo (MiyooCFW): the collection's Emulators and Other Ports folders are mostly emulators and tools
# Maemo: the Ovi Store packages that show a picture in portux_libretro; MeeGo: every Harmattan game package but the broken ones and the apps
maemo_games='^(fremantle1\.2/ovi/(angrybirds_1_4_2|balloonpopperfree_1\.0\.0|bounce_1\.0\.1|galaga_1\.0\.1|pacmance_1_0_5|rockpaperscissors-free_1\.16\.0-1|seven7fortune_0_2_2|siberdrome_1_0_2|zombiemarketsfree_1_1_0)|fremantle/ovi/(offscr-cube_1\.0\.0|spbbrainevolution_2\.1\.3644))_armel\.deb$'
meego_games='^[^/]+\.deb$'
meego_drop='^(Doodlegod|airattack|dosbox|emumaster|font_manager|ios7theme|meegotouchhome|nokia-drive-enabler|chessclock)'
# Sharp Zaurus: the games of the collection's Qtopia packages
zaurus_games='^(Non-IPKs/5500CD/Applications/qpe-(go|mindbreaker|minesweep|qasteroids|snake|wordgame)_[^/]*|(atomic|jcards|opie-tetrix|pdamaze|prboom|puzz-le|qpe-eloadrunner|qpe-fifteen|qpe-mightycharms|qpe-quake|raycast|Rubik|same|shufflewords|sokoban|SpaceMission|StrangeMazeN|TopGun|xrick)_[^/]*)\.ipk$'
# Samsung Orsay: the TV apps with a native game.so (the rest are web apps); the zip's top folder Games/ is stripped
orsay_games='^(14110309018|141299000098|141299000103|141299000104|14110310018|14110310019|14110310020|14110310022|14110310023|141299000057|141399000040|141399000051|141399000052|141399000057|141399000058|141399000097|141399000100|141399000129|141399000147|141399000148|141399000149|3201410000236|3201410000326|3201501001081|3201503001512|3201606009855)_[^/]+/[0-9]+\.zip$'
miyoo_games='^(Emulators/(asciiportal_20190303|digger_20190303|liero_20190320|mrdrillux_20190303|pang_20190327|rott_20190321|tombstone_20190313|wolf3d_20190222)|Other Ports/(cavestory_nomusic|evilaustralians|hocoslamfy|opentyrian_gameblabla))\.zip$'
# Pandora games from the openhandhelds mirror: every .pnd and .zip of its games folder
pandora_oh_re='^dl\.openhandhelds\.org/pandora/uploads/Home/Pandora - Games/.*\.(pnd|zip)$'
# 0 when $2 (a line of the listing) is one of platform $1's games
oh_game() {
  local pre="${oh_games[$1]}" rest
  [[ "$2" == "$pre"* ]] || return 1
  rest="${2#"$pre"}"
  [[ "$1" == maemo ]] && { [[ "$rest" =~ $maemo_games ]]; return; }
  [[ "$1" == zaurus ]] && { [[ "$rest" =~ $zaurus_games ]]; return; }
  [[ "$1" == meego ]] && { [[ "$rest" =~ $meego_games && ! "$rest" =~ $meego_drop ]]; return; }
  [[ "$1" != miyoo || "$rest" =~ $miyoo_games ]] || return 1
  [[ "$rest" =~ ^[^/]+/[^/]+\.zip$ ]]
}
# GCW Zero (OpenDingux): the RG350 item is mostly emulators; its games are these .opk, the ones that show a picture in portux_libretro
gcw0_games='^(apricots|Biniax2|blockrage|CaveStory|freedink|oda_freedoom|opentyrian_r1055|puzzletube|SameGoo|SDLQuake2|snowman|spout|supertux)\.opk$'
# Onion's Ports Collection (Miyoo Mini): the .7z ports that show a picture in portux_libretro
miyoomini_onion='^(Diablo\.-\.Shareware\.devilutionX|Exhumed\.-\.Demo\.PCExhumed|Hocoslamfy|Hydra\.Castle\.Labyrinth|Man20s|OpenTyrian|Powder)\.7z$'
# RetroFW's repacked .opk that show a picture in the core
rs90_games='\.opk$'
# Leapster Explorer: the item's packages for the Leapster Explorer (and the Multi one), not those for the LeapPad Explorer
lexplorer_games='\((Leapster Explorer|Multi)\).*\.tar$'
# Finding Dory is a PADS package: the Leapster Explorer says it is not supported there
lexplorer_drop='^Finding Dory '
# LeapPad Explorer: the same item's packages for the LeapPad Explorer (480x272)
lpad_games='\(LeapPad Explorer\).*\.tar$'
# LeapPad2: the cartridge dumps whose package is PADS (the LeapPad2 family's; the Leapster and LeapPad Explorer refuse them)
ste_re='\[STE\]|\(STE\)|\(STe\)'
falcon_re='\[Falcon\]|\(Falcon\)'; tt_re='\[TT\]'
# Atari ST family: a list of atariste or falcon with an Atari ST source takes its entries marked for that machine, the atarist list with that source leaves them out
declare -A st_pick st_drop
while IFS=, read -r p1 p2 p3 _; do
  re=""
  case "$p1" in
    atariste) re="$ste_re" ;;
    falcon) if [[ "$p2" == archive:tosec-main/Atari/ST/* && "$p2" != */Collections/* ]]; then if [[ "$p3" == TT* ]]; then re="$tt_re"; else re="$falcon_re"; fi; fi ;;
  esac
  [[ -n "$re" ]] && { st_pick["$p1;$p3"]="$re"; st_drop[$p2]="${st_drop[$p2]:+${st_drop[$p2]}|}$re"; }
done < platforms.csv
# tsv: lists: the entries' titles (third column of the list's file)
declare -A tsv_name
for f in $(grep -o "tsv:[^,]*" platforms.csv | cut -c5- | sort -u); do [[ -f "$f" ]] || continue
  while IFS=$'\t' read -r e z t; do [[ -n "$e" && "$e" != '#'* ]] && tsv_name[$f:$e]="$t"; done < "$f"
done
# Oric-1: the entries of TOSEC's Oric-1 & Atmos lists made for the Oric-1
oric1_games='Oric-1'
# FunKey S: the games and game engines among the FunKey wiki's .opk (all versions, our archive.org copy), also those that need the original game's data
funkey_games='^(Bibi|Cannon[Bb]all([-_][^.]*)?|Cannonball_v0\.3_funkey-s|Cave_Story-V1|Commander-[^.]*|Crafti-V1|Dinothawr-V[12]|Divi-Dead|Doom|Ganbare-Natuskian|Heboris_funkey-s|PrBoom[-_][^.]*|Quake_II-V1|Quake_funkey-s|TyrQuake-V[23]|Tyrquake_v0\.61_funkey-s|TriSpace-V[12]|VVVVVV(-V2)?|Wolfenstein_3D|Worship_Vector|XRick-V1)\.opk$'
# webOS: the app catalog's PDK games that show a picture in the core, with their titles and options (webos.tsv: file, title, the options file's lines |-separated)
declare -A webos_name
while IFS=$'\t' read -r f t _; do [[ -n "$f" ]] && webos_name[$f]="$t"; done < webos.tsv
retrofw_games='^(biniax2|blockrage|cannonfodder|coppergreen|gianasreturn|lastmission|ns-shaft|powder|syobon|vorton|westernbar|worshipvector|zelda_nq)\.opk$'
mame_fetch_end=$(date +%s)
echo "=== MAME SOFTLIST NAMES DONE: ${#mame_name[@]} entries in $((mame_fetch_end - mame_fetch_start))s ==="

# Each platform page links its logo back to its section of main.html (gfGroup)
group="Fantasy & ports"
# ONLY=<key> lists no section before the platform: take the last header above it
if [[ -n "$ONLY" ]]; then for k in "${sysorder[@]}"; do [[ -n "${separator[$k]}" ]] && group="${separator[$k]}"; [[ "$k" == "$ONLY" ]] && break; done; fi
platform_head() { printf '<script>var gfGroup = "%s";</script><script src="platform.js"></script>\n' "$group"; }
# fileNames entries are JS string literals: escape backslashes and double quotes
jsstr() { local s="${1//\\/\\\\}"; printf '%s' "${s//\"/\\\"}"; }
echo "<b>Fantasy & ports</b><br />" >> ~/gameflix/systems.html; echo "<h3 id=\"Fantasy &amp; ports\" class=\"section-header\" style=\"width:100%\">Fantasy & ports</h3>" >> ~/gameflix/main.html

# TIC-80 - all categories fetched in parallel
pocet=0; echo "TIC-80"; platform_head > ~/gameflix/TIC-80.html; ((platforms++))
echo "<gameList>" > ~/gamelists/tic80/gamelist.xml
# tic80.com serves a cart at /cart/<hash>/<anything>.tic
echo "*\"/TIC-80/\"*) core=\"tic80_libretro\"; src=\"https://tic80.com/cart/\";;" >> ~/gameflix/retroarch.sh
printf '/TIC-80/\ttic80_libretro\t\thttps://tic80.com/cart/\n' >> ~/gameflix/launch.tsv
tic_cache=~/tic_cache; mkdir -p "$tic_cache"
for tic_cat in Games Tech Tools Music WIP Demoscene Livecoding; do
  curl -s "https://tic80.com/api?fn=dir&path=play/$tic_cat" > "$tic_cache/$tic_cat" &
done; wait
for tic_cat in Games Tech Tools Music WIP Demoscene Livecoding; do
  data=$(<"$tic_cache/$tic_cat")
  cat_count=$(echo "$data" | grep -o 'filename' | wc -l)
  [[ $cat_count -eq 0 ]] && continue
  pocet=$((pocet+cat_count)); total=$((total+cat_count))
  echo -e "<h3 id=\"$tic_cat\" class=\"section-header\">$tic_cat</h3>\n<script>bgImage(\"tic80\")\nfileNames = [" >> ~/gameflix/TIC-80.html
  echo "$data" | sed 's/},/}\n/g' | awk '
    match($0, /id *= *([0-9]+)/, a) && match($0, /hash *= *"([a-f0-9]+)"/, b) && match($0, /name *= *"([^"]+)"/, c) && match($0, /filename *= *"([^"]+)"/, d) {
      sub(/\.tic$/, "", c[1]); gsub(/[\t\r\n]/, " ", c[1]); print a[1] "\t" b[1] "\t" c[1] "\t" d[1]
    }' | sort -nr -k1,1 | awk '{ print "\"" $0 "\"," }' >> ~/gameflix/TIC-80.html
  printf ']; generateTicLinks("roms/TIC-80", "TIC-80");</script>\n' >> ~/gameflix/TIC-80.html
done
echo "<script src=\"script.js\"></script>" >> ~/gameflix/TIC-80.html
echo "<figure><a href='TIC-80.html'><img src='https://raw.githubusercontent.com/WizzardSK/gameflix/master/art/thumbs/tic80.jpg'><figcaption>TIC-80</figcaption></a>$pocet</figure>" >> ~/gameflix/main.html
echo "<a href=\"TIC-80.html\" target=\"main\">TIC-80</a> <small>$pocet</small><br />" >> ~/gameflix/systems.html
echo "<game><path>./surf.tic</path><name>TIC-80 surf</name><image>./tic80.png</image></game></gameList>" >> ~/gamelists/tic80/gamelist.xml

# LowresNX - categories with section headers
pocet=0; echo "LowresNX"; platform_head > ~/gameflix/LowresNX.html; ((platforms++))
echo "*\"LowresNX/\"*) core=\"lowresnx_libretro\";;" >> ~/gameflix/retroarch.sh
printf 'LowresNX/\tlowresnx_libretro\t\t\n' >> ~/gameflix/launch.tsv
declare -A lrnx_names=([game]=Games [art]=Art [tool]=Tools [example]=Examples)
section_open=0
{
  echo "<gameList>"
  while IFS=$'\t' read -r id rest; do
    if [[ "$id" == "---" ]]; then
      if [[ $section_open -eq 1 ]]; then
        printf ']; generateLrNXLinks("roms/LowresNX", "LowresNX");</script>\n' >> ~/gameflix/LowresNX.html
      fi
      section_name="${lrnx_names[$rest]:-$rest}"
      echo -e "<h3 id=\"$section_name\" class=\"section-header\">$section_name</h3>\n<script>bgImage(\"lowresnx\")\nfileNames = [" >> ~/gameflix/LowresNX.html
      section_open=1; continue
    fi
    IFS=$'\t' read -r name picture cart <<< "$rest"
    if [[ -n "$cart" && -n "$picture" ]]; then
      echo "\"$(jsstr "$cart")\t$(jsstr "$picture")\t$(jsstr "$name")\t$id\"," >> ~/gameflix/LowresNX.html
      ((pocet++)); ((total++))
    fi
    echo "<game><path>./${cart}</path><name>${name}</name><image>./${picture}</image></game>"
  done < fantasy/lowresnx.txt
  echo "</gameList>"
} > ~/gamelists/lowresnx/gamelist.xml
printf ']; generateLrNXLinks("roms/LowresNX", "LowresNX");</script>\n' >> ~/gameflix/LowresNX.html
echo "<script src=\"script.js\"></script>" >> ~/gameflix/LowresNX.html
echo "<figure><a href='LowresNX.html'><img src='https://raw.githubusercontent.com/WizzardSK/gameflix/master/art/thumbs/lowresnx.jpg'><figcaption>LowresNX</figcaption></a>$pocet</figure>" >> ~/gameflix/main.html
echo "<a href=\"LowresNX.html\" target=\"main\">LowresNX</a> <small>$pocet</small><br />" >> ~/gameflix/systems.html

# WASM-4 - dual fd output (count from wasm4.org/play, works in CI without local ROMs)
echo "WASM-4"; platform_head > ~/gameflix/WASM-4.html; echo "<script>bgImage(\"wasm4\"); fileNames = [" >> ~/gameflix/WASM-4.html; ((platforms++))
wasm_html=$(curl -s "https://wasm4.org/play/")
wasm_entries=$(echo "$wasm_html" | grep -oP '<img src="/carts/[^"]+\.png" alt="[^"]+"')
pocet=$(echo "$wasm_entries" | grep -c '.'); total=$((pocet+total))
echo "*\"/wasm4/\"*) core=\"wasm4_libretro\";;" >> ~/gameflix/retroarch.sh
printf '/wasm4/\twasm4_libretro\t\t\n' >> ~/gameflix/launch.tsv
exec 3>> ~/gameflix/WASM-4.html
{
  echo "<gameList>"
  while read -r line; do
    image=$(echo "$line" | grep -oP '(?<=src=")/carts/[^"]+'); title=$(echo "$line" | grep -oP '(?<=alt=")[^"]+'); image_name=$(basename "$image" .png)
    echo "\"$(jsstr "$image_name")\t$(jsstr "$title")\"," >&3
    echo "<game><path>./${image_name}.wasm</path><name>${title}</name><image>./${image_name}.png</image></game>"
  done <<< "$wasm_entries"
  echo "</gameList>"
} > ~/gamelists/wasm4/gamelist.xml
exec 3>&-
echo "<figure><a href='WASM-4.html'><img src='https://raw.githubusercontent.com/WizzardSK/gameflix/master/art/thumbs/wasm4.jpg'><figcaption>WASM-4</figcaption></a>$pocet</figure>" >> ~/gameflix/main.html
echo "<a href=\"WASM-4.html\" target=\"main\">WASM-4</a> <small>$pocet</small><br />" >> ~/gameflix/systems.html
printf ']; generateWasmLinks("roms/WASM-4", "WASM-4");</script><script src=\"script.js\"></script>' >> ~/gameflix/WASM-4.html

# PICO-8 - categories with section headers
pocet=0; echo "PICO-8"; platform_head > ~/gameflix/PICO-8.html; ((platforms++))
echo "*\"PICO-8/\"*) core=\"pico8 -run\";;" >> ~/gameflix/retroarch.sh
printf 'PICO-8/\tpico8 -run\t\t\n' >> ~/gameflix/launch.tsv
pico_section=0
while IFS=$'\t' read -r id rest; do
  if [[ "$id" == "---" ]]; then
    [[ $pico_section -eq 1 ]] && printf ']; generatePicoLinks("roms/PICO-8", "PICO-8");</script>\n' >> ~/gameflix/PICO-8.html
    echo -e "<h3 id=\"$rest\" class=\"section-header\">$rest</h3>\n<script>bgImage(\"pico8\")\nfileNames = [" >> ~/gameflix/PICO-8.html
    pico_section=1; continue
  fi
  IFS=$'\t' read -r name cart <<< "$rest"
  echo "\"$id\t$(jsstr "$name")\t$(jsstr "$cart")\"," >> ~/gameflix/PICO-8.html
  ((pocet++)); ((total++))
done < fantasy/pico8.txt
printf ']; generatePicoLinks("roms/PICO-8", "PICO-8");</script>\n' >> ~/gameflix/PICO-8.html
echo "<script src=\"script.js\"></script>" >> ~/gameflix/PICO-8.html
echo "<figure><a href='PICO-8.html'><img src='https://raw.githubusercontent.com/WizzardSK/gameflix/master/art/thumbs/pico8.jpg'><figcaption>PICO-8</figcaption></a>$pocet</figure>" >> ~/gameflix/main.html
echo "<a href=\"PICO-8.html\" target=\"main\">PICO-8</a> <small>$pocet</small><br />" >> ~/gameflix/systems.html
echo "<gameList></gameList>" > ~/gamelists/pico8/gamelist.xml

# Voxatron - categories with section headers
pocet=0; echo "Voxatron"; platform_head > ~/gameflix/Voxatron.html; ((platforms++))
echo "*\"Voxatron/\"*) core=\"vox\";;" >> ~/gameflix/retroarch.sh
printf 'Voxatron/\tvox\t\t\n' >> ~/gameflix/launch.tsv
vox_section=0
while IFS=$'\t' read -r id rest; do
  if [[ "$id" == "---" ]]; then
    [[ $vox_section -eq 1 ]] && printf ']; generateVoxLinks("roms/Voxatron", "Voxatron");</script>\n' >> ~/gameflix/Voxatron.html
    echo -e "<h3 id=\"$rest\" class=\"section-header\">$rest</h3>\n<script>bgImage(\"voxatron\")\nfileNames = [" >> ~/gameflix/Voxatron.html
    vox_section=1; continue
  fi
  IFS=$'\t' read -r name cart <<< "$rest"
  echo "\"$id\t$(jsstr "$name")\t$(jsstr "$cart")\"," >> ~/gameflix/Voxatron.html
  ((pocet++)); ((total++))
done < fantasy/voxatron.txt
printf ']; generateVoxLinks("roms/Voxatron", "Voxatron");</script>\n' >> ~/gameflix/Voxatron.html
echo "<script src=\"script.js\"></script>" >> ~/gameflix/Voxatron.html
echo "<figure><a href='Voxatron.html'><img src='https://raw.githubusercontent.com/WizzardSK/gameflix/master/art/thumbs/voxatron.jpg'><figcaption>Voxatron</figcaption></a>$pocet</figure>" >> ~/gameflix/main.html
echo "<a href=\"Voxatron.html\" target=\"main\">Voxatron</a> <small>$pocet</small><br />" >> ~/gameflix/systems.html
echo "<gameList></gameList>" > ~/gamelists/voxatron/gamelist.xml

# Lutro, ChaiLove, VaporSpec - the games libretro hosts on its buildbot
buildbot_platform() {
  local page=$1 folder=$2 core=$3 exts=$4 skip=$5 bg=$6
  local src="https://buildbot.libretro.com/assets/cores/$folder/"
  pocet=0; echo "$page"; platform_head > ~/gameflix/$page.html; ((platforms++))
  echo "*\"/$page/\"*) core=\"$core\"; src=\"$src\";;" >> ~/gameflix/retroarch.sh
  printf '/%s/\t%s\t\t%s\n' "$page" "$core" "$src" >> ~/gameflix/launch.tsv
  echo -e "<h3 id=\"Games\" class=\"section-header\">Games</h3>\n<script>bgImage(\"$bg\")\nfileNames = [" >> ~/gameflix/$page.html
  mkdir -p ~/gamelists/$bg
  {
    echo "<gameList>"
    while IFS= read -r cart; do
      echo "\"$(jsstr "$cart")\"," >> ~/gameflix/$page.html
      echo "<game><path>./${cart}</path><name>${cart%.*}</name></game>"
      ((pocet++)); ((total++))
    done < <(curl -s "$src" | grep -oP "(?<=href=\"/assets/cores/$folder/)[^\"]+\.($exts)(?=\")" | while IFS= read -r f; do printf '%b\n' "${f//%/\\x}"; done | grep -vE "$skip" | sort -u)
    echo "</gameList>"
  } > ~/gamelists/$bg/gamelist.xml
  printf ']; generateFileLinks("roms/%s", "%s");</script>\n<script src="script.js"></script>\n' "$page" "$page" >> ~/gameflix/$page.html
  echo "<figure><a href='$page.html'><img src='https://raw.githubusercontent.com/WizzardSK/gameflix/master/art/thumbs/$bg.jpg'><figcaption>$page</figcaption></a>$pocet</figure>" >> ~/gameflix/main.html
  echo "<a href=\"$page.html\" target=\"main\">$page</a> <small>$pocet</small><br />" >> ~/gameflix/systems.html
}
# BIOS Check, Launcher and JSTest are the cores' own test and menu carts, not games
buildbot_platform Lutro Lutro lutro_libretro 'lutro' '^BIOS Check' lutro
buildbot_platform ChaiLove ChaiLove chailove_libretro 'chailove|chai' '^(Launcher|JSTest)\.' chailove
buildbot_platform VaporSpec VaporSpec vaporspec_libretro 'vaporbin' '^$' vaporspec

# Main ROM loop - file descriptors for HTML and XML, no string buffering A game's size, shown under its name
sizes_tmp=$(mktemp)
human_size() {
  local b=$1 u=(B KB MB GB TB) i=0 d=1 t
  while (( b >= d * 1024 && i < 4 )); do ((d *= 1024, i++)); done
  if (( i == 0 )); then REPLY="$b B"; return; fi
  t=$(( (b * 10 + d / 2) / d ))
  if (( t >= 1000 )); then REPLY="$(( (b + d / 2) / d )) ${u[i]}"; else REPLY="$((t / 10)).$((t % 10)) ${u[i]}"; fi
}
declare -A game_size
declare -A gamelist_started
# The files of a listing that are part of another game, not shown
declare -A cue_hidden
cue_merge() {
  local l lo b t
  local -A cue_of=() m3u_of=() disc_of=()
  cue_hidden=(); cue_hidden_n=0
  while IFS= read -r l; do
    lo="${l,,}"
    case "$lo" in
      *.cue) cue_of[${l%.*}]="$l" ;;
      *.m3u) m3u_of[${l%.*}]="$l" ;;
      *.chd|*.iso|*.bin|*.img|*.pbp) disc_of[${l%.*}]="$l" ;;
    esac
  done < "$1"
  (( ${#cue_of[@]} + ${#m3u_of[@]} )) || grep -qi '\.sbi$' "$1" || return 0
  # a part of a game: hidden, its size the game's
  part_of() {
    cue_hidden[$1]=1; ((cue_hidden_n++))
    [[ -n "${game_size[$1]}" ]] && game_size[$2]=$(( ${game_size[$2]:-0} + ${game_size[$1]} ))
  }
  while IFS= read -r l; do
    [[ "${l,,}" == *.bin ]] || continue
    b="${l%.*}"; t="${b% (Track [0-9]*)}"
    [[ -n "${cue_of[$b]}" ]] && t="$b"
    [[ -n "${cue_of[$t]}" ]] && part_of "$l" "${cue_of[$t]}"
  done < "$1"
  while IFS= read -r l; do
    lo="${l,,}"
    [[ "$lo" == *.chd || "$lo" == *.cue || "$lo" == *.iso || "$lo" == *.pbp || "$lo" == *.img ]] || continue
    [[ -n "${cue_hidden[$l]}" ]] && continue
    b="${l%.*}"
    [[ "$b" =~ ^(.*)(\ -\ CD\ ?[0-9]+|\ \((Disc|CD)\ ?[0-9]+\))$ ]] || continue
    t="${BASH_REMATCH[1]}"
    [[ -n "${m3u_of[$t]}" ]] && part_of "$l" "${m3u_of[$t]}"
  done < "$1"
  while IFS= read -r l; do
    [[ "${l,,}" == *.sbi ]] || continue
    b="${l%.*}"
    [[ -n "${disc_of[$b]}" ]] && part_of "$l" "${disc_of[$b]}"
  done < "$1"
}
html_fd=3; xml_fd=4
IFS=";"; for each in "${roms[@]}"; do
  read -ra rom < <(printf '%s' "$each");
  if [[ "$rom3" != "${rom[0]}" ]]; then
    # Close previous platform fds and finalize
    if [ -n "$rom3" ]; then
      echo ']; fileSizes = "'"$(<"$sizes_tmp")"'"; generateFileLinks("'"$prev_romfolder"'", "'"${prev_imagepath}"'");</script>' >&$html_fd
      echo "<script src=\"script.js\"></script>" >&$html_fd
      exec {html_fd}>&- {xml_fd}>&-
      echo ${rom[6]}
      echo "<figure><a href='${rom3}.html'><img src='https://raw.githubusercontent.com/WizzardSK/gameflix/master/art/thumbs/${rom3}.jpg'><figcaption>${rom6}</figcaption></a>$pocet</figure>" >> ~/gameflix/main.html
      echo "<a href=\"${rom3}.html\" target=\"main\">${rom6}</a> <small>$pocet</small><br />" >> ~/gameflix/systems.html; ((platforms++))
    fi
    [[ -n "${separator[${rom[0]}]}" ]] && group="${separator[${rom[0]}]}" && echo "<br /><b>${separator[${rom[0]}]}</b><br />" >> ~/gameflix/systems.html && echo "<h3 id=\"${separator[${rom[0]}]}\" class=\"section-header\" style=\"width:100%\">${separator[${rom[0]}]}</h3>" >> ~/gameflix/main.html
    platform_head > ~/gameflix/${rom[0]}.html
    pocet=0
    # Open new fds
    exec {html_fd}>> ~/gameflix/${rom[0]}.html
  else
    # Close section, keep fds open for same platform
    echo ']; fileSizes = "'"$(<"$sizes_tmp")"'"; generateFileLinks("'"$prev_romfolder"'", "'"${prev_imagepath}"'");</script>' >&$html_fd
  fi
  rom3="${rom[0]}"; rom6="${rom[6]}"
  mkdir -p ~/mount/${rom[0]} ~/gamelists/${rom[0]}; romfolder="${rom[1]}"; emufolder="${rom[1]}"
  foldername="${rom[2]//<[^>]*>/}"
  # Write <gameList> header once per platform and open xml fd
  if [[ -z "${gamelist_started[${rom[0]}]}" ]]; then
    echo "<gameList>" > ~/gamelists/${rom[0]}/gamelist.xml
    exec {xml_fd}>> ~/gamelists/${rom[0]}/gamelist.xml
    gamelist_started[${rom[0]}]=1
  fi
  cachehash=$(echo -n "${rom[1]}" | md5sum | cut -d' ' -f1)
  cachefile="$cache/$cachehash.txt"
  game_size=(); : > "$sizes_tmp"
  if [[ -s "$cache/$cachehash.size" ]]; then
    while IFS=$'\t' read -r sn sb; do [[ -n "$sn" && "$sb" =~ ^[0-9]+$ ]] && game_size[$sn]=$sb; done < "$cache/$cachehash.size"
  fi
  # Atari Falcon Archive / Atari TT: a game is a folder of the zip with a program, its files' sizes summed; its program, picked by name, goes into falcon_files.tsv for the launchers; src goes down to the folder above
  if [[ "${rom[1]}" == archive:atari-falcon_202301/* || "${rom[1]}" == archive:atari-tt/* ]]; then
    case "${rom[2]}" in Games) fbase='Atari Falcon/ARCHIVE/' fsec=GAMES/ ;; Demos) fbase='Atari Falcon/ARCHIVE/' fsec=DEMOS/ ;; *) fbase='Atari TT/tos306uk/' fsec='' ;; esac
    printf '%s\n' "$fbase" > "$cache/$cachehash.prefix"; cachefile="$cache/$cachehash.${rom[2]}.falcon"
    python3 - "$cache/$cachehash.size" "$fbase" "$fsec" ~/gameflix/falcon_files.tsv > "$cachefile.size" <<'PY'
import re, sys
size, base, sec, out = sys.argv[1:]
top = base.rstrip("/").rsplit("/", 1)[-1] + "/"
depth = 3 if sec else 1  # Falcon: section/group/folder; TT: folder
exe = re.compile(r"\.(prg|tos|app|ttp|gtp)$", re.I)
bad = re.compile(r"install|setup|config|cfg|patch|editor|menu|readme|uninst|rgb", re.I)
files, tot = {}, {}
b2 = base.split("/", 1)[1]  # the listing may have cut the zip's own folder ("Atari Falcon/")
for l in open(size, encoding="utf-8", errors="surrogateescape"):
    n, _, b = l.rstrip("\n").rpartition("\t")
    if n.startswith(base): r = n[len(base):].split("/")
    elif n.startswith(b2): r = n[len(b2):].split("/")
    else: continue
    if len(r) <= depth or not r[-1] or (sec and r[0] + "/" != sec): continue
    e = "/".join(r[:depth])
    files.setdefault(e, []).append("/".join(r[depth:])); tot[e] = tot.get(e, 0) + int(b or 0)
with open(out, "a", encoding="utf-8", errors="surrogateescape") as fo:
    for e in sorted(files):
        ex = [f for f in files[e] if exe.search(f)]
        if not ex: continue
        name = e.rsplit("/", 1)[-1].lower()
        def score(f):
            n = f.rsplit("/", 1)[-1].rsplit(".", 1)[0].lower()
            return (bool(bad.search(n)), "vga" not in n, not (n.startswith(name[:4]) or name.startswith(n[:4])), f.count("/"), not f.upper().endswith(".TOS"), f)
        fo.write(top + e + "\t" + min(ex, key=score) + "\t" + "|".join(sorted(files[e])) + "\n")
        print(e + "\t" + str(tot[e]))
PY
    cut -f1 "$cachefile.size" > "$cachefile"; game_size=()
    while IFS=$'\t' read -r sn sb; do game_size[$sn]=$sb; done < "$cachefile.size"
  fi
  # A cue sheet's tracks ("Game.bin", "Game (Track 2).bin" beside "Game.cue") are not shown: the game is its .cue, with their sizes added
  cue_merge "$cachefile"
  catcount=$(grep -c . "$cachefile" 2>/dev/null); catcount=${catcount:-0}
  (( catcount -= cue_hidden_n ))
  # the openhandhelds zip lists the whole site: count only the games kept below
  if [[ -n "${oh_games[${rom[0]}]}" && "${rom[1]}" =~ \.(zip|tar)$ ]]; then
    catcount=0
    while IFS= read -r gl; do oh_game "${rom[0]}" "$gl" && ((catcount++)); done < "$cachefile"
  fi
  [[ "${rom[0]}" == pandora && "${rom[1]}" == *openhandhelds* ]] && catcount=$(grep -cE "$pandora_oh_re" "$cachefile")
  [[ "${rom[0]}" == gcw0 ]] && catcount=$(grep -cE "$gcw0_games" "$cachefile")
  [[ "${rom[0]}" == orsay ]] && catcount=$(grep -cE "$orsay_games" "$cachefile")
  [[ "${rom[0]}" == n800 ]] && catcount=$(grep -c "_armel\.deb$" "$cachefile")
  [[ "${rom[0]}" == retrofw ]] && catcount=$(grep -cE "$retrofw_games" "$cachefile")
  [[ "${rom[0]}" == funkey ]] && catcount=$(grep -cE "$funkey_games" "$cachefile")
  [[ "${rom[0]}" == oric1 ]] && catcount=$(grep -cE "$oric1_games" "$cachefile")
  [[ "${rom[0]}" == rs90 ]] && catcount=$(grep -cE "$rs90_games" "$cachefile")
  [[ "${rom[0]}" == meego && ! "${rom[1]}" =~ \.zip$ ]] && catcount=$(grep -E "$meego_games" "$cachefile" | grep -cvE "$meego_drop")
  [[ "${rom[0]}" == lexplorer && "${rom[2]}" == "Leapster Explorer" ]] && catcount=$(grep -E "$lexplorer_games" "$cachefile" | grep -cvE "$lexplorer_drop")
  [[ "${rom[0]}" == lexplorer && "${rom[2]}" == "LeapPad Explorer" ]] && catcount=$(grep -cE "$lpad_games" "$cachefile")
  [[ "${rom[0]}" == webos ]] && catcount=$(grep -cxFf <(cut -f1 webos.tsv) "$cachefile")
  # Atari ST family: STE, Falcon and TT software of TOSEC's ST lists ([STE], [Falcon], [TT]; not "[f STE]", a fix for it) in its machine's lists
  st_re="${st_pick[${rom[0]};${rom[2]}]}"
  if [[ -n "$st_re" ]]; then catcount=$(grep -cE "$st_re" "$cachefile"); elif [[ "${rom[0]}" == atarist && -n "${st_drop[${rom[1]}]}" ]]; then catcount=$(grep -cvE "${st_drop[${rom[1]}]}" "$cachefile"); fi
  # the shown title without the dump group (PS3's "Redump A1" is shown as "A1"); the id stays the folder name
  echo -e "<h3 id=\"${rom[2]}\" data-count=\"${catcount}\" class=\"section-header\">${rom[2]#Redump }</h3>\n<script>bgImage(\"${rom[0]}\")\nfileNames = [" >&$html_fd
  if [ -f "$cache/$cachehash.path" ]; then romfolder=$(<"$cache/$cachehash.path"); fi
  romdir=~/"${romfolder}"
  # Detect MAME software list source — used to map short ROM names to real game titles
  softlist=""
  if [[ "${rom[1]}" == archive:mame-sl/*/*.zip ]]; then
    softlist="${rom[1]##*/}"; softlist="${softlist%.zip}"
  fi
  # the CHD software lists (CD-i, PC Engine CD, CD32...): a folder per entry named after it, so the list's names apply as well
  if [[ "${rom[1]}" == archive:mame-software-list-chds-2/* ]]; then
    softlist="${rom[1]##*/}"
  fi
  arcade_src=""
  case "${rom[0]}" in
    mame|model1|model2|model3|naomi|naomi2|atomiswave|hikaru|gaelco|stv) arcade_src="arcade-mame" ;;
    fbneo) arcade_src="arcade-fbneo" ;;
  esac
  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    [[ -n "${cue_hidden[$line]}" ]] && continue
    line2="${line%.*}"
    # MAME 0.106's set is one zip with its folders inside: the games are roms/<set>.zip, beside the samples, a CHD folder per game, the dat and a readme.
    set2="$line2"
    if [[ "${rom[1]}" == */MAME0.106Non-Merged.zip ]]; then
      [[ "$line" =~ ^[^/]+/roms/[^/]+\.zip$ ]] || continue
      set2="${line2##*/}"
    fi
    # GP2X, Wiz and Caanoo games (oh_games): each zip as it was published, with its .gpe and data
    if [[ -n "${oh_games[${rom[0]}]}" && "${rom[1]}" =~ \.(zip|tar)$ ]]; then
      oh_game "${rom[0]}" "$line" || continue
      set2="${line2##*/}"
    fi
    if [[ "${rom[0]}" == pandora && "${rom[1]}" == *openhandhelds* ]]; then
      [[ "$line" =~ $pandora_oh_re ]] || continue
      set2="${line2##*/}"
    fi
    [[ -n "$arcade_src" && -n "${mame_nogame[$set2]}" ]] && continue
    # a disc image lying loose in the NAOMI set (gdl-0032.chd, Radirgy's) is not a game: a GD-ROM game is its zip, the launcher fetches the disc
    [[ "${rom[0]}" == naomi && "$line" == *.chd ]] && continue
    # the Hikaru item keeps the BIOS and other boards' sets beside the games, as .7z (hikaru.7z, mie.7z, naomi.7z...); the games are the zips
    [[ "${rom[0]}" == hikaru && "$line" != *.zip ]] && continue
    # the Atomiswave item keeps the BIOS, Demul and other boards' sets beside the games (awbios.zip, demul*.zip, dolphin.zip, *.7z, artwork)
    [[ "${rom[0]}" == atomiswave && ( "$line" != *.zip || "$line" =~ ^(awbios|demul|dolphin|Atoms_|Atomiswave_) ) ]] && continue
    # the Triforce item: the games are its GameCube images; Tatsunoko vs. Capcom there is the Wii's and Dolphin's builds, not a Triforce game
    [[ "${rom[0]}" == triforce && ( ! "$line" =~ \.(iso|gcm)$ || "$line" == TATSUNOKO* ) ]] && continue
    # Gaelco's PowerVR boards (Odin): their sets out of the whole non-merged MAME set, the ones Odin's game list knows
    [[ "${rom[0]}" == gaelco && ! "$line" =~ ^(atvtrack|atvtracka|gfootbal|smashdrv|smashdrvb|smashdrvs)\.zip$ ]] && continue
    # the PCSX2x6 collection keeps each game's folder (media, dongle, bootloader) beside its .acgame; the .acgame is the game, shown without its game ID
    [[ "${rom[0]}" == namco2x6 && "$line" != *.acgame ]] && continue
    [[ "${rom[0]}" == gcw0 && ! "$line" =~ $gcw0_games ]] && continue
    [[ "${rom[0]}" == orsay && ! "$line" =~ $orsay_games ]] && continue
    [[ "${rom[0]}" == n800 && "$line" != *_armel.deb ]] && continue
    [[ "${rom[0]}" == retrofw && ! "$line" =~ $retrofw_games ]] && continue
    [[ "${rom[0]}" == funkey && ! "$line" =~ $funkey_games ]] && continue
    [[ "${rom[0]}" == oric1 && ! "$line" =~ $oric1_games ]] && continue
    [[ "${rom[0]}" == rs90 && ! "$line" =~ $rs90_games ]] && continue
    [[ "${rom[1]}" == github:OnionUI/* && ! "$line" =~ $miyoomini_onion ]] && continue
    [[ "${rom[0]}" == meego && ! "${rom[1]}" =~ \.zip$ && ( ! "$line" =~ $meego_games || "$line" =~ $meego_drop ) ]] && continue
    [[ "${rom[0]}" == lexplorer && "${rom[2]}" == "Leapster Explorer" && ( ! "$line" =~ $lexplorer_games || "$line" =~ $lexplorer_drop ) ]] && continue
    [[ "${rom[0]}" == lexplorer && "${rom[2]}" == "LeapPad Explorer" && ! "$line" =~ $lpad_games ]] && continue
    [[ "${rom[0]}" == webos && -z "${webos_name[$line]}" ]] && continue
    if [[ -n "$st_re" ]]; then [[ "$line" =~ $st_re ]] || continue
    elif [[ "${rom[0]}" == atarist && -n "${st_drop[${rom[1]}]}" ]]; then [[ "$line" =~ ${st_drop[${rom[1]}]} ]] && continue; fi
    display_name="$set2"
    if [[ "${rom[0]}" == webos ]]; then
      display_name="${webos_name[$line]//&/&amp;}"; display_name="${display_name//</&lt;}"; display_name="${display_name//>/&gt;}"
    fi
    [[ "${rom[0]}" == namco2x6 ]] && display_name="${line2#NM[0-9][0-9][0-9][0-9][0-9]* - }"
    if [[ "${rom[1]}" == tsv:* ]]; then
      line2="$line"; display_name="${tsv_name[${rom[1]#tsv:}:$line]:-${line##*/}}"
      display_name="${display_name//&/&amp;}"; display_name="${display_name//</&lt;}"; display_name="${display_name//>/&gt;}"
    fi
    # a Falcon Archive game is shown by its folder's name, a demo with its group's ("JOINT (ABSENCE)")
    if [[ "${rom[1]}" == archive:atari-falcon_202301/* || "${rom[1]}" == archive:atari-tt/* ]]; then
      line2="$line"; IFS=/ read -ra fp <<< "$line"; display_name="${fp[-1]}"; [[ "${rom[2]}" == Demos ]] && display_name+=" (${fp[1]})"
    fi
    # a Samsung Orsay app is shown by its folder's name without the app ID
    if [[ "${rom[0]}" == orsay ]]; then IFS=/ read -ra fp <<< "$line"; display_name="${fp[0]#*_}"; fi
    # An Atari VCS entry is a folder named after the game
    if [[ "${rom[0]}" == atarivcs ]]; then line2="$line"; display_name="${line//_ /: }"; fi
    # an Onion port is named with dots for spaces ("Hydra.Castle.Labyrinth.7z")
    [[ "${rom[1]}" == github:OnionUI/* ]] && display_name="${line2//./ }"
    if [[ -n "$softlist" && -n "${mame_name[$softlist:$line2]}" ]]; then
      display_name="${mame_name[$softlist:$line2]}"
    elif [[ -n "$arcade_src" && -n "${mame_name[$arcade_src:$set2]}" ]]; then
      display_name="${mame_name[$arcade_src:$set2]}"
    fi
    # a set of an older list that MAME has renamed since (and that has no snap under its old name)
    ren_now=""
    if [[ "$arcade_src" == arcade-mame && -z "${mame_snap[$set2]}" ]]; then
      ren_now="${mame_ren[${rom[2]}:$set2]}"
      [[ -n "$ren_now" && "$display_name" == "$set2" && -n "${mame_name[$arcade_src:$ren_now]}" ]] && display_name="${mame_name[$arcade_src:$ren_now]}"
    fi
    # Decode the entities, then escape backslashes and double quotes for the JS string literal
    js_name="$display_name"
    js_name="${js_name//&quot;/\"}"
    js_name="${js_name//&lt;/<}"
    js_name="${js_name//&gt;/>}"
    js_name="${js_name//&amp;/\&}"
    js_name="${js_name//\\/\\\\}"; js_name="${js_name//\"/\\\"}"
    js_line="${line//\\/\\\\}"; js_line="${js_line//\"/\\\"}"
    # the snap of the MAME set of a Lindbergh, Chihiro or Namco 246/256 game, as a third field
    thumbname=""
    if [[ "${rom[0]}" == lindbergh || "${rom[0]}" == chihiro ]]; then mame_snap_of "$line2"; thumbname="$REPLY"; fi
    [[ "${rom[0]}" == namco2x6 ]] && { mame_snap_of "$display_name"; thumbname="$REPLY"; }
    # a Triforce image's MAME set, by its title
    if [[ "${rom[0]}" == triforce ]]; then
      case "$line2" in
        "F-Zero AX (Monster)"*|"F-Zero AX Monster"*) thumbname=fzeroaxm ;;
        "F-Zero AX"*) thumbname=fzeroax ;;
        "Gekitou Pro Yakyuu"*) thumbname=gekpurya ;;
        "Mario Kart Arcade GP 2"*|"Mario Kart Arcade GP2"*) thumbname=mkartag2 ;;
        "Mario Kart Arcade GP"*) thumbname=mkartagp ;;
        "Virtua Striker 3"*) thumbname=vs2002ex ;;
        "Virtua Striker 4"*) thumbname=vs42006 ;;
      esac
    fi
    # a MAME clone without a snap of its own takes its parent's (Virtua Formula, Virtua Racing's)
    [[ "$set2" != "$line2" ]] && thumbname="$set2"
    if [[ "$arcade_src" == arcade-mame && -z "${mame_snap[$set2]}" ]]; then
      if [[ -n "$ren_now" ]]; then
        if [[ -n "${mame_snap[$ren_now]}" ]]; then thumbname="$ren_now"
        else par="${mame_parent[$ren_now]}"; [[ -n "$par" && -n "${mame_snap[$par]}" ]] && thumbname="$par"; fi
      else
        par="${mame_parent[$set2]}"
        [[ -n "$par" && -n "${mame_snap[$par]}" ]] && thumbname="$par"
      fi
    fi
    # the page strips an extension after the last dot, which an Atari VCS name with dots has not ("A.R.T.I. 7800"): name its snap outright
    [[ "${rom[0]}" == atarivcs && "$line" == *.* ]] && thumbname="$line"
    [[ "${rom[0]}" == vgmplay && -z "$thumbname" && -n "${vgm_snap[$line2]}" ]] && thumbname="${vgm_snap[$line2]}"
    # a tsv: entry is a folder path; its snap is named after the title, with the thumbnail tool's characters replaced
    [[ "${rom[1]}" == archive:atari-falcon_202301/* || "${rom[1]}" == archive:atari-tt/* ]] && { thumbname="${display_name//&amp;/&}"; thumbname="${thumbname//[&*\/:\`<>?\\|\"]/_}"; }
    [[ "${rom[1]}" == tsv:* ]] && { thumbname="${tsv_name[${rom[1]#tsv:}:$line]:-${line##*/}}"; thumbname="${thumbname//[&*\/:\`<>?\\|\"]/_}"; }
    if [[ -n "$thumbname" ]]; then
      echo "\"${js_line}	${js_name}	${thumbname}\"," >&$html_fd
    elif [[ "$display_name" != "$line2" || "${rom[0]}" == atarivcs ]]; then
      echo "\"${js_line}	${js_name}\"," >&$html_fd
    else
      echo "\"${js_line}\"," >&$html_fd
    fi
    REPLY=""; [[ -n "${game_size[$line]}" ]] && human_size "${game_size[$line]}"
    printf '%s|' "$REPLY" >> "$sizes_tmp"
    ((pocet++)); ((total++))
    if [[ "$line2" == *")"* ]]; then thumb="${line2%%)*})"; else thumb="$line2"; fi
    [[ -n "$thumbname" ]] && thumb="$thumbname"
    if [[ "$line" != *.* ]]; then polozka="folder"; else polozka="game"; fi
    # a "repo/name" snap is in that repo's folder
    thumbrepo="${rom[5]}"; [[ "$thumb" == */* ]] && { thumbrepo="${thumb%%/*}"; thumb="${thumb#*/}"; }
    hra="<$polozka><path>./$foldername/${line}</path><name>${display_name}</name><image>~/../thumbs/${thumbrepo}/Named_Snaps/${thumb}.png</image>"
    if [[ ! "$line" =~ $hidden_re ]]; then
      echo "${hra}</$polozka>" >&$xml_fd
    else echo "${hra}<hidden>true</hidden></$polozka>" >&$xml_fd; fi
  done < "$cachefile"
  prev_romfolder="$romfolder"; prev_imagepath="${rom[5]// /_}"; prev_platform="${rom[0]}"
  src=""
  if [[ "${rom[1]}" == github:* ]]; then
    gh_spec="${rom[1]#github:}"
    src="https://github.com/${gh_spec%@*}/releases/download/${gh_spec##*@}/"
  elif [[ "${rom[1]}" == tsv:* ]]; then
    src=$(sed -n 's/^#src\t//p' "${rom[1]#tsv:}")
  elif [[ "${rom[1]}" == archive:* ]]; then
    if [[ -f "$cache/$cachehash.path" ]]; then
      eff_path=$(<"$cache/$cachehash.path")
    else
      eff_path="${rom[1]}"
    fi
    inner_prefix=""
    [[ -f "$cache/$cachehash.prefix" ]] && inner_prefix=$(<"$cache/$cachehash.prefix")
    aftercolon="${eff_path#archive:}"
    ia_item="${aftercolon%%/*}"
    ia_sub="${aftercolon#$ia_item}"; ia_sub="${ia_sub#/}"
    if [[ -n "$ia_sub" ]]; then
      src="https://archive.org/download/${ia_item}/$(urlenc "$ia_sub")/$(urlenc "$inner_prefix")"
    else
      src="https://archive.org/download/${ia_item}/$(urlenc "$inner_prefix")"
    fi
  fi
  src_kv=""; [[ -n "$src" ]] && src_kv="; src=\"${src}\""
  platform=${rom[0]}; ext=""; rom4="${rom[4]//$'\r'/}"; if [ -n "$rom4" ]; then ext="; ext=\"${rom4}\""; fi; emu="${rom[3]//\"/\\\"}"; casefolder="${foldername//\$/\\\$}"; echo "*\"/${rom[0]}/${casefolder}/\"*) core=\"${emu}\"${ext}${src_kv};;" >> ~/gameflix/retroarch.sh
  printf '/%s/%s/\t%s\t%s\t%s\n' "${rom[0]}" "$foldername" "${rom[3]}" "$rom4" "$src" >> ~/gameflix/launch.tsv
  [[ -n "$src" ]] && echo "  *\"/${rom[0]}/${foldername}/\"*) src=\"${src}\";;" >> ~/gameflix/urls.sh
  echo "<folder><path>./$foldername</path><name>$foldername</name><image>~/../thumb/${rom[0]}.png</image></folder>" >&$xml_fd
done
# Flush last platform
echo ']; fileSizes = "'"$(<"$sizes_tmp")"'"; generateFileLinks("'"$prev_romfolder"'", "'"${prev_imagepath}"'");</script>' >&$html_fd
echo "<script src=\"script.js\"></script>" >&$html_fd
exec {html_fd}>&- {xml_fd}>&-
echo "<figure><a href='${rom3}.html'><img src='https://raw.githubusercontent.com/WizzardSK/gameflix/master/art/thumbs/${rom3}.jpg'><figcaption>${rom6}</figcaption></a>$pocet</figure>" >> ~/gameflix/main.html; ((platforms++))
echo "<a href=\"${rom3}.html\" target=\"main\">${rom6}</a> <small>$pocet</small><br />" >> ~/gameflix/systems.html
# Close all gamelist XMLs
for k in "${!gamelist_started[@]}"; do
  echo "</gameList>" >> ~/gamelists/${k}/gamelist.xml
done

echo '<script src="script.js"></script>' >> ~/gameflix/main.html
cat retroarch.end >> ~/gameflix/retroarch.sh; cp favicon.png ~/gameflix/
echo '  esac; }' >> ~/gameflix/urls.sh
chmod +x ~/gameflix/retroarch.sh; echo "<p>$total games in $platforms systems" >> ~/gameflix/systems.html
echo '<script src="script.js"></script>' >> ~/gameflix/systems.html
# A failed fetch leaves the site's copies as they are. The sets each MAME driver of the launcher needs, from the core's MAME listxml (scripts/gen_mame_deps.py); one platform: with the deployed launcher's drivers too
mame_ver=0289; lt=$(mktemp -d); l=~/gameflix/retroarch.sh
[[ -n "$ONLY" ]] && { curl -fsSL https://wizzardsk.github.io/retroarch.sh > "$lt/l.sh"; cat "$l" >> "$lt/l.sh"; l="$lt/l.sh"; }
curl -fsSL -o "$lt/lx.zip" "https://github.com/mamedev/mame/releases/download/mame$mame_ver/mame${mame_ver}lx.zip" && unzip -p "$lt/lx.zip" > "$lt/m.xml" && python3 scripts/gen_mame_deps.py "$lt/m.xml" "$l" > "$lt/d.tsv" && [[ -s "$lt/d.tsv" ]] && mv "$lt/d.tsv" ~/gameflix/mame_deps.tsv
rm -rf "$lt"
