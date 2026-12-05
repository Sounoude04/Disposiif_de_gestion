/* ==========================================================================
   PROJET  : Mise en place d'un dispositif de gestion d'une entreprise
   ENTREPRISE : AFRICA BUSINESS SARL
   FICHIER : administration_africa_business.sql
   SGBD    : MySQL 8.0.20+ (rôles, FAILED_LOGIN_ATTEMPTS, SHOW_ROUTINE)

   PRÉREQUIS : exécuter d'abord africa_business_sarl_corrige.sql (tables, triggers,
               procédure, vues, jeu de test), puis ce script avec un compte disposant
               de CREATE USER, CREATE ROLE et GRANT OPTION (ex. root).

   Contenu :
     1. Vue complémentaire (employés sans données sensibles)
     2. Rôles par profil métier
     3. Privilèges par rôle (principe du moindre privilège)
     4. Comptes utilisateurs MySQL (mots de passe forts, verrouillage, expiration)
     5. Compte d'administration et compte de sauvegarde
     6. Base de test africa_busines_test (cible de la restauration)
     7. Vérifications (privilèges, tests de refus)
     8. Procédure de sauvegarde / restauration (mysqldump)

   Les droits suivent la matrice de la section 5.11 du Livrable 1.
   Les mots de passe ci-dessous sont à CHANGER avant tout usage réel.
   ========================================================================== */

USE africa_business;

/* ==========================================================================
   1. VUE COMPLÉMENTAIRE
   La table employe contient adresse et téléphone ; la table compte contient
   les empreintes de mots de passe. La Direction n'a pas accès à ces tables
   (matrice : « – ») mais a besoin des noms des vendeurs pour ses rapports.
   ========================================================================== */
CREATE OR REPLACE VIEW v_employe_public AS
SELECT matricule, nom, prenoms, fonction, service
FROM employe;

/* ==========================================================================
   2. RÔLES (un rôle par profil métier)
   ========================================================================== */
DROP ROLE IF EXISTS 'role_direction', 'role_commercial', 'role_achats',
                    'role_magasin', 'role_comptabilite', 'role_rh';

CREATE ROLE 'role_direction', 'role_commercial', 'role_achats',
            'role_magasin', 'role_comptabilite', 'role_rh';

/* ==========================================================================
   3. PRIVILÈGES PAR RÔLE
   Aucun GRANT sur africa_business.* : chaque droit est accordé table par
   table, pour ne rien ouvrir par défaut (notamment la table compte).
   ========================================================================== */

/* 3.1 DIRECTION : lecture seule pour les rapports (hors employe et compte) */
GRANT SELECT ON africa_business.client               TO 'role_direction';
GRANT SELECT ON africa_business.produit              TO 'role_direction';
GRANT SELECT ON africa_business.fournisseur          TO 'role_direction';
GRANT SELECT ON africa_business.fournir              TO 'role_direction';
GRANT SELECT ON africa_business.vente                TO 'role_direction';
GRANT SELECT ON africa_business.ligne_vente          TO 'role_direction';
GRANT SELECT ON africa_business.facture              TO 'role_direction';
GRANT SELECT ON africa_business.paiement             TO 'role_direction';
GRANT SELECT ON africa_business.commande_fournisseur TO 'role_direction';
GRANT SELECT ON africa_business.ligne_commande       TO 'role_direction';
GRANT SELECT ON africa_business.reception            TO 'role_direction';
GRANT SELECT ON africa_business.categorie            TO 'role_direction';
GRANT SELECT ON africa_business.mouvement_stock      TO 'role_direction';
GRANT SELECT ON africa_business.journal_operation    TO 'role_direction';
GRANT SELECT ON africa_business.ligne_reception      TO 'role_direction';
GRANT SELECT ON africa_business.v_facture_statut          TO 'role_direction';
GRANT SELECT ON africa_business.v_produits_seuil_critique TO 'role_direction';
GRANT SELECT ON africa_business.v_produits_a_commander    TO 'role_direction';
GRANT SELECT ON africa_business.v_employe_public          TO 'role_direction';

/* 3.2 COMMERCIAL : clients (CRU) et ventes (CRU), lecture produits et factures.
   Pas de DELETE sur client : un client ayant des ventes est désactivé, pas
   supprimé (Livrable 1, section 5.3 ; la clé étrangère RESTRICT le refuse
   de toute façon). La validation d'une vente (stock, facture) est faite par
   les triggers, qui s'exécutent avec les droits de leur créateur. */
GRANT SELECT, INSERT, UPDATE         ON africa_business.client      TO 'role_commercial';
GRANT SELECT, INSERT, UPDATE         ON africa_business.vente       TO 'role_commercial';
GRANT SELECT, INSERT, UPDATE, DELETE ON africa_business.ligne_vente TO 'role_commercial';
GRANT SELECT ON africa_business.produit          TO 'role_commercial';
GRANT SELECT ON africa_business.categorie        TO 'role_commercial';
GRANT SELECT ON africa_business.facture          TO 'role_commercial';
GRANT SELECT ON africa_business.v_facture_statut TO 'role_commercial';

/* 3.3 ACHATS : fournisseurs et commandes (CRUD), lecture produits et réceptions */
GRANT SELECT, INSERT, UPDATE         ON africa_business.fournisseur          TO 'role_achats';
GRANT SELECT, INSERT, UPDATE, DELETE ON africa_business.fournir              TO 'role_achats';
GRANT SELECT, INSERT, UPDATE         ON africa_business.commande_fournisseur TO 'role_achats';
GRANT SELECT, INSERT, UPDATE, DELETE ON africa_business.ligne_commande       TO 'role_achats';
GRANT SELECT ON africa_business.produit                   TO 'role_achats';
GRANT SELECT ON africa_business.categorie                 TO 'role_achats';
GRANT SELECT ON africa_business.reception                 TO 'role_achats';
GRANT SELECT ON africa_business.ligne_reception           TO 'role_achats';
GRANT SELECT ON africa_business.v_produits_seuil_critique TO 'role_achats';
GRANT SELECT ON africa_business.v_produits_a_commander    TO 'role_achats';

/* 3.4 MAGASIN : catalogue (ajout et modification, sauf le stock), réceptions
   (création = validation de l'entrée), lecture fournisseurs, commandes, ventes
   et mouvements de stock.
   - Le stock n'est PAS modifiable directement : l'UPDATE sur produit est limité
     par colonnes, et les ajustements d'inventaire passent par la procédure
     sp_ajuster_stock (motif obligatoire, mouvement et journal tracés).
   - Pas d'UPDATE ni de DELETE sur ligne_reception : le stock est incrémenté à
     l'insertion, une modification ultérieure le désynchroniserait. */
GRANT SELECT, INSERT ON africa_business.produit TO 'role_magasin';
GRANT UPDATE (reference, designation, id_categorie, description, prix_unitaire,
              seuil_critique, actif)
      ON africa_business.produit TO 'role_magasin';
GRANT SELECT, INSERT, UPDATE ON africa_business.categorie      TO 'role_magasin';
GRANT SELECT, INSERT         ON africa_business.reception      TO 'role_magasin';
GRANT SELECT, INSERT         ON africa_business.ligne_reception TO 'role_magasin';
GRANT SELECT ON africa_business.mouvement_stock            TO 'role_magasin';
GRANT SELECT ON africa_business.fournisseur                TO 'role_magasin';
GRANT SELECT ON africa_business.fournir                    TO 'role_magasin';
GRANT SELECT ON africa_business.commande_fournisseur       TO 'role_magasin';
GRANT SELECT ON africa_business.ligne_commande             TO 'role_magasin';
GRANT SELECT ON africa_business.vente                      TO 'role_magasin';
GRANT SELECT ON africa_business.ligne_vente                TO 'role_magasin';
GRANT SELECT ON africa_business.v_produits_seuil_critique  TO 'role_magasin';
GRANT SELECT ON africa_business.v_produits_a_commander     TO 'role_magasin';
GRANT EXECUTE ON PROCEDURE africa_business.sp_ajuster_stock TO 'role_magasin';

/* 3.5 COMPTABILITÉ : paiements (CRU, jamais de DELETE), lecture des factures,
   ventes, clients, produits et commandes fournisseurs */
GRANT SELECT, INSERT, UPDATE ON africa_business.paiement TO 'role_comptabilite';
GRANT SELECT ON africa_business.facture              TO 'role_comptabilite';
GRANT SELECT ON africa_business.vente                TO 'role_comptabilite';
GRANT SELECT ON africa_business.ligne_vente          TO 'role_comptabilite';
GRANT SELECT ON africa_business.client               TO 'role_comptabilite';
GRANT SELECT ON africa_business.produit              TO 'role_comptabilite';
GRANT SELECT ON africa_business.categorie            TO 'role_comptabilite';
GRANT SELECT ON africa_business.commande_fournisseur TO 'role_comptabilite';
GRANT SELECT ON africa_business.ligne_commande       TO 'role_comptabilite';
GRANT SELECT ON africa_business.v_facture_statut     TO 'role_comptabilite';

/* 3.6 RH : employés et comptes d'accès (CRUD), rien d'autre */
GRANT SELECT, INSERT, UPDATE, DELETE ON africa_business.employe TO 'role_rh';
GRANT SELECT, INSERT, UPDATE, DELETE ON africa_business.compte  TO 'role_rh';

/* ==========================================================================
   4. COMPTES UTILISATEURS MYSQL
   - mots de passe de 16 caractères (majuscules, minuscules, chiffres, symboles)
   - verrouillage 1 jour après 5 échecs de connexion (Livrable 1, section 5.1)
   - expiration du mot de passe tous les 90 jours
   - connexion locale uniquement (@localhost) ; adapter l'hôte si le serveur
     est distant
   ========================================================================== */
DROP USER IF EXISTS 'u_direction'@'localhost', 'u_commercial'@'localhost',
                    'u_achats'@'localhost',    'u_magasin'@'localhost',
                    'u_comptabilite'@'localhost', 'u_rh'@'localhost';

CREATE USER 'u_direction'@'localhost'    IDENTIFIED BY 'V7ch%w+65ssbkQUQ'
    FAILED_LOGIN_ATTEMPTS 5 PASSWORD_LOCK_TIME 1 PASSWORD EXPIRE INTERVAL 90 DAY;
CREATE USER 'u_commercial'@'localhost'   IDENTIFIED BY 'Dvk0pi0C6a#hwyBv'
    FAILED_LOGIN_ATTEMPTS 5 PASSWORD_LOCK_TIME 1 PASSWORD EXPIRE INTERVAL 90 DAY;
CREATE USER 'u_achats'@'localhost'       IDENTIFIED BY 'rWzs%a0#q8u%Tyuf'
    FAILED_LOGIN_ATTEMPTS 5 PASSWORD_LOCK_TIME 1 PASSWORD EXPIRE INTERVAL 90 DAY;
CREATE USER 'u_magasin'@'localhost'      IDENTIFIED BY 'iD5YV3imjh#GfkvD'
    FAILED_LOGIN_ATTEMPTS 5 PASSWORD_LOCK_TIME 1 PASSWORD EXPIRE INTERVAL 90 DAY;
CREATE USER 'u_comptabilite'@'localhost' IDENTIFIED BY 'ndCVB%u5FpMTzcKo'
    FAILED_LOGIN_ATTEMPTS 5 PASSWORD_LOCK_TIME 1 PASSWORD EXPIRE INTERVAL 90 DAY;
CREATE USER 'u_rh'@'localhost'           IDENTIFIED BY 'aJ7yYib%SsfxR+qp'
    FAILED_LOGIN_ATTEMPTS 5 PASSWORD_LOCK_TIME 1 PASSWORD EXPIRE INTERVAL 90 DAY;

GRANT 'role_direction'    TO 'u_direction'@'localhost';
GRANT 'role_commercial'   TO 'u_commercial'@'localhost';
GRANT 'role_achats'       TO 'u_achats'@'localhost';
GRANT 'role_magasin'      TO 'u_magasin'@'localhost';
GRANT 'role_comptabilite' TO 'u_comptabilite'@'localhost';
GRANT 'role_rh'           TO 'u_rh'@'localhost';

/* Le rôle est activé automatiquement à la connexion */
SET DEFAULT ROLE ALL TO
    'u_direction'@'localhost', 'u_commercial'@'localhost', 'u_achats'@'localhost',
    'u_magasin'@'localhost',   'u_comptabilite'@'localhost', 'u_rh'@'localhost';

/* ==========================================================================
   5. COMPTE D'ADMINISTRATION ET COMPTE DE SAUVEGARDE (rôle « Administrateur »
      du Livrable 1, section 4.1)
   ========================================================================== */
DROP USER IF EXISTS 'u_admin_bd'@'localhost', 'u_backup'@'localhost';

/* Administrateur : tous les droits sur les deux bases, sans GRANT OPTION ni
   droits globaux (pas de CREATE USER, pas de SUPER) */
CREATE USER 'u_admin_bd'@'localhost' IDENTIFIED BY 'q=nIF2A=UvEfHJH5'
    FAILED_LOGIN_ATTEMPTS 5 PASSWORD_LOCK_TIME 1 PASSWORD EXPIRE INTERVAL 90 DAY;
GRANT ALL PRIVILEGES ON africa_business.* TO 'u_admin_bd'@'localhost';

/* Sauvegarde : lecture seule, suffisante pour mysqldump --single-transaction
   --routines (--no-tablespaces évite d'exiger le privilège global PROCESS ;
   SHOW_ROUTINE, global et en lecture seule, permet de sauvegarder la procédure
   sp_ajuster_stock) */
CREATE USER 'u_backup'@'localhost' IDENTIFIED BY 'p1%#0Ve3v#vO=5s0'
    FAILED_LOGIN_ATTEMPTS 5 PASSWORD_LOCK_TIME 1 PASSWORD EXPIRE INTERVAL 90 DAY;
GRANT SELECT, SHOW VIEW, TRIGGER, LOCK TABLES, EVENT
    ON africa_business.* TO 'u_backup'@'localhost';
GRANT SHOW_ROUTINE ON *.* TO 'u_backup'@'localhost';

/* ==========================================================================
   6. BASE DE TEST africa_busines_test (nom exact de l'énoncé)
   Elle reçoit la restauration de la sauvegarde (section 8). Elle est créée
   avec le même jeu de caractères que la base source.
   ========================================================================== */
DROP DATABASE IF EXISTS africa_busines_test;
CREATE DATABASE africa_busines_test
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_unicode_ci;

GRANT ALL PRIVILEGES ON africa_busines_test.* TO 'u_admin_bd'@'localhost';

FLUSH PRIVILEGES;

/* ==========================================================================
   7. VÉRIFICATIONS
   ========================================================================== */

/* 7.1 Comptes créés */
SELECT user, host, account_locked, password_lifetime
FROM mysql.user
WHERE user LIKE 'u\_%'
ORDER BY user;

/* 7.2 Privilèges effectifs de chaque profil (rôle inclus) */
SHOW GRANTS FOR 'u_direction'@'localhost'    USING 'role_direction';
SHOW GRANTS FOR 'u_commercial'@'localhost'   USING 'role_commercial';
SHOW GRANTS FOR 'u_achats'@'localhost'       USING 'role_achats';
SHOW GRANTS FOR 'u_magasin'@'localhost'      USING 'role_magasin';
SHOW GRANTS FOR 'u_comptabilite'@'localhost' USING 'role_comptabilite';
SHOW GRANTS FOR 'u_rh'@'localhost'           USING 'role_rh';
SHOW GRANTS FOR 'u_admin_bd'@'localhost';
SHOW GRANTS FOR 'u_backup'@'localhost';

/* 7.3 Tests de refus à faire en se connectant avec chaque compte
       (mysql -u <compte> -p africa_business). Résultats attendus :

   u_commercial  : SELECT * FROM compte;                       -> ERROR 1142 (refusé)
   u_commercial  : INSERT INTO paiement ...;                   -> ERROR 1142 (refusé)
   u_commercial  : UPDATE vente SET statut='validee' WHERE id_vente=<n en_cours>;
                                                               -> accepté (stock et facture mis à jour par les triggers)
   u_magasin     : INSERT INTO facture ...;                    -> ERROR 1142 (refusé)
   u_magasin     : UPDATE produit SET stock_disponible=50 WHERE id_produit=1;
                                                               -> ERROR 1143 (colonne stock_disponible non modifiable)
   u_magasin     : CALL sp_ajuster_stock(1, 7, 'EMP005', 'Inventaire');
                                                               -> accepté (mouvement et journal créés)
   u_magasin     : UPDATE produit SET prix_unitaire=460000 WHERE id_produit=1;
                                                               -> accepté
   u_comptabilite: UPDATE produit SET prix_unitaire=1;         -> ERROR 1142 (refusé)
   u_comptabilite: INSERT INTO paiement (montant incomplet) ;  -> refusé par le trigger RG4
   u_direction   : SELECT * FROM compte;                       -> ERROR 1142 (refusé)
   u_direction   : SELECT * FROM v_employe_public;             -> accepté
   u_direction   : DELETE FROM client;                         -> ERROR 1142 (refusé)
   u_rh          : SELECT * FROM vente;                        -> ERROR 1142 (refusé)
   u_achats      : INSERT INTO ligne_vente ...;                -> ERROR 1142 (refusé)
*/

/* ==========================================================================
   8. SAUVEGARDE COMPLÈTE ET RESTAURATION (à exécuter en ligne de commande,
      hors du client MySQL ; voir aussi sauvegarde_restauration.bat / .sh)

   8.1 Sauvegarde complète (structure + données + triggers + vues) :

       mysqldump -u u_backup -p --single-transaction --triggers --routines
                 --no-tablespaces --default-character-set=utf8mb4
                 --result-file=sauvegarde_africa_business.sql africa_business

   8.2 Restauration dans la nouvelle base (créée à la section 6) :

       mysql -u root -p africa_busines_test
             -e "source sauvegarde_africa_business.sql"

       Le compte de restauration doit être root (ou avoir SET_USER_ID) car
       le dump recrée les triggers et vues avec leur DEFINER d'origine.

   8.3 Contrôle : comparer les deux bases (requête ci-dessous, à lancer en
       root ou avec un compte ayant accès aux deux bases).
   ========================================================================== */

/* Comptages comparés : source et copie doivent être égaux sur chaque ligne */
SELECT * , source - copie AS ecart FROM (
SELECT 'employe' AS table_nom,
       (SELECT COUNT(*) FROM africa_business.employe)      AS source,
       (SELECT COUNT(*) FROM africa_busines_test.employe)  AS copie
UNION ALL SELECT 'compte',
       (SELECT COUNT(*) FROM africa_business.compte),      (SELECT COUNT(*) FROM africa_busines_test.compte)
UNION ALL SELECT 'client',
       (SELECT COUNT(*) FROM africa_business.client),      (SELECT COUNT(*) FROM africa_busines_test.client)
UNION ALL SELECT 'produit',
       (SELECT COUNT(*) FROM africa_business.produit),     (SELECT COUNT(*) FROM africa_busines_test.produit)
UNION ALL SELECT 'fournisseur',
       (SELECT COUNT(*) FROM africa_business.fournisseur), (SELECT COUNT(*) FROM africa_busines_test.fournisseur)
UNION ALL SELECT 'fournir',
       (SELECT COUNT(*) FROM africa_business.fournir),     (SELECT COUNT(*) FROM africa_busines_test.fournir)
UNION ALL SELECT 'vente',
       (SELECT COUNT(*) FROM africa_business.vente),       (SELECT COUNT(*) FROM africa_busines_test.vente)
UNION ALL SELECT 'ligne_vente',
       (SELECT COUNT(*) FROM africa_business.ligne_vente), (SELECT COUNT(*) FROM africa_busines_test.ligne_vente)
UNION ALL SELECT 'facture',
       (SELECT COUNT(*) FROM africa_business.facture),     (SELECT COUNT(*) FROM africa_busines_test.facture)
UNION ALL SELECT 'paiement',
       (SELECT COUNT(*) FROM africa_business.paiement),    (SELECT COUNT(*) FROM africa_busines_test.paiement)
UNION ALL SELECT 'commande_fournisseur',
       (SELECT COUNT(*) FROM africa_business.commande_fournisseur), (SELECT COUNT(*) FROM africa_busines_test.commande_fournisseur)
UNION ALL SELECT 'ligne_commande',
       (SELECT COUNT(*) FROM africa_business.ligne_commande),       (SELECT COUNT(*) FROM africa_busines_test.ligne_commande)
UNION ALL SELECT 'reception',
       (SELECT COUNT(*) FROM africa_business.reception),   (SELECT COUNT(*) FROM africa_busines_test.reception)
UNION ALL SELECT 'ligne_reception',
       (SELECT COUNT(*) FROM africa_business.ligne_reception),      (SELECT COUNT(*) FROM africa_busines_test.ligne_reception)
UNION ALL SELECT 'categorie',
       (SELECT COUNT(*) FROM africa_business.categorie),            (SELECT COUNT(*) FROM africa_busines_test.categorie)
UNION ALL SELECT 'mouvement_stock',
       (SELECT COUNT(*) FROM africa_business.mouvement_stock),      (SELECT COUNT(*) FROM africa_busines_test.mouvement_stock)
UNION ALL SELECT 'journal_operation',
       (SELECT COUNT(*) FROM africa_business.journal_operation),    (SELECT COUNT(*) FROM africa_busines_test.journal_operation)
) AS comparaison;

/* Triggers, procédure et vues restaurés (attendu : 12 triggers, 1 procédure, 4 vues dont v_employe_public) */
SELECT 'triggers' AS element, COUNT(*) AS nombre
FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA = 'africa_busines_test'
UNION ALL
SELECT 'vues', COUNT(*)
FROM information_schema.VIEWS WHERE TABLE_SCHEMA = 'africa_busines_test'
UNION ALL
SELECT 'procedures', COUNT(*)
FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA = 'africa_busines_test';
