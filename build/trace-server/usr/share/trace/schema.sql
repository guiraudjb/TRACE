-- =============================================================================
-- SCHEMA BASE DE DONNÉES - TRACE (DGFIP)
-- =============================================================================

-- Extensions
CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS pg_trgm;

CREATE SCHEMA IF NOT EXISTS auth;

CREATE TABLE auth.secrets (key TEXT PRIMARY KEY, value TEXT NOT NULL);
INSERT INTO auth.secrets (key, value) VALUES ('jwt_secret', '__JWT_SECRET__');

CREATE TYPE public.statut_mobilier AS ENUM ('en_service', 'en_maintenance', 'dispo_reemploi', 'au_rebut');
CREATE TYPE public.jwt_token AS (token text);

-- Tables
CREATE TABLE public.lieux (id SERIAL PRIMARY KEY, nom TEXT NOT NULL);
CREATE TABLE public.structures (code_sages VARCHAR(10) PRIMARY KEY, libelle TEXT NOT NULL, lieu_id INTEGER REFERENCES public.lieux(id));
CREATE TABLE public.utilisateurs (id SERIAL PRIMARY KEY, email TEXT UNIQUE NOT NULL, mot_de_passe_hash TEXT NOT NULL, nom_complet TEXT NOT NULL, role TEXT NOT NULL CHECK (role IN ('agent', 'administrateur', 'lecteur')) DEFAULT 'agent');
CREATE TABLE public.gabarits (id SERIAL PRIMARY KEY, reference_catalogue VARCHAR(50) UNIQUE NOT NULL, categorie TEXT, nom_descriptif TEXT NOT NULL, caracteristiques JSONB DEFAULT '{}'::jsonb, photo_base64 TEXT);
CREATE TABLE public.mobiliers (uuid UUID PRIMARY KEY DEFAULT gen_random_uuid(), id_metier VARCHAR(20) UNIQUE, gabarit_id INTEGER REFERENCES public.gabarits(id), lieu_id INTEGER REFERENCES public.lieux(id), code_sages VARCHAR(10) REFERENCES public.structures(code_sages), statut statut_mobilier DEFAULT 'en_service', remarques TEXT, date_saisie TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP);

-- Séquence et fonction pour l'auto-génération des ID Métier
CREATE SEQUENCE public.seq_mobilier_id START 1;

CREATE OR REPLACE FUNCTION public.set_mob_id()
RETURNS TRIGGER AS $$
BEGIN
  NEW.id_metier := 'MOB-' || LPAD(nextval('public.seq_mobilier_id')::TEXT, 6, '0');
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Index de Performance
CREATE INDEX idx_mobiliers_gabarit ON public.mobiliers(gabarit_id);
CREATE INDEX idx_mobiliers_ua ON public.mobiliers(code_sages);
CREATE INDEX idx_mobiliers_statut ON public.mobiliers(statut);
CREATE INDEX idx_mobiliers_lieu ON public.mobiliers(lieu_id);
CREATE INDEX idx_gabarits_caract ON public.gabarits USING GIN (caracteristiques);
CREATE INDEX idx_mobiliers_search_trgm ON public.mobiliers USING gin ((id_metier || ' ' || COALESCE(remarques, '')) gin_trgm_ops);

-- Fonctions Authentification
CREATE OR REPLACE FUNCTION auth.url_encode(data bytea) RETURNS text AS $$SELECT translate(encode(data, 'base64'), E'+/=\n', '-_');$$ LANGUAGE sql;

CREATE OR REPLACE FUNCTION auth.sign_jwt(payload json, secret text) RETURNS text AS $$DECLARE
  header_b64 text; payload_b64 text; signature text;
BEGIN
  header_b64 := auth.url_encode(convert_to('{"alg":"HS256","typ":"JWT"}', 'utf8'));
  payload_b64 := auth.url_encode(convert_to(payload::text, 'utf8'));
  signature := auth.url_encode(hmac(convert_to(header_b64 || '.' || payload_b64, 'utf8'), convert_to(secret, 'utf8'), 'sha256'));
  RETURN header_b64 || '.' || payload_b64 || '.' || signature;
END;$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION public.login(email text, password text) RETURNS public.jwt_token AS $$
DECLARE
  _role text; _id int; _token text; result public.jwt_token;
BEGIN
  SELECT u.role, u.id INTO _role, _id FROM public.utilisateurs u 
  WHERE u.email = login.email AND u.mot_de_passe_hash = crypt(login.password, u.mot_de_passe_hash);
  
  IF _role IS NULL THEN RAISE EXCEPTION 'Identifiants incorrects'; END IF;
  
  _token := auth.sign_jwt(json_build_object('role', _role, 'user_id', _id, 'email', login.email, 'exp', extract(epoch from now())::integer + 28800), (SELECT value FROM auth.secrets WHERE key = 'jwt_secret'));
  
  -- On définit l'en-tête Set-Cookie pour PostgREST
  -- Note: PostgREST permet de définir des headers via 'response.headers'
  perform set_config('response.headers', '[{"Set-Cookie": "trace_token=' || _token || '; Path=/; HttpOnly; Secure; SameSite=Strict"}, {"Set-Cookie": "trace_token=; Path=/api; HttpOnly; Secure; SameSite=Strict; Max-Age=0"}]', true);

  result.token := 'Session démarrée'; -- Le contenu importe peu, le token est dans le cookie
  RETURN result;
END;$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION public.logout() RETURNS void AS $$
BEGIN
  -- On renvoie un en-tête Set-Cookie qui écrase l'ancien et expire immédiatement (Max-Age=0)
  perform set_config('response.headers', '[{"Set-Cookie": "trace_token=; Path=/; HttpOnly; Secure; SameSite=Strict; Max-Age=0"}, {"Set-Cookie": "trace_token=; Path=/api; HttpOnly; Secure; SameSite=Strict; Max-Age=0"}]', true);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION public.me() RETURNS json AS $$
DECLARE
  _email text;
  _role text;
BEGIN
  _email := current_setting('request.jwt.claims', true)::json->>'email';
  _role := current_setting('request.jwt.claims', true)::json->>'role';

  IF _email IS NULL THEN
      RAISE EXCEPTION 'Not authenticated' USING ERRCODE = 'PT401';
  END IF;

  RETURN json_build_object('email', _email, 'role', _role);
END;
$$ LANGUAGE plpgsql;


-- Administration
CREATE OR REPLACE FUNCTION public.creer_utilisateur(_email TEXT, _password TEXT, _role TEXT) RETURNS void AS $$BEGIN
    IF _password IS NULL OR length(_password) < 12 THEN RAISE EXCEPTION 'Le mot de passe doit comporter au moins 12 caractères.'; END IF;
    INSERT INTO public.utilisateurs (email, mot_de_passe_hash, nom_complet, role) VALUES (_email, crypt(_password, gen_salt('bf')), split_part(_email, '@', 1), _role);
END;$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION public.reinitialiser_mdp(_email TEXT, _new_password TEXT) RETURNS void AS $$BEGIN
    IF _new_password IS NULL OR length(_new_password) < 12 THEN RAISE EXCEPTION 'Le mot de passe doit comporter au moins 12 caractères.'; END IF;
    UPDATE public.utilisateurs SET mot_de_passe_hash = crypt(_new_password, gen_salt('bf')) WHERE email = _email;
END;$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Garde-fous de suppression de compte : empêche un administrateur de supprimer
-- son propre compte ou le dernier administrateur (verrouillage de l'application).
CREATE OR REPLACE FUNCTION public.proteger_suppression_utilisateur() RETURNS trigger AS $$
DECLARE v_user TEXT;
BEGIN
    BEGIN v_user := current_setting('request.jwt.claims', true)::json->>'email'; EXCEPTION WHEN OTHERS THEN v_user := NULL; END;
    IF OLD.email = v_user THEN RAISE EXCEPTION 'Vous ne pouvez pas supprimer votre propre compte.'; END IF;
    IF OLD.role = 'administrateur' AND (SELECT count(*) FROM public.utilisateurs WHERE role = 'administrateur') <= 1 THEN
        RAISE EXCEPTION 'Impossible de supprimer le dernier administrateur.';
    END IF;
    RETURN OLD;
END;$$ LANGUAGE plpgsql SECURITY DEFINER;
DROP TRIGGER IF EXISTS trg_proteger_suppression_utilisateur ON public.utilisateurs;
CREATE TRIGGER trg_proteger_suppression_utilisateur BEFORE DELETE ON public.utilisateurs FOR EACH ROW EXECUTE FUNCTION public.proteger_suppression_utilisateur();

-- Rôles et Droits
DO $$BEGIN
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'divagil') THEN 
        -- NOINHERIT : divagil est à la fois le rôle de connexion de PostgREST et le rôle
        -- anonyme (db-anon-role). Il ne doit JAMAIS hériter des droits des rôles métier,
        -- sinon une requête sans jeton s'exécute avec les droits administrateur (TRACE-2026-001).
        CREATE ROLE divagil WITH LOGIN NOINHERIT PASSWORD '__DB_PASS__'; 
    ELSE
        ALTER ROLE divagil WITH NOINHERIT PASSWORD '__DB_PASS__';
    END IF;
    
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'agent') THEN CREATE ROLE agent NOLOGIN; END IF;
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'administrateur') THEN CREATE ROLE administrateur NOLOGIN; END IF;
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'lecteur') THEN CREATE ROLE lecteur NOLOGIN; END IF;
END$$;

-- Moteur de facettes
CREATE OR REPLACE FUNCTION public.get_filtres_disponibles(
    p_lieu_id INTEGER DEFAULT NULL,
    p_code_sages VARCHAR DEFAULT NULL,
    p_gabarit_id INTEGER DEFAULT NULL
) RETURNS jsonb AS $$
DECLARE
    v_lieux jsonb;
    v_structures jsonb;
    v_gabarits jsonb;
BEGIN
    SELECT jsonb_agg(DISTINCT l.*) INTO v_lieux FROM public.lieux l WHERE EXISTS (SELECT 1 FROM public.mobiliers m WHERE m.lieu_id = l.id AND (p_code_sages IS NULL OR m.code_sages = p_code_sages) AND (p_gabarit_id IS NULL OR m.gabarit_id = p_gabarit_id));
    SELECT jsonb_agg(DISTINCT s.*) INTO v_structures FROM public.structures s WHERE EXISTS (SELECT 1 FROM public.mobiliers m WHERE m.code_sages = s.code_sages AND (p_lieu_id IS NULL OR m.lieu_id = p_lieu_id) AND (p_gabarit_id IS NULL OR m.gabarit_id = p_gabarit_id));
    SELECT jsonb_agg(DISTINCT g.*) INTO v_gabarits FROM public.gabarits g WHERE EXISTS (SELECT 1 FROM public.mobiliers m WHERE m.gabarit_id = g.id AND (p_lieu_id IS NULL OR m.lieu_id = p_lieu_id) AND (p_code_sages IS NULL OR m.code_sages = p_code_sages));
    RETURN jsonb_build_object('lieux', COALESCE(v_lieux, '[]'::jsonb), 'structures', COALESCE(v_structures, '[]'::jsonb), 'gabarits', COALESCE(v_gabarits, '[]'::jsonb));
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- P1 (1.0.4) : fonctions SECURITY DEFINER exécutables par PUBLIC par défaut.
-- On retire PUBLIC et divagil (anonyme) : seuls les rôles authentifiés y ont accès.
REVOKE EXECUTE ON FUNCTION public.get_filtres_disponibles(INTEGER, VARCHAR, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_filtres_disponibles(INTEGER, VARCHAR, INTEGER) TO agent, administrateur, lecteur;

CREATE OR REPLACE FUNCTION public.caracteristiques_txt(g public.gabarits) RETURNS text AS $$
  SELECT g.caracteristiques::text;
$$ LANGUAGE sql IMMUTABLE;

REVOKE EXECUTE ON FUNCTION public.caracteristiques_txt(public.gabarits) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.caracteristiques_txt(public.gabarits) TO agent, administrateur, lecteur;

-- Vues et Permissions
CREATE OR REPLACE VIEW public.vue_mobiliers_recherche AS
SELECT m.*, g.nom_descriptif AS gabarit_nom, g.categorie AS gabarit_categorie, g.caracteristiques::text AS gabarit_json_txt, g.photo_base64 AS gabarit_photo, s.libelle AS structure_libelle, l.nom AS lieu_nom
FROM public.mobiliers m JOIN public.gabarits g ON m.gabarit_id = g.id JOIN public.structures s ON m.code_sages = s.code_sages JOIN public.lieux l ON m.lieu_id = l.id;

-- P1 (1.0.4) : pas de divagil (anonyme) — la vue expose tout l'inventaire.
GRANT SELECT ON public.vue_mobiliers_recherche TO agent, administrateur, lecteur;

-- divagil peut basculer (SET ROLE) vers le rôle porté par le JWT, sans en hériter les droits.
GRANT agent TO divagil WITH INHERIT FALSE, SET TRUE;
GRANT administrateur TO divagil WITH INHERIT FALSE, SET TRUE;
GRANT lecteur TO divagil WITH INHERIT FALSE, SET TRUE;
GRANT USAGE ON SCHEMA public TO divagil, agent, administrateur, lecteur;

-- Droits du Lecteur (Consultation seule sur toutes les tables)
GRANT SELECT ON ALL TABLES IN SCHEMA public TO lecteur;

-- Droits de l'Agent (Consultation et Modification partielle uniquement)
-- P2 (1.0.4) : UPDATE limité aux colonnes des menus (édition, scan, import).
-- id_metier (étiquette QR), uuid et date_saisie restent non modifiables par un agent.
GRANT SELECT ON TABLE public.mobiliers TO agent;
GRANT UPDATE (gabarit_id, code_sages, lieu_id, statut, remarques) ON TABLE public.mobiliers TO agent;
GRANT SELECT ON TABLE public.gabarits, public.lieux, public.structures TO agent;
-- (On supprime l'accès à la séquence seq_mobilier_id qui ne sert qu'à la création)

-- Droits de l'Administrateur (Contrôle total sur les tables métiers)
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO administrateur;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO administrateur;

-- =============================================================================
-- SÉCURISATION DES DONNÉES D'AUTHENTIFICATION
-- =============================================================================
-- 1. On annule les droits de lecture globaux accordés précédemment sur cette table
REVOKE ALL ON TABLE public.utilisateurs FROM PUBLIC, agent, lecteur;

-- 2. On redonne l'accès exclusif à l'administrateur (pour la gestion des comptes via le panel admin)
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.utilisateurs TO administrateur;

-- Note : Les fonctions de connexion (login) et de session (me) continuent de fonctionner
-- pour les agents car elles sont déclarées avec "SECURITY DEFINER" (elles s'exécutent avec
-- les droits du super-utilisateur).

GRANT EXECUTE ON FUNCTION public.login(text, text) TO divagil;
REVOKE EXECUTE ON FUNCTION public.creer_utilisateur(text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.creer_utilisateur(text, text, text) TO administrateur;
REVOKE EXECUTE ON FUNCTION public.reinitialiser_mdp(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.reinitialiser_mdp(text, text) TO administrateur;
-- Autoriser tout le monde (y compris les utilisateurs non connectés) à vérifier leur session
GRANT EXECUTE ON FUNCTION public.me() TO divagil, agent, administrateur, lecteur;

-- Autoriser la déconnexion
GRANT EXECUTE ON FUNCTION public.logout() TO divagil, agent, administrateur, lecteur;

-- Insertion Admin initial
INSERT INTO utilisateurs (email, mot_de_passe_hash, nom_complet, role) 
VALUES ('__ADMIN_EMAIL__', crypt('__ADMIN_PASS__', gen_salt('bf')), 'Administrateur', 'administrateur') ON CONFLICT (email) DO NOTHING;

-- Traçabilité (Audit logs)
CREATE TABLE public.audit_logs (id SERIAL PRIMARY KEY, date_action TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP, utilisateur VARCHAR(255), action VARCHAR(50), id_metier VARCHAR(50), details TEXT);

-- Annulation de tous les droits implicites sur l'audit
REVOKE ALL ON TABLE public.audit_logs FROM PUBLIC, agent, administrateur, lecteur;

-- Seuls les administrateurs et le compte système peuvent LIRE le journal
GRANT SELECT ON public.audit_logs TO administrateur;

-- Règles d'immuabilité strictes (Bloque physiquement l'altération des logs au niveau SQL)
CREATE RULE no_update_audit AS ON UPDATE TO public.audit_logs DO INSTEAD NOTHING;
CREATE OR REPLACE FUNCTION public.protect_audit_delete()
RETURNS TRIGGER AS $$
BEGIN
    IF current_user != 'postgres' THEN
        RAISE EXCEPTION 'audit_logs : suppression non autorisée (utilisateur: %)', current_user;
    END IF;
    RETURN OLD;
END;
$$ LANGUAGE plpgsql;

  CREATE TRIGGER trig_protect_audit_delete
  BEFORE DELETE ON public.audit_logs
  FOR EACH ROW EXECUTE FUNCTION public.protect_audit_delete();


CREATE OR REPLACE FUNCTION public.log_mobilier_action() RETURNS TRIGGER AS $$
DECLARE
    v_user VARCHAR(255); v_details TEXT := '';
BEGIN
    BEGIN v_user := current_setting('request.jwt.claims', true)::json->>'email'; EXCEPTION WHEN OTHERS THEN v_user := 'Système'; END;
    IF TG_OP = 'INSERT' THEN INSERT INTO public.audit_logs (utilisateur, action, id_metier, details) VALUES (v_user, 'CRÉATION', NEW.id_metier, 'Nouvel équipement intégré au parc.'); RETURN NEW;
    ELSIF TG_OP = 'UPDATE' THEN
        -- P2 (1.0.4) : traçage des colonnes sensibles (id_metier = étiquette QR, date_saisie).
        IF OLD.id_metier IS DISTINCT FROM NEW.id_metier THEN v_details := v_details || 'Identifiant métier : ' || COALESCE(OLD.id_metier, 'Aucun') || ' -> ' || COALESCE(NEW.id_metier, 'Aucun') || '. '; END IF;
        IF OLD.date_saisie IS DISTINCT FROM NEW.date_saisie THEN v_details := v_details || 'Date de saisie modifiée (' || COALESCE(OLD.date_saisie::text, 'N/A') || ' -> ' || COALESCE(NEW.date_saisie::text, 'N/A') || '). '; END IF;
        IF OLD.code_sages IS DISTINCT FROM NEW.code_sages THEN v_details := v_details || 'Affectation : ' || COALESCE(OLD.code_sages, 'Aucune') || ' -> ' || COALESCE(NEW.code_sages, 'Aucune') || '. '; END IF;
        IF OLD.lieu_id IS DISTINCT FROM NEW.lieu_id THEN v_details := v_details || 'Lieu physique modifié (Nouvel ID Lieu : ' || COALESCE(NEW.lieu_id::text, 'Aucun') || '). '; END IF;
        IF OLD.statut IS DISTINCT FROM NEW.statut THEN v_details := v_details || 'Statut : ' || COALESCE(OLD.statut::text, 'N/A') || ' -> ' || COALESCE(NEW.statut::text, 'N/A') || '. '; END IF;
        IF OLD.gabarit_id IS DISTINCT FROM NEW.gabarit_id THEN v_details := v_details || 'Modèle (Gabarit) remplacé. '; END IF;
        IF OLD.remarques IS DISTINCT FROM NEW.remarques THEN v_details := v_details || 'Remarques mises à jour. '; END IF;
        IF v_details <> '' THEN INSERT INTO public.audit_logs (utilisateur, action, id_metier, details) VALUES (v_user, 'MODIFICATION', NEW.id_metier, v_details); END IF;
        RETURN NEW;
    ELSIF TG_OP = 'DELETE' THEN INSERT INTO public.audit_logs (utilisateur, action, id_metier, details) VALUES (v_user, 'SUPPRESSION', OLD.id_metier, 'Équipement supprimé définitivement.'); RETURN OLD; END IF;
    RETURN NULL;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE TRIGGER trig_audit_mobiliers AFTER INSERT OR UPDATE OR DELETE ON public.mobiliers FOR EACH ROW EXECUTE FUNCTION public.log_mobilier_action();


-- =============================================================================
-- SÉCURISATION DES DROITS MÉTIER (CONTRÔLE DES RÔLES EN MISE À JOUR) 20/05/2026 19:17
-- =============================================================================

-- 1. Création de la fonction de contrôle
CREATE OR REPLACE FUNCTION public.check_mobilier_update_rights()
RETURNS TRIGGER AS $$
DECLARE
    v_role TEXT;
BEGIN
    -- On lit le rôle depuis le jeton sécurisé
    BEGIN 
        v_role := current_setting('request.jwt.claims', true)::json->>'role'; 
    EXCEPTION WHEN OTHERS THEN 
        v_role := 'agent'; -- Sécurité par défaut
    END;

    -- Si le gabarit a changé ET que l'utilisateur n'est pas admin, on bloque
    IF OLD.gabarit_id IS DISTINCT FROM NEW.gabarit_id AND v_role != 'administrateur' THEN
        RAISE EXCEPTION 'ACTION_BLOQUEE: Seul un administrateur peut modifier le modèle (gabarit) d''un équipement.';
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- 2. Déclenchement automatique AVANT chaque modification de meuble
CREATE TRIGGER trig_check_mob_update
BEFORE UPDATE ON public.mobiliers
FOR EACH ROW EXECUTE FUNCTION public.check_mobilier_update_rights();




CREATE OR REPLACE FUNCTION public.log_admin_action() RETURNS TRIGGER AS $$
DECLARE
    v_user VARCHAR(255); v_action VARCHAR(50); v_cible VARCHAR(50); v_details TEXT := '';
BEGIN
    BEGIN v_user := current_setting('request.jwt.claims', true)::json->>'email'; EXCEPTION WHEN OTHERS THEN v_user := 'Système (Admin)'; END;
    IF TG_OP = 'INSERT' THEN v_action := 'CRÉATION'; ELSIF TG_OP = 'UPDATE' THEN v_action := 'MODIFICATION'; ELSIF TG_OP = 'DELETE' THEN v_action := 'SUPPRESSION'; END IF;
    IF TG_TABLE_NAME = 'utilisateurs' THEN
        v_cible := COALESCE(NEW.email, OLD.email);
        IF TG_OP = 'INSERT' THEN v_details := 'Nouveau compte créé avec le rôle : ' || NEW.role; END IF;
        IF TG_OP = 'UPDATE' THEN v_details := 'Mise à jour du compte (mot de passe ou rôle).'; END IF;
        IF TG_OP = 'DELETE' THEN v_details := 'Accès révoqué et compte supprimé.'; END IF;
    ELSIF TG_TABLE_NAME = 'structures' THEN
        v_cible := COALESCE(NEW.code_sages, OLD.code_sages);
        IF TG_OP = 'INSERT' THEN v_details := 'Nouveau service ajouté : ' || NEW.libelle; END IF;
        IF TG_OP = 'UPDATE' THEN v_details := 'Libellé ou rattachement du service modifié.'; END IF;
        IF TG_OP = 'DELETE' THEN v_details := 'Service retiré du référentiel.'; END IF;
    ELSIF TG_TABLE_NAME = 'lieux' THEN
        v_cible := 'Lieu ID ' || COALESCE(NEW.id, OLD.id);
        IF TG_OP = 'INSERT' THEN v_details := 'Nouveau bâtiment/site ajouté : ' || NEW.nom; END IF;
        IF TG_OP = 'UPDATE' THEN v_details := 'Nom du lieu modifié (Nouveau : ' || NEW.nom || ').'; END IF;
        IF TG_OP = 'DELETE' THEN v_details := 'Lieu retiré du référentiel.'; END IF;
    END IF;
    INSERT INTO public.audit_logs (utilisateur, action, id_metier, details) VALUES (v_user, v_action, v_cible, 'ADMINISTRATION : ' || v_details);
    IF TG_OP = 'DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- =============================================================================
-- TRAÇABILITÉ DES GABARITS (CATALOGUE)
-- =============================================================================

CREATE OR REPLACE FUNCTION public.log_gabarit_action() RETURNS TRIGGER AS $$
DECLARE
    v_user VARCHAR(255); 
    v_action VARCHAR(50); 
    v_cible VARCHAR(50); 
    v_details TEXT := '';
BEGIN
    -- Récupération de l'utilisateur (Agent/Admin) via le jeton JWT
    BEGIN 
        v_user := current_setting('request.jwt.claims', true)::json->>'email'; 
    EXCEPTION WHEN OTHERS THEN 
        v_user := 'Système'; 
    END;

    -- Détermination du type d'action
    IF TG_OP = 'INSERT' THEN 
        v_action := 'CRÉATION'; 
    ELSIF TG_OP = 'UPDATE' THEN 
        v_action := 'MODIFICATION'; 
    ELSIF TG_OP = 'DELETE' THEN 
        v_action := 'SUPPRESSION'; 
    END IF;

    -- La cible sera la référence du catalogue (ex: BUR-001)
    v_cible := COALESCE(NEW.reference_catalogue, OLD.reference_catalogue);

    -- Construction des détails selon l'action
    IF TG_OP = 'INSERT' THEN 
        v_details := 'Nouveau modèle ajouté : ' || NEW.nom_descriptif; 
    
    ELSIF TG_OP = 'UPDATE' THEN 
        IF OLD.reference_catalogue IS DISTINCT FROM NEW.reference_catalogue THEN 
            v_details := v_details || 'Réf : ' || OLD.reference_catalogue || ' -> ' || NEW.reference_catalogue || '. '; 
        END IF;
        IF OLD.nom_descriptif IS DISTINCT FROM NEW.nom_descriptif THEN 
            v_details := v_details || 'Désignation mise à jour. '; 
        END IF;
        IF OLD.categorie IS DISTINCT FROM NEW.categorie THEN 
            v_details := v_details || 'Catégorie modifiée. '; 
        END IF;
        IF OLD.caracteristiques IS DISTINCT FROM NEW.caracteristiques THEN 
            v_details := v_details || 'Attributs techniques (JSON) modifiés. '; 
        END IF;
        IF OLD.photo_base64 IS DISTINCT FROM NEW.photo_base64 THEN 
            v_details := v_details || 'Photo mise à jour. '; 
        END IF;
        
        -- Si un UPDATE a lieu mais sans changer ces champs, on met un message générique
        IF v_details = '' THEN 
            v_details := 'Mise à jour mineure.'; 
        END IF;

    ELSIF TG_OP = 'DELETE' THEN 
        v_details := 'Modèle définitivement retiré du catalogue.'; 
    END IF;

    -- Insertion de la trace dans le journal
    INSERT INTO public.audit_logs (utilisateur, action, id_metier, details) 
    VALUES (v_user, v_action, v_cible, 'CATALOGUE : ' || v_details);

    -- Retourne la ligne concernée pour PostgreSQL
    IF TG_OP = 'DELETE' THEN 
        RETURN OLD; 
    ELSE 
        RETURN NEW; 
    END IF;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Attachement du trigger à la table des gabarits
CREATE TRIGGER trig_audit_gabarits 
AFTER INSERT OR UPDATE OR DELETE ON public.gabarits 
FOR EACH ROW EXECUTE FUNCTION public.log_gabarit_action();

CREATE TRIGGER trig_audit_utilisateurs AFTER INSERT OR UPDATE OR DELETE ON public.utilisateurs FOR EACH ROW EXECUTE FUNCTION public.log_admin_action();
CREATE TRIGGER trig_audit_structures AFTER INSERT OR UPDATE OR DELETE ON public.structures FOR EACH ROW EXECUTE FUNCTION public.log_admin_action();
CREATE TRIGGER trig_audit_lieux AFTER INSERT OR UPDATE OR DELETE ON public.lieux FOR EACH ROW EXECUTE FUNCTION public.log_admin_action();

-- =============================================================================
-- PARAMÈTRES GLOBAUX (Remplaçant du config.ini)
-- =============================================================================
CREATE TABLE public.parametres (
    cle VARCHAR(50) PRIMARY KEY,
    valeur TEXT NOT NULL
);

-- Insertion des valeurs par défaut (celles de votre ancien config.ini)
INSERT INTO public.parametres (cle, valeur) VALUES
('nom_administration', 'MINISTÈRE DE L''É'),
('nom_direction', 'Direction Générale');

-- Gestion des droits
GRANT SELECT ON public.parametres TO divagil, agent, administrateur, lecteur;
-- Seuls les administrateurs peuvent modifier ces valeurs
GRANT UPDATE ON public.parametres TO administrateur;

-- =============================================================================
-- P5 (1.0.4) : réduire la surface d'API
-- =============================================================================
-- PostgREST expose toute fonction exécutable du schéma public. Les fonctions des
-- extensions (pgcrypto : gen_salt, armor/dearmor, pgp_* ; pg_trgm : show_trgm,
-- show_limit…) sont exécutables par PUBLIC par défaut et apparaissaient dans
-- l'API. On retire EXECUTE à PUBLIC sur TOUTES les fonctions : les RPC de
-- l'application conservent leurs droits accordés explicitement par rôle
-- ci-dessus (login, me, logout, get_filtres_disponibles, caracteristiques_txt,
-- creer_utilisateur, reinitialiser_mdp) ; les fonctions internes et de
-- déclencheur s'exécutent dans le contexte de leur propriétaire (postgres) et
-- ne sont pas affectées.
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA public FROM PUBLIC;
