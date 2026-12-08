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
#   pct exec 236 -- bash -s -- --title "Fear Street" --apply < scripts/plex-split-merged.sh  # split, then scan
#
# Read only by default: it lists every item whose title matches and has more than one media file, and
# changes nothing. --apply splits each merged item with PUT /library/metadata/<ratingKey>/split, then
# asks Plex to scan the section, then prints the section again so you can read the result back.
#
# The token is read from the server's own Preferences.xml, used for local calls to 127.0.0.1:32400
# and never printed. Bash 3.2 compatible. Needs curl and python3 on the guest.
set -euo pipefail

TITLE=""; SECTION_NAME="Movies"; APPLY=0
while [ $# -gt 0 ]; do
  case "$1" in
    --title) TITLE="${2:-}"; shift 2 ;;
    --section) SECTION_NAME="${2:-}"; shift 2 ;;
    --apply) APPLY=1; shift ;;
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
api() { curl -fsS --max-time 30 -H "X-Plex-Token: $TOKEN" -H "Accept: application/xml" "$@"; }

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
    print("%s\t%s\t%s\t%d\t%s" % (v.get("ratingKey"), title, v.get("year"), len(media), " | ".join(files)))
print("READ\t%d" % n)
' "$TITLE"
}

echo "Plex ${SECTION_NAME} (section ${SECTION_KEY}), titles containing \"${TITLE}\":"
BEFORE="$(list_items)"
echo "$BEFORE" | grep -v '^READ' | awk -F'\t' '{printf "  id %s  %s (%s)  media files: %s\n    %s\n", $1,$2,$3,$4,$5}'
COUNT="$(echo "$BEFORE" | awk -F'\t' '$1=="READ"{print $2}')"
echo "Read ${COUNT} matching item(s)."
[ "${COUNT:-0}" -gt 0 ] || { echo "No item matched. Check the title and section; nothing was changed." >&2; exit 1; }

MERGED="$(echo "$BEFORE" | awk -F'\t' '$1!="READ" && $4>1{print $1}')"
if [ -z "$MERGED" ]; then echo "No matching item holds more than one media file, so there is nothing to split."; exit 0; fi
echo "Merged item(s) to split: $(echo $MERGED)"
[ "$APPLY" -eq 1 ] || { echo "Read only. Add --apply to split them."; exit 0; }

for id in $MERGED; do
  api -X PUT "$BASE/library/metadata/$id/split" >/dev/null
  echo "Split item $id."
done
api -X GET "$BASE/library/sections/$SECTION_KEY/refresh" >/dev/null
echo "Asked Plex to scan section $SECTION_KEY. Wait a minute, then run this script again without --apply and read the result."
