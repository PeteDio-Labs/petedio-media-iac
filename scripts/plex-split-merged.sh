#!/usr/bin/env bash
# plex-split-merged.sh: find library items that hold more than one file under a title and split them (PET-976).
#
# Why: Plex merged Fear Street: Part One - 1994 and Part Two - 1978 into one entry because both
# folders carried the same title and year before they were renamed. Plex keeps a match when a file
# moves, so a rename alone does not split it. Radarr's `{tmdb-<id>}` folder format
# (inventory/host_vars/radarr.yml) stops a new collision. This script undoes an existing one.
#
# Run it ON the Plex guest, as root, once per Plex server (236 home, 244 remote):
#   pct exec 236 -- bash -s -- --title "Fear Street" < scripts/plex-split-merged.sh          # read only
#   pct exec 236 -- bash -s -- --title "Fear Street" --apply --id 12345 < scripts/plex-split-merged.sh  # split that item
#
# Read only by default: it lists every item whose title contains the text and has more than one media file,
# and changes nothing. A title match is a substring ("Runner" also lists "Blade Runner"), and a movie with
# deliberate versions (4K and 1080p) also has more than one media file. So --apply needs --id <ratingKey>
# taken from the listing, splits only that item, and refuses an item whose files all sit in one folder,
# because that is versions of one film, not two films merged. After the split it scans the section and
# prints the section again so you can read the result back.
#
# The token is read from the server's own Preferences.xml, used for local calls to 127.0.0.1:32400
# and never printed. Bash 3.2 compatible. Needs curl and python3 on the guest.
set -euo pipefail

TITLE=""; SECTION_NAME="Movies"; APPLY=0; ITEM_ID=""
while [ $# -gt 0 ]; do
  case "$1" in
    --title) TITLE="${2:-}"; shift 2 ;;
    --section) SECTION_NAME="${2:-}"; shift 2 ;;
    --apply) APPLY=1; shift ;;
    --id) ITEM_ID="${2:-}"; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
[ -n "$TITLE" ] || { echo "usage: --title <text> [--section Movies] [--apply]" >&2; exit 2; }
command -v curl >/dev/null || { echo "curl is missing on this host; nothing was read" >&2; exit 1; }
command -v python3 >/dev/null || { echo "python3 is missing on this host; nothing was read" >&2; exit 1; }

PREFS="${PLEX_PREFS:-/var/lib/plexmediaserver/Library/Application Support/Plex Media Server/Preferences.xml}"
[ -r "$PREFS" ] || { echo "cannot read $PREFS; nothing was read" >&2; exit 1; }
TOKEN="$(python3 - "$PREFS" <<'PY'
import sys, xml.etree.ElementTree as ET
t = ET.parse(sys.argv[1]).getroot().get("PlexOnlineToken") or ""
sys.stdout.write(t)
PY
)"
[ -n "$TOKEN" ] || { echo "no PlexOnlineToken in Preferences.xml; nothing was read" >&2; exit 1; }
BASE="http://127.0.0.1:32400"
# The token goes in a 0600 header file, so it never shows in the process list.
HDR="$(mktemp)"; trap 'rm -f "$HDR"' EXIT; chmod 600 "$HDR"
printf 'X-Plex-Token: %s\n' "$TOKEN" > "$HDR"
api() { curl -fsS --max-time 30 -H "@$HDR" -H "Accept: application/xml" "$@"; }

SECTION_KEY="$(api "$BASE/library/sections" | python3 -c '
import sys, xml.etree.ElementTree as ET
name = sys.argv[1].lower()
hits = [d.get("key") for d in ET.parse(sys.stdin).getroot().iter("Directory") if (d.get("title") or "").lower() == name]
sys.stdout.write(hits[0] if len(hits) == 1 else "")
' "$SECTION_NAME")"
[ -n "$SECTION_KEY" ] || { echo "section \"$SECTION_NAME\" matched zero or several sections; nothing was changed" >&2; exit 1; }

list_items() {
  api -G --data-urlencode "title=$TITLE" "$BASE/library/sections/$SECTION_KEY/all" | python3 -c '
import sys, xml.etree.ElementTree as ET
needle = sys.argv[1].lower()
n = 0
for v in ET.parse(sys.stdin).getroot().iter("Video"):
    title = v.get("title") or ""
    if needle not in title.lower():
        continue
    n += 1
    media = v.findall("Media")
    files = [p.get("file") for m in media for p in m.findall("Part")]
    dirs = {f.rsplit("/", 1)[0] for f in files if f}
    print("%s\t%s\t%s\t%d\t%d\t%s" % (v.get("ratingKey"), title, v.get("year"), len(media), len(dirs), " | ".join(files)))
print("READ\t%d" % n)
' "$TITLE"
}

echo "Plex ${SECTION_NAME} (section ${SECTION_KEY}), titles containing \"${TITLE}\":"
BEFORE="$(list_items)"
{ echo "$BEFORE" | grep -v '^READ' || true; } | awk -F'\t' '{printf "  id %s  %s (%s)  media files: %s, folders: %s\n    %s\n", $1,$2,$3,$4,$5,$6}'
COUNT="$(echo "$BEFORE" | awk -F'\t' '$1=="READ"{print $2}')"
echo "Read ${COUNT} matching item(s)."
[ "${COUNT:-0}" -gt 0 ] || { echo "No item matched. Check the title and section; nothing was changed." >&2; exit 1; }

MERGED="$(echo "$BEFORE" | awk -F'\t' '$1!="READ" && $4>1 && $5>1{print $1}')"
if [ -z "$MERGED" ]; then echo "No matching item holds files from more than one folder, so there is nothing to split."; exit 0; fi
echo "Item(s) that look merged (files in more than one folder): $(echo $MERGED)"
[ "$APPLY" -eq 1 ] || { echo "Read only. To split one, read the listing, then add --apply --id <id>."; exit 0; }
[[ "$ITEM_ID" =~ ^[0-9]+$ ]] || { echo "--apply needs --id <ratingKey> from the listing, so nothing was changed." >&2; exit 2; }
case " $(echo $MERGED) " in *" $ITEM_ID "*) ;; *) echo "item $ITEM_ID is not one of the merged items above, so nothing was changed." >&2; exit 2 ;; esac

api -X PUT "$BASE/library/metadata/$ITEM_ID/split" >/dev/null
echo "Split item $ITEM_ID."
api -X GET "$BASE/library/sections/$SECTION_KEY/refresh" >/dev/null
echo "Asked Plex to scan section $SECTION_KEY. Wait a minute, then run this script again without --apply and read the result."
