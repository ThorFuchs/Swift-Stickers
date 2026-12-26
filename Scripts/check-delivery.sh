#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Checks the delivery index, then lists, exports and installs the generated sample pack as a
# maintainer and a host would.
# Usage: Scripts/check-delivery.sh [<new work folder>]
set -eu
cd "$(dirname "$0")/.."
work=${1:-$(mktemp -d)/delivery}
if [ -e "$work" ]; then echo "$work exists; name a new folder" >&2; exit 1; fi
mkdir -p "$work"
index() { python3 Tools/build_delivery_index.py --catalog "$work/catalog.json" --index "$work/index.json" "$@"; }

python3 Tools/build_delivery_index.py verify
swift run --package-path Clients/ResourceDeliveryClient sticker-delivery prepare "$work"
if index add "$work/mixed"; then echo "FAIL a pack with test data was listed" >&2; exit 1; fi
index add "$work/admitted"
index verify
index export "$work" "$work/admitted"
swift run --package-path Clients/ResourceDeliveryClient sticker-delivery load "$work" "$work/store"
