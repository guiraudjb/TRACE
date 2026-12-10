-- Migration 1.0.5 — volet qualité (défense en profondeur / robustesse)
-- Appliquée par le postinst lors d'une mise à jour depuis une version < 1.0.5.
BEGIN;

-- Politique de mot de passe : minimum 12 caractères (création et réinitialisation).
CREATE OR REPLACE FUNCTION public.creer_utilisateur(_email TEXT, _password TEXT, _role TEXT) RETURNS void AS $$BEGIN
    IF _password IS NULL OR length(_password) < 12 THEN RAISE EXCEPTION 'Le mot de passe doit comporter au moins 12 caractères.'; END IF;
    INSERT INTO public.utilisateurs (email, mot_de_passe_hash, nom_complet, role) VALUES (_email, crypt(_password, gen_salt('bf')), split_part(_email, '@', 1), _role);
END;$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION public.reinitialiser_mdp(_email TEXT, _new_password TEXT) RETURNS void AS $$BEGIN
    IF _new_password IS NULL OR length(_new_password) < 12 THEN RAISE EXCEPTION 'Le mot de passe doit comporter au moins 12 caractères.'; END IF;
    UPDATE public.utilisateurs SET mot_de_passe_hash = crypt(_new_password, gen_salt('bf')) WHERE email = _email;
END;$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Garde-fous de suppression de compte (dernier administrateur / son propre compte).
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

-- Les CREATE OR REPLACE ci-dessus redonnent EXECUTE à PUBLIC : on le retire (cf. P5, 1.0.4).
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA public FROM PUBLIC;

COMMIT;
