/*
============================================================================== A
Produit : CoFELI:Exemple/Sondage
Trimestre : 2026-3
Composant : Sondage_Y03.sql
Encodage : UTF-8, sans BOM; fin de ligne Unix (LF)
Plateforme : PostgreSQL 9.4 à 16.2
============================================================================== A
*/

/*
==============================================================================
                                      Y03
                               Définir une vue
==============================================================================

Choix_a_corriger : Présenter les questions de type QCM ou QCMO dont les choix
ne sont pas correctement numérotés au sens de la fonction Choix_corrects.
Pour chaque question concernée, présenter le questionnaire, le numéro de la
question, son libellé ainsi que les choix actuellement définis.

Préalable : Sondage_Y02.sql exécuté (fonctions Choix_nb et Choix_corrects).

Conception
. Une ligne par question à corriger.
. Les choix actuellement définis sont regroupés dans une seule colonne
  (string_agg), triés par numéro, sous la forme « no : description ».
. LEFT JOIN : une question sans aucun choix apparaîtrait quand même
  (avec choix à NULL) si elle était jugée incorrecte.
==============================================================================
*/

SET SCHEMA 'Sondage' ;

CREATE OR REPLACE VIEW Choix_a_corriger AS
  SELECT
    Q.idQ,
    Q.noQ,
    Q.libelle,
    Q.typeQ,
    Choix_nb(Q.idQ, Q.noQ) AS nb_choix,
    string_agg(C.noChoix || ' : ' || C.description, ' | '
               ORDER BY C.noChoix) AS choix
  FROM Question AS Q
    LEFT JOIN ChoixQCM AS C
      ON C.idQ = Q.idQ AND C.noQ = Q.noQ
  WHERE Q.typeQ IN ('QCM', 'QCMO')
    AND NOT Choix_corrects(Q.idQ, Q.noQ)
  GROUP BY Q.idQ, Q.noQ, Q.libelle, Q.typeQ ;

-- -----------------------------------------------------------------------------
-- Test
-- -----------------------------------------------------------------------------
-- Avec le jeu de données valide, tous les choix sont bien numérotés :
--   SELECT * FROM Choix_a_corriger ;   -- 0 ligne
--
-- Pour voir la vue à l’œuvre, ajouter un choix mal numéroté (5 au lieu de 3)
-- puis l’effacer :
--   INSERT INTO ChoixQCM (idQ, noQ, noChoix, description)
--     VALUES ('Q000001', 9, 5, 'Un peu') ;
--   SELECT * FROM Choix_a_corriger ;
--   -- Q000001 | 9 | Q3 - Connaissez-vous le langage SQL? | QCM | 3
--   --         | 1 : Oui | 2 : Non | 5 : Un peu
--   DELETE FROM ChoixQCM WHERE idQ = 'Q000001' AND noQ = 9 AND noChoix = 5 ;

/*
============================================================================== Z
.Références :
  * [epp] CoFELI:Exemples/Sondage/Sondage_DDV.pdf
  * TD04-sondage.pdf
--------------------------------------------------------------------------------
-- fin de Sondage_Y03.sql
============================================================================== Z
*/
