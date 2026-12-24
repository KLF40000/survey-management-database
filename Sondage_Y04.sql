/*
============================================================================== A
Produit : CoFELI:Exemple/Sondage
Trimestre : 2026-3
Composant : Sondage_Y04.sql
Encodage : UTF-8, sans BOM; fin de ligne Unix (LF)
Plateforme : PostgreSQL 11 à 16.2 (CREATE PROCEDURE requiert PostgreSQL 11+)
============================================================================== A
*/

/*
==============================================================================
                                      Y04
                         Ajouter des automatismes
==============================================================================
S'assurer qu'aucune réponse illégitime ne puisse être insérée dans la base de
données. S’appuyer notamment sur la fonction Reponse_legitime définie en Y02.

Préalable : Sondage_Y01.sql et Sondage_Y02.sql exécutés.

------------------------------------------------------------------------------
1. La contrainte générale
------------------------------------------------------------------------------
En SQL standard (ISO 9075), la contrainte s’exprimerait par une assertion :

  CREATE ASSERTION Reponse_legitime_inv CHECK (
    NOT EXISTS (
      SELECT * FROM Reponse AS R
      WHERE NOT Reponse_legitime(R.idQ, R.noQ, R.matricule) )
    AND NOT EXISTS (
      SELECT * FROM Formulaire AS F JOIN Question AS Q USING (idQ)
      WHERE NOT Reponse_legitime(Q.idQ, Q.noQ, F.matricule) )
  ) ;

PostgreSQL ne met pas en œuvre CREATE ASSERTION. Il faut donc la simuler
par des automatismes (déclencheurs) qui vérifient la contrainte chaque fois
qu’une donnée susceptible de la violer est insérée ou modifiée.

------------------------------------------------------------------------------
2. Pourquoi des déclencheurs DIFFÉRÉS (CONSTRAINT TRIGGER ... DEFERRED) ?
------------------------------------------------------------------------------
Une réponse se compose de deux lignes insérées l’une après l’autre :
d’abord dans Reponse, puis dans RCM ou RO (à cause des clés référentielles).
Juste après l’insertion dans Reponse, la réponse est forcément incomplète
(ni RCM ni RO), donc illégitime. La vérification doit donc être reportée à
la fin de la transaction (COMMIT), une fois toutes les lignes en place.
De même, un formulaire et ses réponses obligatoires doivent être insérés dans
la même transaction.

Conséquence pratique : on insère une réponse
  - soit dans une transaction explicite (BEGIN; ... COMMIT;),
  - soit avec la procédure Reponse_ajouter (section 5), qui fait tout
    en un seul appel.

------------------------------------------------------------------------------
3. Portée retenue
------------------------------------------------------------------------------
. Sont vérifiées les insertions et modifications dans Reponse, RCM, RO
  ainsi que les insertions dans Formulaire (questions obligatoires).
. Les suppressions ne sont pas contrôlées : l’énoncé porte sur l’insertion,
  et contrôler les DELETE empêcherait Sondage_del.sql de vider les tables
  table par table.
. Les données déjà présentes ne sont pas revérifiées par les déclencheurs
  (le jeu de données d’origine contient des réponses incomplètes, p. ex.
  le répondant 01897627). La requête de la section 6 permet de les inventorier.
==============================================================================
*/

SET SCHEMA 'Sondage' ;

-- =============================================================================
-- 4a. Routine de vérification d’une réponse (Reponse, RCM, RO)
--     Les trois tables possèdent les colonnes idQ, matricule et noQ,
--     ce qui permet d’utiliser une seule fonction de déclencheur.
-- =============================================================================
CREATE OR REPLACE FUNCTION Reponse_verifier ()
  RETURNS TRIGGER
  LANGUAGE plpgsql
AS $$
BEGIN
  IF NOT Reponse_legitime(NEW.idQ, NEW.noQ, NEW.matricule) THEN
    RAISE EXCEPTION
      'Réponse illégitime : questionnaire %, question %, répondant % (déclenché par %)',
      NEW.idQ, NEW.noQ, NEW.matricule, TG_TABLE_NAME ;
  END IF ;
  RETURN NULL ;  -- valeur ignorée pour un déclencheur AFTER
END ;
$$ ;

-- =============================================================================
-- 4b. Routine de vérification d’un formulaire
--     Un nouveau formulaire doit contenir une réponse légitime à chacune des
--     questions obligatoires (et les réponses facultatives fournies doivent
--     aussi être légitimes).
-- =============================================================================
CREATE OR REPLACE FUNCTION Formulaire_verifier ()
  RETURNS TRIGGER
  LANGUAGE plpgsql
AS $$
DECLARE
  -- Attention : ne pas nommer cette variable « q », car PostgreSQL ignore la
  -- casse et elle entrerait en conflit avec l’alias de table Q ci-dessous.
  v_question RECORD ;
BEGIN
  FOR v_question IN
    SELECT Q.noQ FROM Question AS Q WHERE Q.idQ = NEW.idQ
  LOOP
    IF NOT Reponse_legitime(NEW.idQ, v_question.noQ, NEW.matricule) THEN
      RAISE EXCEPTION
        'Formulaire incomplet ou illégitime : questionnaire %, question %, répondant %',
        NEW.idQ, v_question.noQ, NEW.matricule ;
    END IF ;
  END LOOP ;
  RETURN NULL ;
END ;
$$ ;

-- =============================================================================
-- 4c. Automatismes (déclencheurs de contrainte, vérifiés au COMMIT)
-- =============================================================================
DROP TRIGGER IF EXISTS Reponse_legitime_tr ON Reponse ;
CREATE CONSTRAINT TRIGGER Reponse_legitime_tr
  AFTER INSERT OR UPDATE ON Reponse
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW
  EXECUTE PROCEDURE Reponse_verifier () ;

DROP TRIGGER IF EXISTS RCM_legitime_tr ON RCM ;
CREATE CONSTRAINT TRIGGER RCM_legitime_tr
  AFTER INSERT OR UPDATE ON RCM
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW
  EXECUTE PROCEDURE Reponse_verifier () ;

DROP TRIGGER IF EXISTS RO_legitime_tr ON RO ;
CREATE CONSTRAINT TRIGGER RO_legitime_tr
  AFTER INSERT OR UPDATE ON RO
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW
  EXECUTE PROCEDURE Reponse_verifier () ;

DROP TRIGGER IF EXISTS Formulaire_legitime_tr ON Formulaire ;
CREATE CONSTRAINT TRIGGER Formulaire_legitime_tr
  AFTER INSERT ON Formulaire
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW
  EXECUTE PROCEDURE Formulaire_verifier () ;

-- =============================================================================
-- 5. Routine d’insertion d’une réponse complète
--    Insère la ligne de Reponse et, selon le cas, la RCM ou la RO, en un seul
--    appel (donc dans une seule transaction). Fournir p_noChoix pour une RCM
--    ou p_texte pour une RO. La légitimité est vérifiée par les déclencheurs.
-- =============================================================================
CREATE OR REPLACE PROCEDURE Reponse_ajouter (
    p_idQ     IdQuestionnaire,
    p_noQ     INTEGER,
    p_matR    Matricule,
    p_saisie  EstampilleM,
    p_noChoix INTEGER     DEFAULT NULL,
    p_texte   Description DEFAULT NULL )
  LANGUAGE plpgsql
AS $$
BEGIN
  INSERT INTO Reponse (idQ, matricule, noQ, saisie)
    VALUES (p_idQ, p_matR, p_noQ, p_saisie) ;

  IF p_noChoix IS NOT NULL THEN
    INSERT INTO RCM (idQ, matricule, noQ, noChoix)
      VALUES (p_idQ, p_matR, p_noQ, p_noChoix) ;
  END IF ;

  IF p_texte IS NOT NULL THEN
    INSERT INTO RO (idQ, matricule, noQ, texteReponse)
      VALUES (p_idQ, p_matR, p_noQ, p_texte) ;
  END IF ;
END ;
$$ ;

/*
==============================================================================
6. Tests (à exécuter un à un, après Y01, Y02 et Y04)
==============================================================================

-- 6.0 Inventaire des réponses existantes illégitimes (antérieures à Y04)
SELECT R.idQ, R.noQ, R.matricule
FROM Reponse AS R
WHERE NOT Reponse_legitime(R.idQ, R.noQ, R.matricule)
ORDER BY R.idQ, R.matricule, R.noQ ;
-- 6 lignes : questions 2, 5, 6, 7, 8 et 9 du répondant 01897627
-- (réponses sans RCM ni RO dans le jeu de données d’origine).

-- 6.1 ACCEPTÉ : question 7 (QCM facultative), choix 2, dans la période
CALL Reponse_ajouter('Q000001', 7, '02087627', '2015-08-19 10:00:00', 2, NULL) ;

-- 6.2 REFUSÉ : question QCM à laquelle on donne un texte (RO)
CALL Reponse_ajouter('Q000001', 8, '02087627', '2015-08-19 10:00:00', NULL, 'Oui') ;

-- 6.3 REFUSÉ : question QO à laquelle on donne un choix (RCM)
--     (refusé par la clé référentielle RCM_ce1 : la question 2 n’a aucun choix)
CALL Reponse_ajouter('Q000001', 2, '02087627', '2015-08-19 10:00:00', 1, NULL) ;

-- 6.4 REFUSÉ : RCM et RO simultanément (QCMO)
CALL Reponse_ajouter('Q000001', 6, '02087627', '2015-08-19 10:00:00', 1, 'DEC autre') ;

-- 6.5 REFUSÉ : saisie après la fermeture du questionnaire
CALL Reponse_ajouter('Q000001', 8, '02087627', '2015-08-25 09:00:00', 1, NULL) ;

-- 6.6 REFUSÉ : réponse sans RCM ni RO (insertion directe, hors procédure)
INSERT INTO Reponse (idQ, matricule, noQ, saisie)
  VALUES ('Q000001', '02087627', 9, '2015-08-19 10:00:00') ;

-- 6.7 REFUSÉ : nouveau formulaire sans ses réponses obligatoires
INSERT INTO Formulaire (idQ, matricule) VALUES ('Q000002', '02087627') ;

-- 6.8 ACCEPTÉ : nouveau formulaire avec ses deux réponses obligatoires,
--     dans une même transaction
BEGIN ;
  INSERT INTO Formulaire (idQ, matricule) VALUES ('Q000002', '02087627') ;
  CALL Reponse_ajouter('Q000002', 1, '02087627', '2015-09-01 14:30:00', 3, NULL) ;
  CALL Reponse_ajouter('Q000002', 2, '02087627', '2015-09-01 14:31:00', 2, NULL) ;
COMMIT ;
==============================================================================
*/

/*
============================================================================== Z
.Références :
  * [epp] CoFELI:Exemples/Sondage/Sondage_DDV.pdf
  * TD04-sondage.pdf
  * https://www.postgresql.org/docs/current/sql-createtrigger.html
--------------------------------------------------------------------------------
-- fin de Sondage_Y04.sql
============================================================================== Z
*/
