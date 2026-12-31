
#!/usr/bin/env bash
# Safe deployment for the Angular portfolio on Hostinger.

set -Eeuo pipefail
export LC_ALL=C

usage() {
  echo "Usage: bash deploy-portfolio.sh /absolute/path/portfolio-release.zip --preview|--deploy|--cleanup"
  exit 2
}

[[ $# -eq 2 ]] || usage

ZIP="$1"
MODE="$2"

case "$MODE" in
  --preview|--deploy|--cleanup) ;;
  *) usage ;;
esac

[[ "$ZIP" = /* && -f "$ZIP" ]] || {
  echo "Release ZIP not found at absolute path." >&2
  exit 1
}

ROOT="$HOME/domains/selim-ozbek.de/public_html/portfolio"
STATE="$HOME/portfolio-deploy-state"
BACKUPS="$STATE/backups"
CURRENT="$STATE/current-root-files.txt"

[[ -d "$ROOT" && -f "$ROOT/index.html" ]] || {
  echo "Website directory not found: $ROOT" >&2
  exit 1
}

[[ -f "$ROOT/contact.php" && -f "$ROOT/.htaccess" ]] || {
  echo "Protected website files missing. Aborting." >&2
  exit 1
}

for cmd in unzip tar mktemp cmp find cp sort comm grep sha256sum tee rm mkdir mv; do
  command -v "$cmd" >/dev/null || {
    echo "Missing command: $cmd" >&2
    exit 1
  }
done

mkdir -p "$STATE" "$BACKUPS"
chmod 700 "$STATE" "$BACKUPS"

STAGE="$(mktemp -d "$STATE/stage.XXXXXXXX")"

cleanup_stage() {
  if [[ -n "${STAGE:-}" && -d "$STAGE" ]]; then
    rm -rf -- "$STAGE"
  fi
}

trap cleanup_stage EXIT

echo "--- Extracting release ---"

unzip -q "$ZIP" -d "$STAGE"

[[ -s "$STAGE/index.html" ]] || {
  echo "index.html missing in release." >&2
  exit 1
}

[[ -s "$STAGE/_deploy-root-files.txt" ]] || {
  echo "Release manifest missing." >&2
  exit 1
}

[[ ! -e "$STAGE/contact.php" && ! -e "$STAGE/.htaccess" ]] || {
  echo "Release contains protected files." >&2
  exit 1
}

if find "$STAGE" -type l | grep -q .; then
  echo "Symbolic links are not allowed in release." >&2
  exit 1
fi

# Normalize the manifest to deterministic Linux sorting.
sort -u "$STAGE/_deploy-root-files.txt" > "$STAGE/manifest.sorted"

[[ -s "$STAGE/manifest.sorted" ]] || {
  echo "Manifest is empty." >&2
  exit 1
}

# Validate every declared hashed frontend asset.
while IFS= read -r name; do
  if [[ ! "$name" =~ ^(main|chunk)-[A-Za-z0-9_-]+\.js$|^styles-[A-Za-z0-9_-]+\.css$ ]]; then
    echo "Invalid filename in manifest: $name" >&2
    exit 1
  fi

  [[ -f "$STAGE/$name" ]] || {
    echo "Manifest file missing: $name" >&2
    exit 1
  }
done < "$STAGE/manifest.sorted"

# Verify the manifest covers all hashed root assets.
find "$STAGE" -maxdepth 1 -type f \
  \( -name 'main-*.js' -o -name 'chunk-*.js' -o -name 'styles-*.css' \) \
  -printf '%f\n' | sort -u > "$STAGE/staged-root-files.sorted"

cmp -s "$STAGE/manifest.sorted" "$STAGE/staged-root-files.sorted" || {
  echo "Release manifest does not match release assets." >&2
  exit 1
}

echo "--- Build files ---"
cat "$STAGE/manifest.sorted"

# Locate older hashed files without deleting anything.
find "$ROOT" -maxdepth 1 -type f \
  \( -name 'main-*.js' -o -name 'chunk-*.js' -o -name 'styles-*.css' \) \
  -printf '%f\n' | sort -u > "$STAGE/root-files.sorted"

comm -23 \
  "$STAGE/root-files.sorted" \
  "$STAGE/manifest.sorted" \
  > "$STAGE/stale-files.txt"

echo "--- Files currently in webroot but absent from this release ---"
cat "$STAGE/stale-files.txt"

if [[ "$MODE" == --preview ]]; then
  echo "PREVIEW ONLY. No website files changed."
  exit 0
fi

if [[ "$MODE" == --deploy ]]; then
  DATE="$(date -u +%Y%m%dT%H%M%SZ)"
  BACKUP="$BACKUPS/portfolio-$DATE.tar.gz"

  echo "--- Creating backup ---"
  echo "$BACKUP"

  tar -czf "$BACKUP" \
    -C "$(dirname "$ROOT")" \
    "$(basename "$ROOT")"

  [[ -s "$BACKUP" ]] || {
    echo "Backup failed. Aborting." >&2
    exit 1
  }

  tar -tzf "$BACKUP" >/dev/null || {
    echo "Backup verification failed. Aborting." >&2
    exit 1
  }

  echo "--- Installing frontend files ---"

  # Install only frontend files. Never overwrite PHP or .htaccess.
  find "$STAGE" -type f -print0 |
    while IFS= read -r -d '' file; do
      rel="${file#"$STAGE/"}"

      case "$rel" in
        _deploy-root-files.txt|manifest.sorted|\
        staged-root-files.sorted|root-files.sorted|stale-files.txt)
          continue
          ;;
        contact.php|.htaccess)
          echo "Protected file detected: $rel" >&2
          exit 1
          ;;
      esac

      target="$ROOT/$rel"
      mkdir -p "$(dirname "$target")"
      cp -p -- "$file" "$target"
    done

  echo "--- Verifying installed files ---"

  # A regular pipe avoids unsupported /dev/fd process substitution.
  find "$STAGE" -type f -print0 |
    while IFS= read -r -d '' file; do
      rel="${file#"$STAGE/"}"

      case "$rel" in
        _deploy-root-files.txt|manifest.sorted|\
        staged-root-files.sorted|root-files.sorted|stale-files.txt)
          continue
          ;;
      esac

      cmp -s -- "$file" "$ROOT/$rel" || {
        echo "Verification failed: $rel" >&2
        exit 1
      }
    done

  # Save the active manifest only after successful verification.
  cp -p "$STAGE/manifest.sorted" "$STATE/current-root-files.new"
  mv -f "$STATE/current-root-files.new" "$CURRENT"

  echo "DEPLOYMENT VERIFIED locally on server."
  echo "Old hashed files were NOT deleted."
  echo "Backup: $BACKUP"
  echo "Test the live website before running --cleanup."
  exit 0
fi

# Cleanup is always a separate operation.
echo "--- Checking cleanup safety ---"

[[ -s "$CURRENT" ]] || {
  echo "No verified deployment manifest. Cleanup refused." >&2
  exit 1
}

cmp -s "$CURRENT" "$STAGE/manifest.sorted" || {
  echo "Release differs from active manifest. Cleanup refused." >&2
  exit 1
}

cmp -s "$STAGE/index.html" "$ROOT/index.html" || {
  echo "Live index.html differs. Cleanup refused." >&2
  exit 1
}

while IFS= read -r name; do
  [[ -f "$ROOT/$name" ]] && cmp -s "$STAGE/$name" "$ROOT/$name" || {
    echo "Current asset missing or changed: $name" >&2
    exit 1
  }
done < "$CURRENT"

[[ -n "$(find "$BACKUPS" -maxdepth 1 -type f \
  -name 'portfolio-*.tar.gz' -print -quit)" ]] || {
  echo "No backups found. Cleanup refused." >&2
  exit 1
}

if [[ ! -s "$STAGE/stale-files.txt" ]]; then
  echo "Nothing to clean."
  exit 0
fi

echo "--- Removing obsolete hashed files ---"

while IFS= read -r name; do
  [[ "$name" =~ ^(main|chunk)-[A-Za-z0-9_-]+\.js$|^styles-[A-Za-z0-9_-]+\.css$ ]] || {
    echo "Unexpected filename. Cleanup aborted." >&2
    exit 1
  }

  rm -- "$ROOT/$name"
  echo "Removed: $name"
done < "$STAGE/stale-files.txt"

echo "Cleanup complete."
echo "Protected PHP files, .htaccess, folders and backups untouched."
