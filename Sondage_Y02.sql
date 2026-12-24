/*
============================================================================== A
Produit : CoFELI:Exemple/Sondage
Trimestre : 2026-3
Composant : Sondage_Y02.sql
Encodage : UTF-8, sans BOM; fin de ligne Unix (LF)
Plateforme : PostgreSQL 9.4 à 16.2
============================================================================== A
*/

/*
============================================================================== B
                                      Y02
                              Définir des fonctions.
--------------------------------------------------------------------------------
Choix_nb (idQ, noQ) : INTEGER ;
Retourne le nombre de choix de la question noQ du questionnaire idQ.

Choix_corrects (idQ, noQ) : BOOLEAN ;
Retourne vrai si et seulement si les choix de la question noQ du questionnaire idQ
sont numérotés de 1 à n, où n est le nombre de choix de la question
(il s’agit de vérifier les valeurs des attributs noChoix idoines).

Reponse_legitime (idQ, noQ, matR) : BOOLEAN ;
Retourner vrai si et seulement si la réponse respecte les règles suivantes :

- pas de RCM et RO simultanément;
- QCM  -> RCM seulement;
- QO   -> RO seulement;
- QCMO -> RCM ou RO;
- numéro de choix légitime pour une RCM;
- réponse présente si la question est obligatoire;
- saisie comprise entre ouverture et fermeture.

Préalable : Sondage_Y01.sql exécuté.

Notes de conception communes aux trois fonctions
. Le paramètre noQ est déclaré INTEGER plutôt que NoQuestion (SMALLINT) :
  PostgreSQL ne convertit pas implicitement une constante entière (ex. 5) en
  SMALLINT lors d’un appel de fonction, ce qui obligerait à écrire 5::SMALLINT
  (voir la tâche projetée « Changer les types SMALLINT pour INTEGER » de
  Sondage_cre.sql). La comparaison SMALLINT = INTEGER fonctionne sans problème.
. Les paramètres portent le même nom que des colonnes (idQ, noQ). La directive
  #variable_conflict use_variable indique à PL/pgSQL qu’un nom non qualifié
  désigne le paramètre; les colonnes sont donc toujours qualifiées par un
  alias de table (C.idQ, Q.noQ, etc.).
============================================================================== B
*/

SET SCHEMA 'Sondage' ;

-- =============================================================================
-- Choix_nb (idQ, noQ) : INTEGER
-- Nombre de choix définis pour la question noQ du questionnaire idQ.
-- Retourne 0 si la question n’a aucun choix (ou n’existe pas).
-- =============================================================================
CREATE OR REPLACE FUNCTION Choix_nb (idQ IdQuestionnaire, noQ INTEGER)
  RETURNS INTEGER
  LANGUAGE plpgsql
  STABLE
AS $$
#variable_conflict use_variable
BEGIN
  RETURN (
    SELECT COUNT(*)
    FROM ChoixQCM AS C
    WHERE C.idQ = idQ
      AND C.noQ = noQ
  ) ;
END ;
$$ ;

-- =============================================================================
-- Choix_corrects (idQ, noQ) : BOOLEAN
--
-- Raisonnement : soit n = Choix_nb(idQ, noQ).
-- Les numéros de choix d’une même question sont distincts (clé primaire
-- (idQ, noQ, noChoix) de ChoixQCM). Il y a donc n numéros distincts.
-- Si AUCUN d’eux n’est hors de l’intervalle [1, n], alors les n numéros
-- distincts occupent exactement les n valeurs 1, 2, ..., n.
-- Il suffit donc de vérifier qu’il n’existe aucun choix hors de [1, n].
--
-- Cas limite : une question sans aucun choix (n = 0) est considérée comme
-- correctement numérotée (l’ensemble vide est bien numéroté de 1 à 0).
-- =============================================================================
CREATE OR REPLACE FUNCTION Choix_corrects (idQ IdQuestionnaire, noQ INTEGER)
  RETURNS BOOLEAN
  LANGUAGE plpgsql
  STABLE
AS $$
#variable_conflict use_variable
DECLARE
  n INTEGER := Choix_nb(idQ, noQ) ;
BEGIN
  RETURN NOT EXISTS (
    SELECT 1
    FROM ChoixQCM AS C
    WHERE C.idQ = idQ
      AND C.noQ = noQ
      AND C.noChoix NOT BETWEEN 1 AND n
  ) ;
END ;
$$ ;

-- =============================================================================
-- Reponse_legitime (idQ, noQ, matR) : BOOLEAN
--
-- Interprétation retenue
-- . S’il n’existe PAS de réponse (aucune ligne dans Reponse) :
--     la seule règle applicable est « une question obligatoire doit avoir une
--     réponse ». Elle n’est violée que si le répondant a soumis un formulaire
--     pour ce questionnaire (sans formulaire, il n’a simplement pas participé).
-- . S’il existe une réponse : toutes les autres règles sont vérifiées.
-- . Une question inexistante donne FAUX.
-- =============================================================================
CREATE OR REPLACE FUNCTION Reponse_legitime (
    idQ  IdQuestionnaire,
    noQ  INTEGER,
    matR Matricule )
  RETURNS BOOLEAN
  LANGUAGE plpgsql
  STABLE
AS $$
#variable_conflict use_variable
DECLARE
  v_typeQ       TypeQuestion ;
  v_obligatoire BOOLEAN ;
  v_ouverture   EstampilleM ;
  v_fermeture   EstampilleM ;
  v_saisie      EstampilleM ;
  v_noChoix     NoChoix ;
  a_reponse     BOOLEAN ;
  a_formulaire  BOOLEAN ;
  a_rcm         BOOLEAN ;
  a_ro          BOOLEAN ;
BEGIN
  -- Caractéristiques de la question et de son questionnaire
  SELECT Q.typeQ, Q.obligatoire, QN.ouverture, QN.fermeture
    INTO v_typeQ, v_obligatoire, v_ouverture, v_fermeture
    FROM Question AS Q
      JOIN Questionnaire AS QN ON QN.idQ = Q.idQ
    WHERE Q.idQ = idQ
      AND Q.noQ = noQ ;

  IF NOT FOUND THEN
    RETURN FALSE ;  -- la question n’existe pas
  END IF ;

  -- La réponse elle-même (et son moment de saisie)
  SELECT R.saisie
    INTO v_saisie
    FROM Reponse AS R
    WHERE R.idQ = idQ
      AND R.noQ = noQ
      AND R.matricule = matR ;
  a_reponse := FOUND ;

  -- Règle : une question obligatoire doit avoir une réponse
  IF NOT a_reponse THEN
    a_formulaire := EXISTS (
      SELECT 1 FROM Formulaire AS F
      WHERE F.idQ = idQ AND F.matricule = matR ) ;
    RETURN NOT (v_obligatoire AND a_formulaire) ;
  END IF ;

  -- Présence d’une RCM et/ou d’une RO
  SELECT RC.noChoix
    INTO v_noChoix
    FROM RCM AS RC
    WHERE RC.idQ = idQ
      AND RC.noQ = noQ
      AND RC.matricule = matR ;
  a_rcm := FOUND ;

  a_ro := EXISTS (
    SELECT 1 FROM RO AS O
    WHERE O.idQ = idQ AND O.noQ = noQ AND O.matricule = matR ) ;

  -- Règle : pas de RCM et de RO simultanément
  IF a_rcm AND a_ro THEN
    RETURN FALSE ;
  END IF ;

  -- Règles de conformité au type de la question
  --   QCM  -> RCM seulement
  --   QO   -> RO seulement
  --   QCMO -> RCM ou RO (exactement une des deux, vu la règle précédente)
  IF    v_typeQ = 'QCM'  AND NOT a_rcm               THEN RETURN FALSE ;
  ELSIF v_typeQ = 'QO'   AND NOT a_ro                THEN RETURN FALSE ;
  ELSIF v_typeQ = 'QCMO' AND NOT (a_rcm OR a_ro)     THEN RETURN FALSE ;
  END IF ;

  -- Règle : numéro de choix légitime pour une RCM
  -- (le choix doit exister pour cette question et être compris entre 1 et n)
  IF a_rcm THEN
    IF NOT EXISTS (
         SELECT 1 FROM ChoixQCM AS C
         WHERE C.idQ = idQ AND C.noQ = noQ AND C.noChoix = v_noChoix )
       OR v_noChoix NOT BETWEEN 1 AND Choix_nb(idQ, noQ)
    THEN
      RETURN FALSE ;
    END IF ;
  END IF ;

  -- Règle : saisie comprise entre ouverture et fermeture (bornes incluses)
  IF v_saisie NOT BETWEEN v_ouverture AND v_fermeture THEN
    RETURN FALSE ;
  END IF ;

  RETURN TRUE ;
END ;
$$ ;

-- -----------------------------------------------------------------------------
-- Exemples d’utilisation (à exécuter après jdd-val et Y01)
-- -----------------------------------------------------------------------------
-- SELECT Choix_nb('Q000001', 6) ;                       -- 4
-- SELECT Choix_nb('Q000001', 2) ;                       -- 0 (question ouverte)
-- SELECT Choix_corrects('Q000001', 8) ;                 -- vrai
-- SELECT Reponse_legitime('Q000001', 1, '01957627') ;   -- vrai  (QCMO, RCM)
-- SELECT Reponse_legitime('Q000001', 1, '01897627') ;   -- vrai  (QCMO, RO)
-- SELECT Reponse_legitime('Q000001', 5, '01897627') ;   -- faux  (QCM sans RCM)
-- SELECT Reponse_legitime('Q000001', 2, '02087627') ;   -- faux  (obligatoire, absente)
-- SELECT Reponse_legitime('Q000001', 7, '02087627') ;   -- vrai  (facultative, absente)
--
-- Inventaire de toutes les réponses existantes illégitimes :
-- SELECT R.idQ, R.noQ, R.matricule
-- FROM Reponse AS R
-- WHERE NOT Reponse_legitime(R.idQ, R.noQ, R.matricule)
-- ORDER BY R.idQ, R.matricule, R.noQ ;

/*
============================================================================== Z
.Références :
  * [epp] CoFELI:Exemples/Sondage/Sondage_DDV.pdf
  * TD04-sondage.pdf
--------------------------------------------------------------------------------
-- fin de Sondage_Y02.sql
============================================================================== Z
*/
