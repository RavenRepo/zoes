#!/bin/sh
# Uploads release files to the R2 bucket behind https://dl.zoes.dev, under v<version>/ or latest/ (ADR 0004).
# Usage: scripts/upload-r2.sh <v<version>|latest> <file>...    e.g. v0.1.0 Zoes.dmg Zoes.dmg.sha256
# Needs the aws CLI and the bucket's S3 credentials in AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY.
set -eu
ENDPOINT=https://13b0c059835249856f1f6fdf715e4c8b.r2.cloudflarestorage.com
BUCKET=zoes-downloads
# aws fails on an AWS_PROFILE missing from this machine's config, even with the key variables set.
unset AWS_PROFILE

usage() {
  echo "usage: scripts/upload-r2.sh <v<version>|latest> <file>..." >&2
  exit 2
}
[ $# -ge 2 ] || usage
case "$1" in
  latest) CACHE="public, max-age=300" ;;
  v[0-9]*) CACHE="public, max-age=31536000, immutable" ;;
  *) usage ;;
esac
DIR=$1
shift

for file in "$@"; do
  AWS_DEFAULT_REGION=auto aws s3 cp "$file" "s3://$BUCKET/$DIR/$(basename "$file")" --endpoint-url "$ENDPOINT" --cache-control "$CACHE" --only-show-errors
done
