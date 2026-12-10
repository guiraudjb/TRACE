"""
Génération du PDF : Dossier d'Architecture et de Conception de la Base de Données
(DCBD) — mobiTrace. Source de vérité unique ; régénéré à chaque exécution.
Mis à jour pour l'état de sécurité de trace-server 1.0.6 (releases 1.0.3 → 1.0.6).
"""
from pathlib import Path
from fpdf.enums import XPos, YPos
import pdf_commun as C

ROOT = Path(__file__).resolve().parent.parent
DOCDIR = ROOT / "build" / "trace-server/var/www/html/TRACE/Documentation"
IMG = DOCDIR / "archives"
OUT = str(DOCDIR / "Dossier Architecture BDD v2.2.pdf")


def image_c(pdf, name, w=C.CONTENT_W):
    """Image centrée, largeur w (mm)."""
    path = IMG / name
    if not path.exists():
        pdf.note(f"[diagramme manquant : {name}]")
        return
    x = C.MARGIN_L + (C.CONTENT_W - w) / 2
    pdf.ln(1)
    pdf.image(str(path), x=x, w=w)
    pdf.ln(2)


pdf = C.PDF(footer_label="Dossier d'Architecture BDD — mobiTrace")
pdf.set_title("Dossier d'Architecture et de Conception de la Base de Données — mobiTrace")
pdf.set_author("mobiTrace / DGFiP")

pdf.title_page(
    ["Dossier d'Architecture et de Conception", "de la Base de Données (DCBD)"],
    ["Projet : mobiTrace (Traçabilité, Réemploi et Affectation Circulaire des Équipements)",
     "Moteur : PostgreSQL 17 + PostgREST", "Version : 2.2"])
pdf.ln(8)
pdf.note("Cette édition 2.2 met à jour le modèle de sécurité (matrice RBAC, droits de la vue et des "
         "fonctions, triggers) conformément aux releases 1.0.3 à 1.0.6. Les évolutions de droits y sont "
         "signalées par leur version d'introduction.")

# =============================================================================
pdf.h1("1. Modèle Conceptuel et Logique de Données (MCD / MLD)")
pdf.body("L'architecture relationnelle de mobiTrace est construite autour de l'équipement physique (le "
         "mobilier) qui fait le lien entre une définition abstraite (le gabarit) et une affectation "
         "spatiale/administrative (lieu et structure).")
pdf.h3("Entités et cardinalités")
pdf.bullet("Un LIEU héberge de 0 à N STRUCTURES.")
pdf.bullet("Un LIEU contient de 0 à N MOBILIERS.")
pdf.bullet("Une STRUCTURE (SAGES) appartient à 1 et 1 seul LIEU (clé étrangère lieu_id).")
pdf.bullet("Une STRUCTURE possède de 0 à N MOBILIERS.")
pdf.bullet("Un GABARIT (modèle catalogue) définit de 0 à N MOBILIERS.")
pdf.bullet("Un MOBILIER est défini par 1 seul GABARIT, affecté à 1 seule STRUCTURE et situé dans 1 seul LIEU.")
image_c(pdf, "Modèle Conceptuel de Données.png", w=120)

# =============================================================================
pdf.h1("2. Dictionnaire de Données")
pdf.h2("2.1 Table mobiliers (inventaire du parc)")
pdf.wrap_table(
    ["Champ", "Type SQL", "Contraintes", "Description"],
    [["uuid", "UUID", "PRIMARY KEY, gen_random_uuid()", "Identifiant technique unique global."],
     ["id_metier", "VARCHAR(20)", "UNIQUE", "N° de série généré par trigger (ex : MOB-000123)."],
     ["gabarit_id", "INTEGER", "FK → gabarits(id)", "Référence au modèle du catalogue."],
     ["lieu_id", "INTEGER", "FK → lieux(id)", "Localisation physique actuelle."],
     ["code_sages", "VARCHAR(10)", "FK → structures(code_sages)", "Affectation administrative du matériel."],
     ["statut", "ENUM statut_mobilier", "Défaut : en_service", "en_service, en_maintenance, dispo_reemploi, au_rebut."],
     ["remarques", "TEXT", "Nullable", "Observations saisies par l'agent."],
     ["date_saisie", "TIMESTAMPTZ", "Défaut : NOW()", "Date d'intégration au parc (avec fuseau)."]],
    [22, 30, 42, C.CONTENT_W - 94], size=7.5)
pdf.h2("2.2 Table gabarits (catalogue national)")
pdf.body("Référentiel des modèles d'équipements respectant la Charte de Nommage. Champs : id (SERIAL, PK), "
         "reference_catalogue (VARCHAR(50), UNIQUE, ex. BUR-001), categorie, nom_descriptif, caracteristiques "
         "(JSONB, défaut {}), photo_base64. Règles du JSONB : clés en snake_case sans accents ; booléens en "
         "chaînes \"true\"/\"false\" ; clés recommandées reference_marche, reference_ugap, annee_acquisition.")
pdf.h2("2.3 Tables structures et lieux (référentiel organisationnel)")
pdf.body("structures : code_sages (VARCHAR(10), PK), libelle (TEXT, NOT NULL), lieu_id (INTEGER, FK → lieux). "
         "lieux : id (SERIAL, PK), nom (TEXT, NOT NULL).")
pdf.note("Qualité des référentiels : le libelle d'une structure est NOT NULL. Comme l'import CSV du postinst "
         "est atomique, une seule ligne au libellé vide ferait échouer tout le chargement des structures. Les "
         "fichiers livrés sont nettoyés en conséquence.")
pdf.h2("2.4 Table utilisateurs (gestion des accès)")
pdf.wrap_table(
    ["Champ", "Type SQL", "Contraintes", "Description"],
    [["id", "SERIAL", "PRIMARY KEY", "Identifiant technique."],
     ["email", "TEXT", "UNIQUE, NOT NULL", "Identifiant de connexion (ex : admin@gouv.fr)."],
     ["nom_complet", "TEXT", "NOT NULL", "Nom d'affichage (partie locale de l'email par défaut)."],
     ["mot_de_passe_hash", "TEXT", "NOT NULL", "Hash Bcrypt (pgcrypto, gen_salt('bf')). Minimum 12 car. imposé à la création/réinitialisation (1.0.5)."],
     ["role", "TEXT", "CHECK (agent|administrateur|lecteur), défaut agent", "Rôle applicatif déterminant les droits RBAC."]],
    [34, 22, 44, C.CONTENT_W - 100], size=7.5)
pdf.note("Accès : la table utilisateurs est révoquée pour les rôles agent et lecteur. Seul l'administrateur y "
         "accède, via le panneau d'administration. Garde-fous de suppression (1.0.5) : un administrateur ne "
         "peut supprimer ni son propre compte, ni le dernier administrateur (trigger BEFORE DELETE).")
pdf.h2("2.5 Table audit_logs (journal de traçabilité)")
pdf.body("Remplie exclusivement et automatiquement par les triggers du système. Champs : id (SERIAL, PK), "
         "date_action (TIMESTAMPTZ, NOW()), utilisateur (VARCHAR(255) — email extrait du JWT, « Système » si "
         "action interne), action (CRÉATION/MODIFICATION/SUPPRESSION), id_metier (cible), details (différentiel "
         "OLD → NEW).")
pdf.h3("Mécanismes d'immuabilité")
pdf.bullet("RULE no_update_audit : bloque toute instruction UPDATE sur la table (remplacée par NOTHING).", bold_prefix="")
pdf.bullet("Trigger trig_protect_audit_delete (BEFORE DELETE) : n'autorise la suppression que si l'exécutant "
           "est le superutilisateur postgres. Toute autre tentative lève une exception.", bold_prefix="")
pdf.note("Le compte « Système » n'est pas un utilisateur réel : c'est l'étiquette de repli employée quand "
         "aucune identité JWT n'est présente (action déclenchée hors API). Aucune ligne correspondante "
         "n'existe dans la table utilisateurs.")
pdf.h2("2.6 Table parametres (paramétrage global)")
pdf.body("Remplace l'ancien config.ini. Stocke les paramètres d'identité (nom_administration, nom_direction), "
         "lus au démarrage du front via l'endpoint /parametres. Champs : cle (VARCHAR(50), PK), valeur (TEXT).")
pdf.note("Droits : lecture accordée à divagil, agent, administrateur, lecteur (l'écran de connexion lit "
         "/parametres sans jeton). Écriture réservée à l'administrateur.")
pdf.h2("2.7 Schéma auth (infrastructure JWT)")
pdf.body("Les primitives cryptographiques sont isolées dans un schéma dédié (auth), séparé du schéma public "
         "exposé par PostgREST. Ce schéma n'est jamais accessible directement depuis l'API.")
pdf.bullet("auth.secrets (key PK, value) : stocke le secret jwt_secret (48 caractères aléatoires générés à "
           "l'installation, injectés par substitution de __JWT_SECRET__). Jamais en clair dans un fichier.", bold_prefix="")
pdf.bullet("auth.url_encode(data bytea) → text : encodage Base64 URL-safe (RFC 7515).", bold_prefix="")
pdf.bullet("auth.sign_jwt(payload json, secret text) → text : signature JWT HS256 en PL/pgSQL pur (HMAC-SHA256 "
           "via pgcrypto). Appelée exclusivement par public.login() ; non exposée via PostgREST.", bold_prefix="")
pdf.h2("2.8 Vue vue_mobiliers_recherche")
pdf.body("Vue de jointure principale consommée par l'API PostgREST pour toutes les consultations du parc. "
         "Elle dénormalise en une requête les quatre tables métier (jointure INTERNE : seuls les mobiliers "
         "ayant un gabarit, une structure ET un lieu valides apparaissent).")
pdf.code("mobiliers\n  INNER JOIN gabarits   ON mobiliers.gabarit_id = gabarits.id\n"
         "  INNER JOIN structures ON mobiliers.code_sages = structures.code_sages\n"
         "  INNER JOIN lieux      ON mobiliers.lieu_id   = lieux.id")
pdf.body("Champs exposés en plus de la table brute : gabarit_nom, gabarit_categorie, gabarit_json_txt, "
         "gabarit_photo, structure_libelle, lieu_nom.")
image_c(pdf, "Diagramme — Jointures de la vue vue_mobiliers_recherche.png", w=C.CONTENT_W)
pdf.note("Droits (1.0.4) : SELECT accordé à agent, administrateur, lecteur. Le rôle de connexion divagil n'a "
         "PLUS accès à cette vue (fin de la lecture anonyme de l'inventaire, TRACE-2026-004).")

# =============================================================================
pdf.h1("3. Modèle Physique de Données (MPD) et Optimisations")
pdf.body("mobiTrace repose sur une architecture « Database-Centric ». La base ne se contente pas de stocker, "
         "elle exécute la logique métier.")
pdf.h2("3.1 Indexation haute performance")
pdf.wrap_table(
    ["Index", "Table", "Type", "Rôle"],
    [["idx_mobiliers_gabarit", "mobiliers", "B-tree", "Filtres par modèle de catalogue (gabarit_id)."],
     ["idx_mobiliers_ua", "mobiliers", "B-tree", "Filtres par service affectataire (code_sages)."],
     ["idx_mobiliers_statut", "mobiliers", "B-tree", "Filtres par état du matériel."],
     ["idx_mobiliers_lieu", "mobiliers", "B-tree", "Filtres par localisation (lieu_id)."],
     ["idx_mobiliers_search_trgm", "mobiliers", "GIN (pg_trgm)", "Recherche textuelle rapide (id_metier + remarques)."],
     ["idx_gabarits_caract", "gabarits", "GIN", "Recherche dans les attributs JSONB."]],
    [46, 22, 26, C.CONTENT_W - 94], size=7.6)
pdf.h2("3.2 Génération automatique et atomicité (ACID)")
pdf.body("La fonction set_mob_id() et la séquence seq_mobilier_id garantissent que chaque équipement reçoit "
         "un numéro unique au format MOB-XXXXXX juste avant l'insertion (nextval() atomique, sans condition "
         "de course même lors d'un import de masse concurrent).")
pdf.h2("3.3 Fonctions de session et d'administration")
pdf.wrap_table(
    ["Fonction", "Accès", "Description"],
    [["public.login(email, password)", "divagil", "Vérifie le mot de passe (crypt/Bcrypt). Signe le JWT HS256 (8 h), pose les cookies HttpOnly."],
     ["public.logout()", "tous rôles", "Invalide la session (cookies Set-Cookie Max-Age=0)."],
     ["public.me()", "tous rôles", "Retourne {email, role} depuis les claims JWT courants."],
     ["public.creer_utilisateur(email, password, role)", "administrateur", "Crée un compte (Bcrypt). Mot de passe ≥ 12 car. (1.0.5). REVOKE sur PUBLIC."],
     ["public.reinitialiser_mdp(email, new_password)", "administrateur", "Réinitialise le hash. Mot de passe ≥ 12 car. (1.0.5). REVOKE sur PUBLIC."],
     ["public.get_filtres_disponibles(...)", "agent, admin, lecteur", "Moteur de facettes (filtrage croisé). N'est PLUS accessible à divagil/PUBLIC (1.0.4)."],
     ["public.caracteristiques_txt(gabarits)", "agent, admin, lecteur", "Colonne calculée (JSONB → TEXT, index Trigram). N'est PLUS accessible à divagil/PUBLIC (1.0.4)."]],
    [58, 30, C.CONTENT_W - 88], size=7.3)
pdf.note("Réduction de la surface d'API (1.0.4/P5) : REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA public FROM "
         "PUBLIC. Les fonctions des extensions (pgcrypto : gen_salt, armor… ; pg_trgm : show_trgm…) ne sont "
         "plus exposées par PostgREST ; seules les RPC de l'application, accordées par rôle, le restent.")
pdf.h2("3.4 Traçabilité inaltérable (Audit Trail)")
pdf.body("La journalisation est gérée exclusivement par des triggers SQL. Même une modification directe en "
         "base via un client lourd (pgAdmin, psql) est historisée dans audit_logs.")
pdf.h3("Inventaire des triggers")
pdf.wrap_table(
    ["Trigger", "Table cible", "Moment / Événement", "Fonction appelée"],
    [["trig_audit_mobiliers", "mobiliers", "AFTER INSERT/UPDATE/DELETE", "log_mobilier_action()"],
     ["trig_audit_gabarits", "gabarits", "AFTER INSERT/UPDATE/DELETE", "log_gabarit_action()"],
     ["trig_audit_structures", "structures", "AFTER INSERT/UPDATE/DELETE", "log_admin_action()"],
     ["trig_audit_utilisateurs", "utilisateurs", "AFTER INSERT/UPDATE/DELETE", "log_admin_action()"],
     ["trig_audit_lieux", "lieux", "AFTER INSERT/UPDATE/DELETE", "log_admin_action()"],
     ["trig_check_mob_update", "mobiliers", "BEFORE UPDATE", "check_mobilier_update_rights()"],
     ["trg_proteger_suppression_utilisateur", "utilisateurs", "BEFORE DELETE", "proteger_suppression_utilisateur() (1.0.5)"],
     ["trig_protect_audit_delete", "audit_logs", "BEFORE DELETE", "protect_audit_delete()"]],
    [62, 26, 44, C.CONTENT_W - 132], size=7.2)
pdf.body("")
pdf.bullet("log_mobilier_action() : en MODIFICATION, calcule le différentiel OLD/NEW et trace les champs "
           "réellement modifiés parmi : id_metier, date_saisie (ajoutés en 1.0.4), code_sages, lieu_id, "
           "statut, gabarit_id, remarques. Aucune ligne n'est insérée si rien ne change.", bold_prefix="")
pdf.bullet("check_mobilier_update_rights() (BEFORE UPDATE) : si gabarit_id change et que le rôle n'est pas "
           "administrateur, l'opération est bloquée (« ACTION_BLOQUEE : Seul un administrateur peut modifier "
           "le modèle (gabarit) d'un équipement. »).", bold_prefix="")
image_c(pdf, "Diagramme — Flux de traçabilité (Audit Trail).png", w=C.CONTENT_W)

# =============================================================================
pdf.h1("4. Sécurité (RBAC et JWT)")
pdf.body("L'API PostgREST se repose intégralement sur les mécanismes natifs de PostgreSQL. Aucune logique de "
         "sécurité n'est implémentée dans le code front-end.")
pdf.h2("4.1 Authentification JWT")
pdf.bullet("public.login() recherche l'utilisateur et vérifie le mot de passe via crypt() (Bcrypt).", bold_prefix="")
pdf.bullet("En cas de succès, construit un payload {role, user_id, email, exp = now + 8 h}.", bold_prefix="")
pdf.bullet("Signe le token via auth.sign_jwt() (HS256, secret lu dans auth.secrets).", bold_prefix="")
pdf.bullet("Pose deux cookies HttpOnly Secure SameSite=Strict (trace_token Path=/ et un cookie vide Path=/api).", bold_prefix="")
pdf.note("Le token JWT n'est jamais exposé dans le corps de la réponse HTTP : il transite uniquement via les "
         "cookies. divagil est NOINHERIT (1.0.3) : il n'assume un rôle applicatif que par SET ROLE, selon le "
         "claim du JWT. Sans jeton, aucune élévation de privilège n'est possible.")
image_c(pdf, "Diagramme — Flux d'authentification JWT.png", w=C.CONTENT_W)
pdf.h2("4.2 Matrice des droits RBAC")
pdf.body("Quatre rôles sont définis. divagil est le compte de connexion PostgREST (NOINHERIT) ; il ne prend "
         "un rôle applicatif que par SET ROLE, d'après le JWT. Il n'a aucun droit propre sur les objets "
         "métier, hormis la lecture de parametres (écran de connexion).")
pdf.wrap_table(
    ["Objet", "lecteur", "agent", "administrateur"],
    [["mobiliers", "SELECT", "SELECT ; UPDATE (colonnes)*", "SELECT, INSERT, UPDATE, DELETE"],
     ["gabarits", "SELECT", "SELECT", "SELECT, INSERT, UPDATE, DELETE"],
     ["lieux", "SELECT", "SELECT", "SELECT, INSERT, UPDATE, DELETE"],
     ["structures", "SELECT", "SELECT", "SELECT, INSERT, UPDATE, DELETE"],
     ["parametres", "SELECT", "SELECT", "SELECT, UPDATE"],
     ["vue_mobiliers_recherche", "SELECT", "SELECT", "SELECT"],
     ["utilisateurs", "AUCUN", "AUCUN", "SELECT, INSERT, UPDATE, DELETE**"],
     ["audit_logs", "AUCUN", "AUCUN", "SELECT uniquement"],
     ["Séquences (public.*)", "—", "—", "ALL"]],
    [52, 24, 48, C.CONTENT_W - 124], size=7.6)
pdf.bullet("* mobiliers / agent : UPDATE concédé au niveau colonne sur (gabarit_id, code_sages, lieu_id, "
           "statut, remarques) depuis 1.0.4. Le changement de gabarit_id reste bloqué pour tout non-"
           "administrateur par le trigger trig_check_mob_update. Les colonnes id_metier et date_saisie ne "
           "sont pas modifiables par l'agent (TRACE-2026-005).", bold_prefix="")
pdf.bullet("** suppression soumise aux garde-fous : pas son propre compte, pas le dernier administrateur (1.0.5).", bold_prefix="")
pdf.h3("Points de sécurité notables")
pdf.bullet("Table utilisateurs révoquée pour agent et lecteur (REVOKE ALL) ; accès réservé à l'administrateur.")
pdf.bullet("Table audit_logs révoquée pour tous sauf SELECT pour l'administrateur ; immuable (no UPDATE, "
           "suppression réservée au superutilisateur).")
pdf.bullet("Fonctions sensibles (creer_utilisateur, reinitialiser_mdp) : SECURITY DEFINER, REVOKE sur PUBLIC, "
           "accordées au seul administrateur ; politique de mot de passe ≥ 12 caractères (1.0.5).")
pdf.bullet("Fin de la lecture anonyme de l'inventaire : REVOKE de la vue et des fonctions de facettes à "
           "divagil/PUBLIC (1.0.4, TRACE-2026-004).")
pdf.bullet("Surface d'API réduite : REVOKE EXECUTE ON ALL FUNCTIONS … FROM PUBLIC ; les fonctions pgcrypto/"
           "pg_trgm ne sont plus exposées (1.0.4/P5).")
pdf.bullet("Restauration (1.0.6) : trace_restore.sh rejoue les migrations après un restore, pour qu'une "
           "sauvegarde ancienne ne réintroduise pas des correctifs de sécurité au niveau base.")

pdf.output(OUT)
print(f"PDF régénéré : {OUT} ({pdf.page_no()} pages)")
