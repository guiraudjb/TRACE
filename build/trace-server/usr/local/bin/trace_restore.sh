#!/bin/bash
BACKUP_DIR="/mnt/savetrace"
DB_NAME="parc_mobilier"
ITEMS_PER_PAGE=10

if [ "$EUID" -ne 0 ] && [ "$(whoami)" != "postgres" ]; then
  echo -e "\e[31mErreur : Ce script doit être exécuté avec 'su' ou par l'utilisateur 'postgres'.\e[0m"
  exit 1
fi

echo -e "\n\e[1;34m=== OUTIL DE RESTAURATION DE LA BASE DE DONNÉES TRACE ===\e[0m"

mapfile -t BACKUPS < <(find "$BACKUP_DIR" -maxdepth 1 -type f -name "*.dump" -printf "%T@ %p\n" | sort -nr | cut -d' ' -f2-)
TOTAL_BACKUPS=${#BACKUPS[@]}

if [ "$TOTAL_BACKUPS" -eq 0 ]; then
    echo -e "\e[33mAucune sauvegarde trouvée dans $BACKUP_DIR.\e[0m"
    exit 0
fi

afficher_page() {
    local PAGE=$1
    local START=$(( (PAGE - 1) * ITEMS_PER_PAGE ))
    local END=$(( START + ITEMS_PER_PAGE - 1 ))
    local TOTAL_PAGES=$(( (TOTAL_BACKUPS + ITEMS_PER_PAGE - 1) / ITEMS_PER_PAGE ))
    echo -e "\n\e[1;36mSauvegardes disponibles (Page $PAGE/$TOTAL_PAGES) :\e[0m"
    echo "--------------------------------------------------------"
    for i in $(seq "$START" "$END"); do
        if [ "$i" -lt "$TOTAL_BACKUPS" ]; then
            FILE_PATH="${BACKUPS[$i]}"
            printf "\e[1;33m[%2d]\e[0m %-30s | %-8s | %s\n" "$((i + 1))" "$(basename "$FILE_PATH")" "$(du -h "$FILE_PATH" | cut -f1)" "$(stat -c "%y" "$FILE_PATH" | cut -d'.' -f1)"
        fi
    done
    echo "--------------------------------------------------------"
}

CURRENT_PAGE=1
TOTAL_PAGES=$(( (TOTAL_BACKUPS + ITEMS_PER_PAGE - 1) / ITEMS_PER_PAGE ))
while true; do
    afficher_page "$CURRENT_PAGE"
    echo -e "\nEntrez le \e[1;33mnuméro\e[0m du fichier à restaurer,"
    [ "$CURRENT_PAGE" -lt "$TOTAL_PAGES" ] && echo -e "tapez \e[1;32ms\e[0m (Suivant),"
    [ "$CURRENT_PAGE" -gt 1 ] && echo -e "tapez \e[1;32mp\e[0m (Précédent),"
    echo -e "ou \e[1;31mq\e[0m pour Quitter."
    read -rp "Choix : " CHOIX
    case $CHOIX in
        [qQ]) exit 0 ;;
        [sS]) [ "$CURRENT_PAGE" -lt "$TOTAL_PAGES" ] && ((CURRENT_PAGE++)) ;;
        [pP]) [ "$CURRENT_PAGE" -gt 1 ] && ((CURRENT_PAGE--)) ;;
        *)
            if [[ "$CHOIX" =~ ^[0-9]+$ ]] && [ "$CHOIX" -ge 1 ] && [ "$CHOIX" -le "$TOTAL_BACKUPS" ]; then
                SELECTED_FILE="${BACKUPS[$((CHOIX - 1))]}"
                break
            fi
            ;;
    esac
done

echo -e "\n\e[1;31m/!\\ ATTENTION /!\\\e[0m Restauration de : \e[1m$(basename "$SELECTED_FILE")\e[0m"
read -rp "Confirmer l'écrasement de '$DB_NAME' ? (Tapez OUI) : " CONFIRM
if [ "$CONFIRM" != "OUI" ]; then echo "Annulé."; exit 0; fi

sudo -u postgres psql -c "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = '$DB_NAME' AND pid <> pg_backend_pid();"
sudo -u postgres pg_restore --clean --if-exists -d "$DB_NAME" "$SELECTED_FILE"

if [ $? -ne 0 ]; then echo -e "\n\e[1;31m=== ERREUR LORS DE LA RESTAURATION ===\e[0m"; exit 1; fi

echo -e "\n\e[1;32m=== RESTAURATION TERMINÉE ===\e[0m"

# Ré-application des migrations de schéma (1.0.6).
# Une sauvegarde contient l'intégralité du schéma (droits, fonctions, triggers) tel
# qu'il était à la date du dump. Restaurer un dump antérieur réintroduirait donc les
# correctifs de sécurité au niveau base déjà livrés (ex. accès anonyme à l'inventaire,
# droits d'un agent, politique de mot de passe, garde-fous de suppression). Les
# migrations étant idempotentes, on les rejoue toutes dans l'ordre : la base restaurée
# est ainsi toujours réalignée sur l'état de sécurité de la version installée, quelle
# que soit l'ancienneté de la sauvegarde.
MIGRATIONS_DIR="/usr/share/trace/migrations"
echo "Ré-application des migrations de schéma (alignement sur la version installée)..."
for MIGRATION in $(ls "$MIGRATIONS_DIR"/*.sql 2>/dev/null | sort -V); do
    echo "  -> $(basename "$MIGRATION" .sql)"
    if ! sudo -u postgres psql -v ON_ERROR_STOP=1 -q -d "$DB_NAME" -f "$MIGRATION"; then
        echo -e "\e[1;31mÉCHEC de la migration $(basename "$MIGRATION"). La base est restaurée mais les correctifs de sécurité ne sont PAS tous ré-appliqués : intervenir manuellement avant remise en service.\e[0m"
        exit 1
    fi
done
echo -e "\e[1;32mMigrations ré-appliquées.\e[0m"

# Resynchronisation du secret JWT entre la base restaurée et PostgREST.
# Sans cette étape, login() signe les tokens avec l'ancien secret (celui de la
# sauvegarde) alors que PostgREST les valide avec celui de l'installation courante.
echo "Synchronisation du secret JWT..."
JWT_FROM_DB=$(sudo -u postgres psql -d "$DB_NAME" -t -A -c "SELECT value FROM auth.secrets WHERE key = 'jwt_secret';")
if [ -n "$JWT_FROM_DB" ]; then
    sed -i "s|^jwt-secret = .*|jwt-secret = \"$JWT_FROM_DB\"|" /etc/trace-api.conf
    systemctl restart trace-api
    echo -e "\e[1;32mSecret JWT synchronisé — service trace-api redémarré.\e[0m"
else
    echo -e "\e[1;31mATTENTION : Impossible de lire le secret JWT depuis la base restaurée. Vérifiez manuellement /etc/trace-api.conf.\e[0m"
fi
