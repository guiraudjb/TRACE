#!/bin/bash
# Construit un paquet trace-server PERSONNALISÉ PAR DÉPARTEMENT.
#
# Principe : les référentiels lieux.csv et structures.csv propres à un département
# sont stockés dans usr/share/trace/<NN>/. Pour chaque département, on fabrique une
# copie du paquet où ces deux fichiers deviennent les référentiels actifs à la racine
# de usr/share/trace/ ; le postinst (inchangé) les charge à l'installation.
#
#   ./build-departements.sh                 -> tous les départements (sous-dossiers numériques)
#   ./build-departements.sh 93 94           -> seulement ceux nommés
#   OUT=/chemin ./build-departements.sh 93  -> dossier de sortie (défaut : ~/trace-debs-departements)
#
# Chaque paquet :
#   - garde le MÊME nom (trace-server) et la même version que le paquet standard ;
#   - ne contient QUE les données de son département (les autres <NN>/, vierge/,
#     OLD BASE ÉCOLE/ et les scripts .py de développement sont retirés) ;
#   - démarre avec un inventaire VIDE (mobiliers.csv = en-tête seul) ;
#   - porte un marqueur /usr/share/trace/DEPARTEMENT (= le code) et une Description suffixée ;
#   - est produit sous le nom de fichier trace-server_<version>_<NN>_all.deb.
#
# Construction reproductible (dates figées sur le dernier commit), fichiers en root:root.
set -euo pipefail
cd "$(dirname "$0")"                      # .../TRACE/build
SRC=trace-server
SHARE="$SRC/usr/share/trace/"
OUT="${OUT:-$HOME/trace-debs-departements-ecole}"
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(git log -1 --format=%ct 2>/dev/null || date +%s)}"

version=$(sed -n 's/^Version:[[:space:]]*//p' "$SRC/DEBIAN/control")
arch=$(sed -n 's/^Architecture:[[:space:]]*//p' "$SRC/DEBIAN/control")

# Liste des départements : arguments, sinon tous les sous-dossiers purement numériques.
if [ "$#" -gt 0 ]; then DEPTS=("$@"); else
  mapfile -t DEPTS < <(cd "$SHARE" && for d in */; do d=${d%/}; [[ $d =~ ^[0-9]+$ ]] && echo "$d"; done | sort)
fi
[ "${#DEPTS[@]}" -gt 0 ] || { echo "Aucun département trouvé dans $SHARE" >&2; exit 1; }

mkdir -p "$OUT"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
echo "Version $version — sortie : $OUT"

for dep in "${DEPTS[@]}"; do
  [ -f "$SHARE/$dep/lieux.csv" ] && [ -f "$SHARE/$dep/structures.csv" ] \
    || { echo "  ✗ $dep : lieux.csv/structures.csv manquants, ignoré" >&2; continue; }

  stage="$TMP/$dep"
  # Copie de travail du paquet (l'arbre git n'est jamais modifié).
  cp -a "$SRC" "$stage"
  sh="$stage/usr/share/trace"

  # 1. référentiels du département -> racine (fichiers actifs chargés par le postinst)
  cp -a "$SHARE/$dep/lieux.csv"      "$sh/lieux.csv"
  cp -a "$SHARE/$dep/structures.csv" "$sh/structures.csv"

  # 2. inventaire base école (en-tête seul)
  cat "$SHARE/$dep/mobiliers.csv" > "$sh/mobiliers.csv"

  # 3. ne garder que les données de CE département : retirer les autres sous-dossiers,
  #    les dossiers de démonstration et les scripts de développement.
  ( cd "$sh" && for d in */; do d=${d%/}; [ "$d" = migrations ] && continue; rm -rf -- "$d"; done )
  rm -rf "$sh/OLD BASE ÉCOLE" "$sh/vierge"
  rm -f  "$sh"/*.py

  # 4. marqueur de département (vérifiable par : cat /usr/share/trace/DEPARTEMENT)
  printf '%s\n' "$dep" > "$sh/DEPARTEMENT"

  # 5. Description suffixée (le nom et la version du paquet restent identiques)
  sed -i "/^Description:/ s/$/ — référentiels du département $dep/" "$stage/DEBIAN/control"

  # 6. construction (root:root, dates reproductibles)
  chmod -R go-w "$stage"
  dpkg-deb --root-owner-group -Zxz --build "$stage" "$OUT/trace-server_${version}_${dep}_ecole_${arch}.deb" >/dev/null
  echo "  ✓ département $dep : trace-server_${version}_${dep}_ecole_${arch}.deb"
done

echo "Terminé. Installer sur un serveur : sudo apt install ./trace-server_${version}_<NN>_ecole_${arch}.deb"
