#!/usr/bin/env bash
# Renders every mock cell to a PNG (qariah-uxd step 4).
set -euo pipefail
CH="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
M="$(cd "$(dirname "$0")/mocks" && pwd)"
shot() { "$CH" --headless=new --disable-gpu --hide-scrollbars --window-size="$1" --virtual-time-budget=4000 --screenshot="$M/$2" "file://$M/$3" 2>/dev/null; }
for opt in A B; do
  shot 360,760 "$opt-light-a10s.png" "$opt.html?theme=light&w=a10s"
  shot 360,760 "$opt-dark-a10s.png" "$opt.html?theme=dark&w=a10s"
  shot 393,852 "$opt-light-iphone.png" "$opt.html?theme=light&w=iphone"
  shot 393,852 "$opt-dark-iphone.png" "$opt.html?theme=dark&w=iphone"
  shot 360,760 "$opt-rtl-a10s.png" "$opt.html?theme=light&w=a10s&dir=rtl"
done
shot 360,320 notification-en.png "A.html?theme=light&w=a10s&screen=notification"
shot 360,320 notification-ar.png "A.html?theme=light&w=a10s&dir=rtl&screen=notification"
