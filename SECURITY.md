# Politique de sécurité — TRACE

TRACE est une application souveraine de traçabilité du parc mobilier. Sa sécurité
repose sur les mécanismes natifs de PostgreSQL (RBAC, triggers, JWT) plutôt que sur
une couche applicative intermédiaire. Ce document s'adresse aux auditeurs externes
et aux personnes qui reprennent le code.

## Signaler une vulnérabilité

Merci de pratiquer une **divulgation responsable (coordonnée)** :

1. **Ne pas** ouvrir d'*issue* publique ni de *pull request* décrivant la faille.
2. Utiliser le canal privé de GitHub : onglet **Security → Report a vulnerability**
   (*private vulnerability reporting*) du dépôt. C'est le moyen recommandé : il garde
   l'échange confidentiel jusqu'au correctif.
3. Laisser un **délai raisonnable** pour corriger avant toute publication.

Merci d'inclure : la version concernée (`dpkg-query -W -f='${Version}' trace-server`),
les étapes de reproduction, l'impact estimé et, si possible, une proposition de
correctif.

Un rapport utile distingue une **faille réelle** d'un **comportement prévu** (voir la
section « Comportements par conception » plus bas) : vérifier cette liste avant de
signaler évite les faux positifs.

## Versions supportées

| Version         | Supportée | Remarque                                             |
|-----------------|-----------|------------------------------------------------------|
| 1.0.7 (courante)| ✅        | Correctifs de sécurité appliqués.                    |
| 1.0.4 – 1.0.6   | ⚠️        | Mettre à jour vers la dernière version.              |
| ≤ 1.0.3         | ❌        | Non supportée (failles corrigées depuis ; voir README). |

Le dépôt `trixie-security` doit rester actif : les dépendances (`postgresql-17`,
`nginx`…) imposent des versions minimales porteuses des correctifs Debian.

## Portée des tests

**Dans la portée** : revue du code public, du schéma SQL, de la configuration des
paquets ; tests contre **votre propre** instance de démonstration.

**Hors portée / interdit** :
- déni de service (DoS), tests de charge, *fuzzing* destructif ;
- attaques par force brute contre une instance en service (Fail2Ban bannit après
  5 échecs en 10 min) ;
- tests contre une instance de production ou l'instance d'un tiers sans autorisation ;
- toute modification laissée en place : **restaurer l'état initial** après un test.

## Comportements par conception (ce qui n'est PAS une faille)

> Principe directeur : **TRACE doit aider le métier, pas le freiner.** Une restriction
> qui bloque un flux de travail légitime serait une régression, pas un correctif.

- **Traitement de masse / import par lot.** Le bouton « Import fichier » permet à un
  agent de créer, affecter ou réaffecter **des centaines d'équipements en une
  opération**. C'est une fonction centrale : un agent qui réaffecte 100 bureaux à un
  site ne doit pas les saisir un par un. Il n'y a **volontairement pas** de plafond de
  lignes par écriture (`db-max-rows` absent). Chaque changement reste **journalisé**
  dans la table d'audit inaltérable.
- **Droits d'édition de l'agent.** L'agent dispose d'`UPDATE` au niveau colonne sur
  les meubles (`code_sages`, `lieu_id`, `statut`, `remarques`) : réaffecter et annoter
  est son métier. Les colonnes d'identité (`id_metier`, `uuid`, `date_saisie`) et le
  modèle (`gabarit_id`, réservé à l'administrateur) lui sont interdits.
- **Architecture *database-centric*.** La logique métier vit dans PostgreSQL
  (triggers, fonctions RPC, RBAC), sans serveur applicatif. C'est un choix réduisant
  la surface d'attaque, pas une lacune : ne pas attendre de couche « métier » côté
  serveur.
- **Certificat TLS auto-signé.** Généré à l'installation comme **valeur par défaut**,
  à remplacer par un certificat institutionnel en production.

## Mécanismes de sécurité en place

- **RBAC PostgreSQL** : rôles `lecteur` / `agent` / `administrateur` ; rôle de
  connexion `divagil` en `NOINHERIT` (aucune élévation sans jeton).
- **Authentification JWT** HS256, signée en base, transmise par cookie `HttpOnly`
  `Secure` `SameSite=Strict` (jamais exposée dans le corps des réponses).
- **Journal d'audit inaltérable** (triggers ; `UPDATE` bloqué, suppression réservée
  au superutilisateur).
- **Nginx** : HSTS, CSP, `X-Content-Type-Options`, `X-Frame-Options`, rate limiting.
- **Fail2Ban** sur l'endpoint de connexion.
- **SBOM** CycloneDX (`sbom/trace-sbom-cyclonedx.json`), régénéré à chaque release,
  avec suivi des vulnérabilités (identifiants `TRACE-AAAA-NNN`).

Pour le détail du modèle de données et des droits, voir le **Dossier d'Architecture
BDD** (onglet « À propos » de l'application) et le **README**.
