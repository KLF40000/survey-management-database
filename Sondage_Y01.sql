/*
============================================================================== A
Produit : CoFELI:Exemple/Sondage
Trimestre : 2026-3
Composant : Sondage_Y01.sql
Encodage : UTF-8, sans BOM; fin de ligne Unix (LF)
Plateforme : PostgreSQL 9.4 à 16.2
============================================================================== A
*/

/*
============================================================================== B
                                      Y01
                              Modifier le schéma
--------------------------------------------------------------------------------
. Ajouter un type (DOMAIN) pour représenter un point dans le temps (TIMESTAMP)
   à la seconde près.

. Modifier l’identifiant et le type des attributs dateDebut (-> ouverture) et
   dateFin (-> fermeture) de la table Questionnaire.

. Retirer l’attribut dateReponse de Formulaire et ajouter l’attribut saisie à
   la table Reponse afin que désormais soit consigné non pas la date de saisie
   de la réponse au formulaire, mais le moment de la saisie (à la seconde près)
   de la réponse.

. Pour les données existantes, lors de leur migration, assumer que le moment
   de la saisie de la réponse est midi à la dateReponse du formulaire associé
   à la réponse.

Préalable : Sondage_ini.sql, Sondage_cre.sql et Sondage_jdd-val.sql exécutés.
Le script doit être exécuté une seule fois (il transforme le schéma existant).
============================================================================== B
*/

SET SCHEMA 'Sondage' ;

-- -----------------------------------------------------------------------------
-- 1. Domaine EstampilleM : un moment dans le temps, à la seconde près.
--    TIMESTAMP(0) arrondit automatiquement les fractions de seconde.
-- -----------------------------------------------------------------------------
CREATE DOMAIN EstampilleM AS
  TIMESTAMP(0) WITHOUT TIME ZONE ;

-- -----------------------------------------------------------------------------
-- 2. Questionnaire : dateDebut -> ouverture, dateFin -> fermeture.
--
--    Choix de migration :
--      - ouverture = dateDebut à 00:00:00 (début de la journée);
--      - fermeture = dateFin à 23:59:59 (fin de la journée).
--    Ainsi, la période de saisie reste exactement la même qu’avant :
--    une réponse saisie n’importe quand le jour de dateFin est toujours valide.
--
--    La contrainte Questionnaire_date (dateDebut <= dateFin) suit
--    automatiquement le renommage des colonnes.
-- -----------------------------------------------------------------------------
ALTER TABLE Questionnaire RENAME COLUMN dateDebut TO ouverture ;
ALTER TABLE Questionnaire RENAME COLUMN dateFin   TO fermeture ;

ALTER TABLE Questionnaire
  ALTER COLUMN ouverture TYPE EstampilleM
    USING (ouverture + TIME '00:00:00'),
  ALTER COLUMN fermeture TYPE EstampilleM
    USING (fermeture + TIME '23:59:59') ;

-- -----------------------------------------------------------------------------
-- 3. Reponse : ajout de l’attribut saisie.
--    a) ajouter la colonne (sans NOT NULL, car les lignes existantes n’ont pas
--       encore de valeur);
--    b) migrer les données : midi à la dateReponse du formulaire associé;
--    c) une fois toutes les lignes remplies, imposer NOT NULL.
-- -----------------------------------------------------------------------------
ALTER TABLE Reponse
  ADD COLUMN saisie EstampilleM ;

UPDATE Reponse AS R
  SET saisie = F.dateReponse + TIME '12:00:00'
  FROM Formulaire AS F
  WHERE F.idQ = R.idQ
    AND F.matricule = R.matricule ;

ALTER TABLE Reponse
  ALTER COLUMN saisie SET NOT NULL ;

-- -----------------------------------------------------------------------------
-- 4. Formulaire : retrait de l’attribut dateReponse.
--    Doit être fait APRÈS la migration (étape 3), sinon la donnée serait perdue.
--
--    Remarque : les formulaires qui n’ont aucune réponse perdent leur date,
--    puisque celle-ci n’est plus conservée qu’au niveau des réponses.
--    C’est une conséquence directe de la modification demandée.
-- -----------------------------------------------------------------------------
ALTER TABLE Formulaire
  DROP COLUMN dateReponse ;

-- -----------------------------------------------------------------------------
-- Vérifications (facultatives)
-- -----------------------------------------------------------------------------
-- SELECT idQ, ouverture, fermeture FROM Questionnaire ;
-- SELECT idQ, matricule, noQ, saisie FROM Reponse ORDER BY idQ, matricule, noQ ;

/*
============================================================================== Z
.Références :
  * [epp] CoFELI:Exemples/Sondage/Sondage_DDV.pdf
  * TD04-sondage.pdf
--------------------------------------------------------------------------------
-- fin de Sondage_Y01.sql
============================================================================== Z
*/
