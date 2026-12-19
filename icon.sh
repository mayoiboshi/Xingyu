set -eu
tmp=$(mktemp -d)
icons="$tmp/Star.iconset"
mkdir "$icons"
for n in 16 32 128 256 512; do
  sips -z "$n" "$n" Star.png --out "$icons/icon_${n}x$n.png" >/dev/null
  sips -z "$((2*n))" "$((2*n))" Star.png --out "$icons/icon_${n}x$n@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$1/Resources/Star.icns"
rm -r "$icons"
rmdir "$tmp"
