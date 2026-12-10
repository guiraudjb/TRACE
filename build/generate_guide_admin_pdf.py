"""
Génération du PDF : Guide Administrateur — mobiTrace.
Source de vérité unique du document ; régénéré à chaque exécution.
Mis à jour pour trace-server 1.0.5 (releases de sécurité 1.0.3 → 1.0.5).
"""
from pathlib import Path
from fpdf.enums import XPos, YPos
import pdf_commun as C

ROOT = Path(__file__).resolve().parent.parent
OUT = str(ROOT / "build" / "trace-server/var/www/html/TRACE/Documentation" / "Guide Administrateur TRACE v2.1.pdf")

SRV = "trace-server_1.0.6_all.deb"
ZEB = "trace-zebra-printer_1.0.2_all.deb"

pdf = C.PDF(footer_label="Guide Administrateur — mobiTrace")
pdf.set_title("Guide Administrateur — mobiTrace")
pdf.set_author("mobiTrace / DGFiP")

pdf.title_page(
    ["Guide Administrateur — mobiTrace", "v2.1"],
    ["Projet : mobiTrace (Traçabilité, Réemploi et Affectation Circulaire des Équipements)",
     "Cible : Debian 13 (Trixie), amd64 — PostgreSQL 17 + PostgREST + Nginx",
     "Paquets : trace-server 1.0.6, trace-zebra-printer 1.0.2, paquets de sauvegarde 1.0.1"])
pdf.ln(8)
pdf.note("Ce document est destiné aux administrateurs système et aux référents techniques en charge de "
         "l'exploitation de mobiTrace. Il couvre l'ensemble des paquets Debian du projet, y compris le "
         "module d'impression Zebra. Il intègre les évolutions de sécurité des versions 1.0.3 à 1.0.5.")

# =============================================================================
pdf.h1("1. Architecture technique")
pdf.body("L'application repose sur une architecture modulaire distribuée en 5 paquets Debian indépendants. "
         "Le paquet principal trace-server constitue le cœur du système ; les autres sont optionnels.")
pdf.h2("1.1 Couches du serveur principal (trace-server)")
pdf.bullet("Nginx assurant le TLS, le reverse proxy, le rate limiting, les en-têtes de sécurité et "
           "l'authentification des routes d'impression.", bold_prefix="Serveur Web (Front) : ")
pdf.bullet("PostgREST transformant le schéma PostgreSQL en API REST sécurisée par JWT.", bold_prefix="Backend (API) : ")
pdf.bullet("PostgreSQL 17 avec gestion des rôles (RBAC), triggers d'audit et logique métier.", bold_prefix="Base de données : ")
pdf.bullet("Fail2Ban surveillant les journaux Nginx pour bannir les attaques par force brute.", bold_prefix="Protection : ")
pdf.h2("1.2 Modules complémentaires")
pdf.bullet("Microservice Python/Flask (Gunicorn, port 5050) + CUPS pour l'impression ZPL sur imprimantes Zebra.", bold_prefix="Module impression (trace-zebra-printer) : ")
pdf.bullet("Partage NFS entre le serveur TRACE et une machine distante dédiée.", bold_prefix="Sauvegarde externalisée (trace-backup-server / trace-backup-client) : ")
pdf.bullet("Sonde Cron quotidienne à 08h00 envoyant un rapport par email via Postfix.", bold_prefix="Surveillance sauvegardes (trace-backup-server-survey) : ")

# =============================================================================
pdf.h1("2. Installation et déploiement")
pdf.body("Le déploiement est entièrement automatisé via les paquets Debian (.deb).")
pdf.h2("2.1 Installation du serveur principal")
pdf.code(f"sudo apt update\nsudo apt install ./{SRV}")
pdf.note("Le système résout automatiquement les dépendances et lance le script postinst.")
pdf.h3("Variante : paquet personnalisé par département")
pdf.body("Des paquets départementaux pré-chargés avec les lieux et services d'un département donné sont "
         "produits par build/build-departements.sh (nom de fichier suffixé par le code département, ex. "
         "trace-server_1.0.5_93_all.deb). Ils portent le même nom de paquet et la même version ; le "
         "département actif est inscrit dans /usr/share/trace/DEPARTEMENT.")
pdf.code("cat /usr/share/trace/DEPARTEMENT   # vérifier le département installé")
pdf.h2("2.2 Actions automatisées (post-installation)")
pdf.bullet("Génération aléatoire de DB_PASS et JWT_SECRET (stockés dans /etc/trace-api.conf, non versionnés).", bold_prefix="1. Secrets : ")
pdf.bullet("Création de parc_mobilier et import des référentiels CSV (lieux, structures, catalogue).", bold_prefix="2. Base de données : ")
pdf.bullet("Génération de certificats auto-signés dans /etc/ssl/trace/.", bold_prefix="3. TLS : ")
pdf.bullet("Configuration des prisons Fail2Ban et des zones de limitation Nginx, et des en-têtes de "
           "sécurité (HSTS, CSP, X-Frame-Options, X-Content-Type-Options, Referrer-Policy).", bold_prefix="4. Sécurité : ")
pdf.bullet("Création du compte administrateur initial (admin@gouv.fr) — mot de passe aléatoire affiché "
           "une seule fois en fin d'installation. À noter immédiatement.", bold_prefix="5. Identifiants : ")
pdf.note("Le dossier web est installé en lecture seule, propriété root:root : les services (Nginx, "
         "PostgREST, impression), qui tournent sous www-data, ne peuvent pas modifier les fichiers servis.")
pdf.h2("2.3 Installation des modules complémentaires")
pdf.body("Ordre recommandé pour une infrastructure complète :")
pdf.wrap_table(
    ["Ordre", "Paquet", "Machine cible", "Prérequis"],
    [["1", "trace-server", "Serveur TRACE", "—"],
     ["2", "trace-backup-server", "Machine NFS distante", "—"],
     ["3", "trace-backup-client", "Serveur TRACE", "trace-backup-server installé"],
     ["4", "trace-zebra-printer", "Serveur TRACE", "trace-server installé, imprimante Zebra accessible réseau"],
     ["5", "trace-backup-server-survey", "Machine NFS distante", "trace-backup-server installé"]],
    [14, 55, 45, CONTENT_W := (210 - 32 - 14 - 55 - 45)], align=["CENTER", "LEFT", "LEFT", "LEFT"], size=8)
pdf.note("Chaque paquet pose des questions interactives via debconf (adresse IP, email, relais SMTP). "
         "Répondre précisément pour éviter une reconfiguration manuelle.")

# =============================================================================
pdf.h1("3. Mise à jour (depuis la version 1.0.3)")
pdf.body("Depuis la version 1.0.3, une mise à jour ne détruit jamais les données : le postinst détecte la "
         "présence de la base et bascule en mode « mise à jour ». Il n'y a plus aucun DROP DATABASE.")
pdf.h2("3.1 Procédure")
pdf.code(f"sudo apt install ./{SRV}")
pdf.body("À l'installation d'une version supérieure, le postinst :")
pdf.bullet("réalise une sauvegarde préalable automatique de la base dans /var/backups/trace/ "
           "(fichier parc_mobilier-avant-maj-depuis-<ancienne>-<horodatage>.dump) ;", bold_prefix="1. ")
pdf.bullet("applique, dans l'ordre, les migrations de schéma /usr/share/trace/migrations/<version>.sql "
           "dont le numéro est supérieur à la version précédente ;", bold_prefix="2. ")
pdf.bullet("conserve les secrets (/etc/trace-api.conf) et le certificat TLS existants.", bold_prefix="3. ")
pdf.note("Les évolutions de schéma passent exclusivement par un fichier de migration versionné. Ne jamais "
         "modifier le schéma à la main : la migration suivante partirait d'un état inconnu.")
pdf.h2("3.2 Historique des correctifs de sécurité")
pdf.wrap_table(
    ["Version", "Date", "Principaux correctifs"],
    [["1.0.3", "19/11/2026", "Rôle anonyme divagil NOINHERIT (plus d'héritage des droits admin) ; base conservée en mise à jour (migrations) ; paquets construits en root:root."],
     ["1.0.4", "10/12/2026", "Fin de la lecture anonyme de l'inventaire ; agent limité à l'UPDATE de colonnes précises + journalisation de id_metier/date_saisie ; postinst durci ; en-têtes Nginx ; surface d'API réduite."],
     ["1.0.5", "10/12/2026", "Mot de passe ≥ 12 caractères ; garde-fous de suppression de compte ; bouton d'import masqué pour le lecteur."],
     ["1.0.6", "10/12/2026", "Restauration : ré-application automatique des migrations après un restore, pour réaligner une sauvegarde ancienne sur l'état de sécurité courant."]],
    [16, 24, CONTENT_W := (210 - 32 - 16 - 24)], align=["CENTER", "CENTER", "LEFT"], size=8)

# =============================================================================
pdf.h1("4. Gestion des comptes et politique de sécurité")
pdf.h2("4.1 Politique de mot de passe")
pdf.body("À la création d'un compte et à la réinitialisation d'un mot de passe, le serveur impose un minimum "
         "de 12 caractères (contrôle en base, non contournable par l'API). Un mot de passe plus court est "
         "rejeté avec le message : « Le mot de passe doit comporter au moins 12 caractères. »")
pdf.h2("4.2 Garde-fous de suppression de compte")
pdf.body("Pour éviter tout verrouillage de l'application, la suppression d'un compte est refusée dans deux cas :")
pdf.bullet("suppression de son propre compte (« Vous ne pouvez pas supprimer votre propre compte. ») ;")
pdf.bullet("suppression du dernier administrateur (« Impossible de supprimer le dernier administrateur. »).")
pdf.note("Ces contrôles sont appliqués par un déclencheur BEFORE DELETE côté base : ils valent aussi pour "
         "une suppression directe via un client lourd (psql, pgAdmin).")

# =============================================================================
pdf.h1("5. Stratégie de sauvegarde et restauration")
pdf.body("La continuité des données est assurée par des scripts dédiés et, optionnellement, par une "
         "externalisation NFS vers une machine distante.")
pdf.h2("5.1 Sauvegarde automatisée locale (trace_backup.sh)")
pdf.body("Le script effectue un dump compressé (-Fc) et nettoie les fichiers de plus de 30 jours.")
pdf.bullet("/mnt/savetrace", bold_prefix="Point de montage : ")
pdf.bullet("Tous les jours à 02h00 et 13h00 sous l'utilisateur postgres.", bold_prefix="Planification : ")
pdf.body("Lancement manuel :")
pdf.code("sudo -u postgres /usr/local/bin/trace_backup.sh")
pdf.h2("5.2 Restauration interactive (trace_restore.sh)")
pdf.body("Un outil interactif permet de visualiser et de sélectionner une sauvegarde à restaurer.")
pdf.code("sudo /usr/local/bin/trace_restore.sh")
pdf.body("Fonctionnement : affiche les fichiers .dump triés par date, demande une confirmation explicite "
         "(saisie de « OUI »), termine les sessions actives, puis restaure la structure et les données.")
pdf.note("Réalignement de sécurité (1.0.6) : une sauvegarde contient tout le schéma (droits, fonctions, "
         "triggers) tel qu'il était à sa date. Pour qu'une sauvegarde ancienne ne réintroduise pas des "
         "failles déjà corrigées en base, le script rejoue automatiquement toutes les migrations après la "
         "restauration (opération idempotente), puis resynchronise le secret JWT. La base restaurée est "
         "ainsi toujours ramenée à l'état de sécurité de la version installée.")
pdf.h2("5.3 Externalisation NFS et surveillance")
pdf.body("Si les paquets NFS sont installés, les dumps sont écrits sur /mnt/savetrace monté automatiquement "
         "sur le partage distant. La sonde trace-backup-server-survey envoie un rapport quotidien à 08h00 "
         "(OK si 2 sauvegardes, AVERTISSEMENT si 1, ALERTE CRITIQUE si aucune). Destinataires : variable "
         "EMAIL_DEST de /usr/local/bin/mobitrace_backup_survey.sh.")

# =============================================================================
pdf.h1("6. Sécurité et protection active")
pdf.h2("6.1 Gestion des bannissements (Fail2Ban)")
pdf.body("Le système protège la route /api/rpc/login. Une IP qui échoue 5 fois en 10 minutes est bannie 1 heure.")
pdf.code("sudo fail2ban-client status mobitrace-login\nsudo fail2ban-client set mobitrace-login unbanip <ADRESSE_IP>")
pdf.h2("6.2 En-têtes de sécurité HTTP")
pdf.body("Nginx ajoute les en-têtes suivants à toutes les réponses : Strict-Transport-Security (HSTS), "
         "Content-Security-Policy, X-Frame-Options (DENY), X-Content-Type-Options (nosniff), Referrer-Policy. "
         "Ils relèvent de la défense en profondeur et ne remplacent pas les contrôles d'accès en base.")
pdf.h2("6.3 Audit et traçabilité")
pdf.body("Chaque modification (mobilier, catalogue, administration) déclenche un trigger SQL qui enregistre "
         "l'auteur (email extrait du JWT), l'adresse IP source (transmise par Nginx) et le détail des champs "
         "modifiés (ancienne vs nouvelle valeur). Le journal d'audit est immuable (aucun UPDATE possible ; "
         "suppression réservée au superutilisateur postgres).")
pdf.body("Purge des logs : une tâche Cron (/etc/cron.d/trace_purge_logs) supprime quotidiennement les "
         "entrées d'audit de plus de 3 mois pour optimiser les performances.")

# =============================================================================
pdf.h1("7. Module d'impression Zebra (CUPS)")
pdf.body("Le paquet trace-zebra-printer déploie un microservice d'impression permettant d'envoyer des "
         "étiquettes ZPL directement sur une imprimante Zebra réseau depuis l'interface mobiTrace.")
pdf.h2("7.1 Installation")
pdf.code(f"sudo apt install ./{ZEB}")
pdf.body("debconf demande l'adresse IP de l'imprimante Zebra. Cette valeur peut être modifiée ultérieurement "
         "sans réinstaller le paquet (interface d'administration mobiTrace, section Impression, ou lpadmin).")
pdf.h2("7.2 Vérifier l'état et dépanner")
pdf.code("sudo systemctl status mobitrace-print\nsudo systemctl status cups\nlpstat -p Zebra_Trace")
pdf.body("Toujours conserver le nom d'imprimante Zebra_Trace (référencé en dur dans le microservice Flask, "
         "variable PRINTER de /opt/mobitrace-print/print_api.py).")

# =============================================================================
pdf.h1("8. Maintenance et diagnostic")
pdf.h2("8.1 Gestion des services")
pdf.wrap_table(
    ["Service", "Redémarrage", "Usage"],
    [["Nginx", "systemctl restart nginx", "Config TLS, proxy, en-têtes, routes d'impression."],
     ["PostgREST (trace-api)", "systemctl restart trace-api", "Prise en compte de nouveaux GRANT SQL."],
     ["Fail2Ban", "systemctl restart fail2ban", "Mise à jour des règles de filtrage."],
     ["CUPS", "systemctl restart cups", "Config d'impression ou ajout d'imprimante."],
     ["mobitrace-print", "systemctl restart mobitrace-print", "Après modification de print_api.py."]],
    [40, 52, CONTENT_W := (210 - 32 - 40 - 52)], align=["LEFT", "LEFT", "LEFT"], size=8)
pdf.h2("8.2 Vérification globale rapide")
pdf.code("systemctl status nginx trace-api fail2ban cups mobitrace-print\n"
         "df -h /mnt/savetrace && ls -lh /mnt/savetrace/")
pdf.h2("8.3 Analyse des journaux")
pdf.bullet("/var/log/nginx/access.log (codes 400/401/429)", bold_prefix="Logs d'accès web : ")
pdf.bullet("journalctl -u trace-api -f", bold_prefix="Logs erreurs API : ")
pdf.bullet("/var/log/fail2ban.log", bold_prefix="Logs sécurité : ")
pdf.bullet("journalctl -u mobitrace-print -f", bold_prefix="Logs impression Flask : ")

# =============================================================================
pdf.h1("9. Procédure de désinstallation")
pdf.h2("9.1 Paquet principal (trace-server)")
pdf.bullet("sudo apt remove trace-server (conserve la base de données et les sauvegardes)", bold_prefix="Suppression simple : ")
pdf.bullet("sudo apt purge trace-server", bold_prefix="Purge complète : ")
pdf.body("La purge complète supprime la base parc_mobilier, les certificats (/etc/ssl/trace/), les "
         "configurations Fail2Ban et Nginx, et /etc/trace-api.conf.")
pdf.note("Les sauvegardes dans /mnt/savetrace (ou /var/backups/trace) sont conservées dans tous les cas.")
pdf.h2("9.2 Modules")
pdf.code("# Impression\nsudo apt purge trace-zebra-printer && sudo lpadmin -x Zebra_Trace\n\n"
         "# Sauvegarde (machine NFS)\nsudo apt purge trace-backup-server trace-backup-server-survey\n"
         "# Sauvegarde (serveur TRACE)\nsudo apt purge trace-backup-client")

pdf.output(OUT)
print(f"PDF régénéré : {OUT} ({pdf.page_no()} pages)")
