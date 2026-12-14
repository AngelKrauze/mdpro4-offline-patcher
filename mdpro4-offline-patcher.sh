#!/usr/bin/env bash
set -euo pipefail

die() { echo "Error: $*" >&2; exit 1; }

case "${1:-}" in
  -h|--help) echo "Usage: $(basename "$0") [-h|--help]"; echo "Downloads and applies MDPro4 updates 1.0.2 to 1.0.9 in sequence."; exit 0 ;;
  "") ;;
  *) die "Usage: $(basename "$0") [-h|--help]" ;;
esac

URL="https://updates.elderlich.com/patches/linux"
declare -A DIR_OF=( [1.0.7]="$HOME/.config/unity3d/YGO/MDPro4/Updates/1.0.7" [1.0.8]="$HOME/.config/unity3d/YGO/MDPro4/Updates/1.0.8" [1.0.9]="$HOME/.config/unity3d/YGO/MDPro4/Updates/1.0.9" )
FROMS=( 1.0.2 1.0.7 1.0.8 )
TARGETS=( 1.0.7 1.0.8 1.0.9 )

declare -A MD5_EXPECTED=(
  ["MDPro4-linux-1.0.2-to-1.0.7.tar.gz"]="748908056c321d920e538b4da0a90179"
  ["MDPro4-linux-1.0.7-to-1.0.8.tar.gz.part001"]="225b8c588364c4cbd077fc640d9f4363"
  ["MDPro4-linux-1.0.7-to-1.0.8.tar.gz.part002"]="14bbc7acfbc57e4db4bcc1b8d1fc9961"
  ["MDPro4-linux-1.0.8-to-1.0.9.tar.gz.part001"]="ad04a2bd6ffcb7b5658636b42e6da17d"
  ["MDPro4-linux-1.0.8-to-1.0.9.tar.gz.part002"]="85d9738cb89cb009d78c64ff73ecefc6"
  ["MDPro4-linux-1.0.8-to-1.0.9.tar.gz.part003"]="38194ed6d489ee8a291ee1c750df2166"
)
declare -A PART_COUNT=( ["1.0.7-1.0.8"]=2 ["1.0.8-1.0.9"]=3 )

verify() {
  local n="$(basename "$1")" e="${MD5_EXPECTED[$(basename "$1")]:-}" a
  a=$(md5sum "$1" | cut -d' ' -f1)
  [[ -n "$e" && "$a" == "$e" ]] || die "Checksum failed for $n"
}

download_patches() {
  local name dir
  for name in "${!MD5_EXPECTED[@]}"; do
    [[ "$name" =~ -to-([0-9.]+)\.tar\.gz ]] || die "Cannot parse target version for $name"
    dir="${DIR_OF[${BASH_REMATCH[1]}]}"
    mkdir -p "$dir"
    if [[ -f "$dir/$name" && "$(md5sum "$dir/$name" | cut -d' ' -f1)" == "${MD5_EXPECTED[$name]}" ]]; then
      echo "Already present: $name"
      continue
    fi
    echo "Downloading $name..."
    curl -fL --retry 3 --progress-bar -o "$dir/$name.download" "$URL/$name" || die "Download failed for $name"
    mv "$dir/$name.download" "$dir/$name"
    verify "$dir/$name"
  done
}

locate() {
  local F=$1 T=$2 p
  ARCHIVE="${DIR_OF[$T]}/MDPro4-linux-$F-to-$T.tar.gz"
  SRC=()
  for p in "$ARCHIVE.part001" "$ARCHIVE.part002" "$ARCHIVE.part003"; do
    if [[ -f "$p" ]]; then SRC+=( "$p" ); fi
  done
  if (( ${#SRC[@]} > 0 && ${#SRC[@]} == ${PART_COUNT[$F-$T]:-0} )); then
    MODE=parts
  elif [[ -f "$ARCHIVE" ]]; then
    MODE=single; SRC=( "$ARCHIVE" )
  else
    die "Archive or part files for $F to $T not found"
  fi
}

download_patches

mapfile -t m < <(find "$HOME" -maxdepth 5 -type d -name MDPro4_Data ! -path '*.backup*' ! -path '*/MDPro4_Data/*' 2>/dev/null)
(( ${#m[@]} > 0 )) || die "MDPro4_Data not found under $HOME"

echo "Game folders found:"
for i in "${!m[@]}"; do echo "$((i+1))) $(dirname "${m[$i]}")"; done
read -r -p "Select number: " c || true
[[ "$c" =~ ^[0-9]+$ ]] && (( c >= 1 && c <= ${#m[@]} )) || die "Invalid selection"
ROOT="$(dirname "${m[$((c-1))]}")"

BACKUP="$ROOT.backup-1.0.2"
[[ ! -e "$BACKUP" ]] || die "Backup already exists: $BACKUP"
need=$(du -sk "$ROOT" | cut -f1)
free=$(df -Pk "$ROOT" | awk 'NR==2{print $4}')
(( free > need )) || die "Not enough free space for backup: need ${need} KB, free ${free} KB"

echo
echo "Patch plan (1.0.2 to 1.0.9):"
for i in "${!FROMS[@]}"; do
  locate "${FROMS[$i]}" "${TARGETS[$i]}"
  for s in "${SRC[@]}"; do verify "$s"; done
  first="$(cat "${SRC[@]}" | tar tzf - | head -1 || true)"
  [[ "$first" == Data/* || "$first" == DIY/* ]] || die "Unexpected archive layout, first entry: '$first'"
  echo "${FROMS[$i]} to ${TARGETS[$i]}: ${SRC[*]}"
done

echo
read -r -p "Confirm the installed game version is 1.0.2 (type YES): " a || true
[[ "$a" == "YES" ]] || die "Version not confirmed"
read -r -p "Create backup of $ROOT at $BACKUP and apply all steps (type YES): " a || true
[[ "$a" == "YES" ]] || die "Backup not confirmed"
echo "Creating backup..."
cp -a "$ROOT" "$BACKUP"

for i in "${!FROMS[@]}"; do
  locate "${FROMS[$i]}" "${TARGETS[$i]}"
  echo
  echo "=== Step ${FROMS[$i]} to ${TARGETS[$i]} ==="
  [[ "$MODE" == single ]] || cat "${SRC[@]}" > "$ARCHIVE"
  if ! tar xzf "$ARCHIVE" -C "$ROOT"; then
    echo "Patch failed. To roll back, run:" >&2
    echo "mv '$ROOT' '$ROOT.failed' && cp -a '$BACKUP' '$ROOT'" >&2
    exit 1
  fi
  echo "Step ${FROMS[$i]} to ${TARGETS[$i]} applied."
done

echo
echo "All steps applied. Verify the game version is 1.0.9 before applying any further patches."
echo
read -r -p "Run the game now? (type YES): " a || true
if [[ "$a" == "YES" ]]; then
  [[ -x "$ROOT/MDPro4.x86_64" ]] || die "Game executable not found: $ROOT/MDPro4.x86_64"
  nohup "$ROOT/MDPro4.x86_64" >/dev/null 2>&1 &
fi

