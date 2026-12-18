#!/bin/bash
# Build a signed IntuosDriver.app and copy it to the project root (./IntuosDriver.app, ignored by git).
#
# Usage: scripts/build-app.sh [--debug] [--run]
#   --debug  build the Debug configuration (default: Release)
#   --run    quit a running copy of the driver, then launch the new build
#
# Environment:
#   DEVELOPMENT_TEAM=XXXXXXXXXX  Apple team to sign with (default: the team set in the Xcode project)
#
# The app must be signed with a stable identity: macOS ties the Accessibility permission to the signature,
# and an unsigned / ad-hoc build is silently refused (no cursor movement, no clicks).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG=Release
RUN=0
for arg in "$@"; do
    case "$arg" in
        --debug) CONFIG=Debug ;;
        --run) RUN=1 ;;
        -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unknown option: $arg" >&2; exit 2 ;;
    esac
done

BUNDLE_ID=dev.local.IntuosDriver
DERIVED="$ROOT/build/DerivedData"
BUILT="$DERIVED/Build/Products/$CONFIG/IntuosDriver.app"
DEST="$ROOT/IntuosDriver.app"

extra=()
[[ -n "${DEVELOPMENT_TEAM:-}" ]] && extra+=("DEVELOPMENT_TEAM=$DEVELOPMENT_TEAM")

echo "==> Building $CONFIG"
xcodebuild -project "$ROOT/IntuosDriver.xcodeproj" -scheme IntuosDriver -configuration "$CONFIG" \
    -destination 'generic/platform=macOS' -derivedDataPath "$DERIVED" ${extra[@]+"${extra[@]}"} \
    -quiet build

echo "==> Checking signature"
codesign --verify --strict --deep "$BUILT"
info="$(codesign -dvv "$BUILT" 2>&1)"
team="$(sed -n 's/^TeamIdentifier=//p' <<<"$info")"
ident="$(sed -n 's/^Identifier=//p' <<<"$info")"
if grep -q 'Signature=adhoc' <<<"$info" || [[ -z "$team" || "$team" == "not set" ]]; then
    echo "error: the app is ad-hoc signed (no team). Accessibility permission will not stick." >&2
    echo "       Set a team in Xcode (target > Signing & Capabilities) or pass DEVELOPMENT_TEAM=XXXXXXXXXX." >&2
    exit 1
fi
if [[ "$ident" != "$BUNDLE_ID" ]]; then
    echo "error: signing identifier is '$ident', expected '$BUNDLE_ID'." >&2
    exit 1
fi
echo "    $ident, team $team, $(sed -n 's/^Authority=//p' <<<"$info" | head -1)"

if [[ $RUN -eq 1 ]] && pgrep -x IntuosDriver >/dev/null; then
    echo "==> Quitting the running driver"
    osascript -e "quit app id \"$BUNDLE_ID\"" >/dev/null 2>&1 || true
    for _ in {1..20}; do pgrep -x IntuosDriver >/dev/null || break; sleep 0.25; done
    pkill -x IntuosDriver 2>/dev/null || true
fi

echo "==> Copying to $DEST"
rm -rf "$DEST"
ditto "$BUILT" "$DEST"

if [[ $RUN -eq 1 ]]; then
    echo "==> Launching"
    open "$DEST"
fi

cat <<EOF
Done: $DEST
If the cursor does not move, check System Settings > Privacy & Security > Accessibility.
After a change of signing identity, remove the old IntuosDriver entry (or run
'tccutil reset Accessibility $BUNDLE_ID') and enable it again.
EOF
