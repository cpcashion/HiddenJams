#!/bin/bash
# Real 600x600 Apple Music catalog artwork for the four listing tracks.
# Downloaded at CI time only; cover art is never committed (public repo).
set -u
mkdir -p listing-covers
while read -r id url; do
  [ -z "$id" ] && continue
  curl -fsSL --retry 3 -o "listing-covers/$id.jpg" "$url" && echo "cover $id ok" || echo "cover $id FAILED"
done <<'LIST'
1628539536 https://is1-ssl.mzstatic.com/image/thumb/Music122/v4/9d/51/fc/9d51fc1e-c386-c17f-77b7-a1936f1ce7ed/2_001_Nariman_Mamedov_-_Synthwave.jpg/600x600bb.jpg
1894082576 https://is1-ssl.mzstatic.com/image/thumb/Music211/v4/05/26/c0/0526c0c7-331e-e5eb-2453-5e9251330bf7/824296319840_cover.jpg/600x600bb.jpg
6764216626 https://is1-ssl.mzstatic.com/image/thumb/Music221/v4/b4/72/6f/b4726f44-39fb-b685-d679-71d5235583c5/605468222072_cover.jpg/600x600bb.jpg
1649061551 https://is1-ssl.mzstatic.com/image/thumb/Music112/v4/e4/dd/57/e4dd57ac-2936-a34e-ad3f-2a6f2f4ab14a/859766505478_cover.jpg/600x600bb.jpg
LIST
ls -la listing-covers
exit 0
