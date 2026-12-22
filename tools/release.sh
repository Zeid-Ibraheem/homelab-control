#!/usr/bin/env bash
# Prépare une nouvelle version de l'application : tools/release.sh patch|minor|major
#   patch : 0.1.0 → 0.1.1 (corrections)   minor : 0.1.0 → 0.2.0 (nouveautés)   major : 0.1.0 → 1.0.0
# Change la version (un seul endroit : app/pubspec.yaml), date le CHANGELOG,
# crée le commit « Version X.Y.Z » et l'étiquette annotée vX.Y.Z. N'envoie rien.
# Ensuite, « git push --follow-tags origin main » : GitHub construit l'APK
# signé et le publie, Obtainium le propose sur le téléphone.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

type="${1:-}"
case "$type" in patch|minor|major) ;; *) echo "Usage : tools/release.sh patch|minor|major"; exit 2 ;; esac
[ -z "$(git status --porcelain)" ] || { echo "Modifications non enregistrées : commit d'abord."; exit 1; }
[ "$(git branch --show-current)" = main ] || { echo "Il faut être sur la branche main."; exit 1; }

PUBSPEC=app/pubspec.yaml
actuelle="$(sed -n -E 's/^version: *([0-9]+\.[0-9]+\.[0-9]+).*/\1/p' "$PUBSPEC")"
[ -n "$actuelle" ] || { echo "Version introuvable dans $PUBSPEC (ligne « version: X.Y.Z+1 »)."; exit 1; }
IFS=. read -r ma mi pa <<< "$actuelle"
case "$type" in
  patch) pa=$((pa + 1)) ;;
  minor) mi=$((mi + 1)); pa=0 ;;
  major) ma=$((ma + 1)); mi=0; pa=0 ;;
esac
nouvelle="$ma.$mi.$pa"
! git rev-parse -q --verify "refs/tags/v$nouvelle" >/dev/null || { echo "L'étiquette v$nouvelle existe déjà."; exit 1; }

# Le numéro interne d'Android (après le +) est remplacé par GitHub à la publication.
sed -i -E "s/^version: .*/version: $nouvelle+1/" "$PUBSPEC"
sed -i "s/^## \[Non publié\]$/## [Non publié]\n\n## [$nouvelle] - $(date +%Y-%m-%d)/" CHANGELOG.md

git commit -q -am "Version $nouvelle"
git tag -a "v$nouvelle" -m "Version $nouvelle"
echo "Version $nouvelle prête (commit + étiquette v$nouvelle)."
echo "Pour publier : git push --follow-tags origin main"
