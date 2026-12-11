#!/usr/bin/env bash
# Tells IndexNow engines (Bing, Yandex, Seznam, ...) that the site changed, so new posts are crawled sooner.
# Runs after deploy and reads the live sitemaps, so it only announces URLs that are really online.
# Usage: scripts/indexnow.sh [site-url]   (default: https://taekwondopedropovoa.pt)
set -euo pipefail

site="${1:-https://taekwondopedropovoa.pt}"
site="${site%/}"
host="${site#https://}"

# The key is the single 32-hex-char .txt file in static/ (served at the site root).
mapfile -t keys < <(find static -maxdepth 1 -regextype posix-extended -regex '.*/[0-9a-f]{32}\.txt' -printf '%f\n')
if [ "${#keys[@]}" -ne 1 ]; then
  echo "indexnow: expected exactly one key file static/<32 hex>.txt, found ${#keys[@]}" >&2
  exit 1
fi
key="${keys[0]%.txt}"

served="$(curl -fsS "$site/$key.txt")"
if [ "$served" != "$key" ]; then
  echo "indexnow: $site/$key.txt does not serve the key yet" >&2
  exit 1
fi

# Sitemap index -> per-language sitemaps -> page URLs.
sitemaps="$(curl -fsS "$site/sitemap.xml" | grep -o '<loc>[^<]*' | sed 's/<loc>//')"
urls="$(for s in $sitemaps; do curl -fsS "$s" | grep -o '<loc>[^<]*' | sed 's/<loc>//'; done | sort -u)"
count="$(printf '%s\n' "$urls" | grep -c . || true)"
if [ "$count" -eq 0 ]; then
  echo "indexnow: no URLs found in $site/sitemap.xml" >&2
  exit 1
fi

payload="$(printf '%s\n' "$urls" | python3 -c '
import json, sys
host, key, site = sys.argv[1:4]
urls = [u for u in sys.stdin.read().split() if u]
print(json.dumps({"host": host, "key": key, "keyLocation": f"{site}/{key}.txt", "urlList": urls}))
' "$host" "$key" "$site")"

code="$(curl -sS -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json; charset=utf-8' \
  --data "$payload" https://api.indexnow.org/indexnow)"
echo "indexnow: sent $count URLs, HTTP $code"
# 200 = accepted, 202 = accepted pending key check; anything else is a real failure.
case "$code" in 200|202) ;; *) exit 1 ;; esac
