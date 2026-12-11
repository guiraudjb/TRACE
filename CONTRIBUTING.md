# Contribuer à TRACE / reprendre le code

TRACE est publié sous une démarche « Public Money, Public Code » (licence
**CC BY-NC-SA**) pour que toute structure publique puisse le reprendre. Ce guide
s'adresse à un développeur qui reprend ou fait évoluer le projet.

## Principe directeur

**La sécurité ne doit jamais casser un flux de travail métier légitime.** Avant de
restreindre une capacité, vérifier qu'elle ne correspond pas à une fonction prévue
(voir [`SECURITY.md`](SECURITY.md) → « Comportements par conception »). Exemple : le
traitement de masse par import est **voulu** ; le brider dégraderait l'outil.

## Architecture en bref

- **Pas d'étape de build** côté front : SPA monolithique en Vanilla JS + DSFR
  (`app.js`). Pas de Webpack, pas de npm.
- **Logique métier en base** : PostgreSQL (triggers, fonctions RPC, RBAC) exposé par
  **PostgREST**, derrière **Nginx**. Pas de serveur applicatif intermédiaire.
- Détails du modèle de données et des droits : **Dossier d'Architecture BDD** (onglet
  « À propos » de l'application, PDF embarqué).

## Où se trouve quoi

| Élément | Chemin |
|---|---|
| Schéma SQL de référence | `build/trace-server/usr/share/trace/schema.sql` |
| Migrations (une par version) | `build/trace-server/usr/share/trace/migrations/<version>.sql` |
| Front-end | `build/trace-server/var/www/html/TRACE/` (`app.js`, `index.html`) |
| Référentiels CSV | `build/trace-server/usr/share/trace/` (lieux, structures, gabarits ; sous-dossiers départementaux) |
| Générateurs de documentation (PDF) | `build/generate_*.py` + `build/pdf_commun.py` |
| Scripts et métadonnées des paquets | `build/<paquet>/DEBIAN/` |
| SBOM | `sbom/trace-sbom-cyclonedx.json` |

## Faire évoluer le schéma

Le schéma est modifié **à deux endroits cohérents** :

1. `schema.sql` — pour une **installation neuve** ;
2. un nouveau fichier `migrations/<nouvelle_version>.sql` — pour les **mises à jour**
   d'une base existante.

Règles :
- Les migrations doivent être **idempotentes** (`CREATE OR REPLACE`, `DROP … IF EXISTS`
  puis `CREATE`, `REVOKE`/`GRANT`…) et encadrées par `BEGIN`/`COMMIT`.
- Le `postinst` applique automatiquement les migrations dont la version est supérieure
  à la version installée, et conserve la base existante.
- L'outil de restauration **rejoue** les migrations après un `restore` : une migration
  rejouée sur une base déjà à jour ne doit donc rien casser.

## Régénérer la documentation PDF

Les PDF sont générés depuis Python (`fpdf2`) — jamais édités à la main.

```bash
cd build
uv venv && uv pip install fpdf2          # ou : python3 -m venv .venv && pip install fpdf2
# polices DejaVu attendues dans /usr/share/fonts/truetype/dejavu/
python generate_guide_admin_pdf.py       # etc. pour chaque générateur
```

## Reconstruire les paquets Debian

```bash
cd build
./build.sh trace-server                  # un paquet précis (liste possible)
./build.sh                               # tous les paquets

# Variantes par département (référentiels propres à chaque département) :
OUT=../trace-debs-departements        ./build-departements.sh
OUT=../trace-debs-departements-ecole  ./build-departements-ecole.sh
```

La construction est **reproductible** (`SOURCE_DATE_EPOCH` figé sur le dernier commit,
fichiers en `root:root`).

## Versionnage et publication d'une release

1. Incrémenter `Version:` dans `build/<paquet>/DEBIAN/control` à **chaque** changement
   des fichiers embarqués ou des scripts du paquet.
2. Mettre à jour le **SBOM** (version du composant, éventuelles vulnérabilités
   `TRACE-AAAA-NNN`).
3. Reconstruire les paquets concernés.
4. Taguer (`vX.Y.Z`) et créer la *release* GitHub en y joignant **les paquets `.deb`
   et le SBOM**.

## Convention de nommage mobiTrace → TRACE

L'application s'appelle **TRACE**. Dans les **textes visibles** (interface, docs), on
écrit « TRACE ». En revanche, certains **identifiants techniques historiques** gardent
le préfixe `mobitrace` (service `mobitrace-print`, prison Fail2Ban `mobitrace-login`,
chemin `/opt/mobitrace-print`, script `mobitrace_backup_survey.sh`) : **ne pas les
renommer** sans migration des installations existantes, sous peine de laisser des
services orphelins.

## Signaler un problème de sécurité

Voir [`SECURITY.md`](SECURITY.md) (divulgation coordonnée via le canal privé GitHub).
