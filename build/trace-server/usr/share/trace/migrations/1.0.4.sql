-- TRACE 1.0.4 — migration de sécurité (appliquée par le postinst lors d'une mise à jour)
-- =============================================================================
-- P1 (TRACE-2026-004) : lecture de l'inventaire possible SANS authentification.
--   Le rôle anonyme divagil (et PUBLIC) pouvait lire toute la vue
--   vue_mobiliers_recherche et exécuter get_filtres_disponibles /
--   caracteristiques_txt. Les fonctions sont exécutables par PUBLIC par défaut :
--   il faut donc REVOKE ... FROM PUBLIC, pas seulement retirer divagil.
-- P2 (TRACE-2026-005) : un agent avait UPDATE sur TOUTE la table mobiliers et
--   pouvait renommer id_metier (étiquette QR) ou antidater date_saisie sans
--   laisser de trace (le déclencheur d'audit ne suivait pas ces colonnes).
--   On restreint l'agent aux seules colonnes des menus, et on journalise
--   désormais tout changement d'id_metier ou de date_saisie.
-- =============================================================================
BEGIN;

-- --- P1 : fermer l'accès anonyme -------------------------------------------
REVOKE SELECT ON public.vue_mobiliers_recherche FROM divagil;
REVOKE EXECUTE ON FUNCTION public.get_filtres_disponibles(INTEGER, VARCHAR, INTEGER) FROM PUBLIC, divagil;
REVOKE EXECUTE ON FUNCTION public.caracteristiques_txt(public.gabarits) FROM PUBLIC, divagil;
-- (agent, administrateur et lecteur conservent leurs droits accordés en 1.0.0)

-- --- P2 : droit de modification de l'agent, colonne par colonne -------------
REVOKE UPDATE ON TABLE public.mobiliers FROM agent;
GRANT UPDATE (gabarit_id, code_sages, lieu_id, statut, remarques) ON TABLE public.mobiliers TO agent;
-- id_metier, uuid et date_saisie ne sont plus modifiables par un agent.

-- --- P2 : journaliser les colonnes sensibles --------------------------------
CREATE OR REPLACE FUNCTION public.log_mobilier_action() RETURNS TRIGGER AS $$
DECLARE
    v_user VARCHAR(255); v_details TEXT := '';
BEGIN
    BEGIN v_user := current_setting('request.jwt.claims', true)::json->>'email'; EXCEPTION WHEN OTHERS THEN v_user := 'Système'; END;
    IF TG_OP = 'INSERT' THEN INSERT INTO public.audit_logs (utilisateur, action, id_metier, details) VALUES (v_user, 'CRÉATION', NEW.id_metier, 'Nouvel équipement intégré au parc.'); RETURN NEW;
    ELSIF TG_OP = 'UPDATE' THEN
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

-- --- P5 : réduire la surface d'API ------------------------------------------
-- Retire EXECUTE à PUBLIC sur toutes les fonctions (extensions pgcrypto/pg_trgm
-- exposées par PostgREST : gen_salt, armor, pgp_*, show_trgm…). Placé en dernier,
-- APRÈS le CREATE OR REPLACE ci-dessus qui redonnerait PUBLIC à la fonction.
-- Les RPC de l'application gardent leurs droits accordés par rôle.
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA public FROM PUBLIC;

COMMIT;
