/* ==========================================================================
   PROJET  : Mise en place d'un dispositif de gestion d'une entreprise
   ENTREPRISE : AFRICA BUSINESS SARL (matériel informatique et bureautique)
   FICHIER : africa_business_sarl_corrige.sql  (remplace africa_business_sarl.sql)
   SGBD    : MySQL 8.0.20+

   ATTENTION : ce script supprime puis recrée la base africa_business.
               À exécuter avec root, avant administration_africa_business.sql.

   Contenu :
     1. Création de la base
     2. Tables et contraintes d'intégrité (17 tables)
     3. Triggers et procédure stockée (règles de gestion RG2 à RG5)
     4. Vues
     5. Jeu de données de test
     6. Requêtes SQL d'exploitation

   Corrections par rapport à la première version :
     - mots de passe salés (SHA-256 + sel) ;
     - champs du Livrable 1 ajoutés (code client, type client, catégorie en table,
       description produit, personne à contacter, délai de livraison, date
       d'embauche, profil/état du compte, type comptant/différé, observations
       de réception, statut « partiellement reçue ») ;
     - suppression logique (colonne actif) pour clients, produits, fournisseurs,
       employés ;
     - tables mouvement_stock et journal_operation (traçabilité) ;
     - vente validée ou annulée verrouillée : plus de modification des lignes ;
     - annulation d'une vente validée : stock restitué, facture annulée,
       refusée si la facture est payée ;
     - facture non modifiable ni supprimable (sauf passage à « annulée ») ;
     - paiement : date cohérente, type calculé, facture annulée refusée ;
     - réception : produit et quantité contrôlés par rapport à la commande ;
     - ajustement de stock uniquement par la procédure sp_ajuster_stock ;
     - jeu de test illustrant RG5 (produit au seuil critique) ;
     - requête 6.1 avec départage des ex æquo.
   ========================================================================== */

/* ==========================================================================
   1. CRÉATION DE LA BASE
   ========================================================================== */
DROP DATABASE IF EXISTS africa_business;
CREATE DATABASE africa_business
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_unicode_ci;
USE africa_business;

/* ==========================================================================
   2. CRÉATION DES TABLES
   ========================================================================== */

/* 2.1 Employés (RG1) */
CREATE TABLE employe (
    matricule       VARCHAR(10)  NOT NULL,
    nom             VARCHAR(50)  NOT NULL,
    prenoms         VARCHAR(100) NOT NULL,
    adresse         VARCHAR(150) NOT NULL,
    telephone       VARCHAR(20)  NOT NULL,
    fonction        VARCHAR(50)  NOT NULL,
    service         ENUM('Direction Générale','Commercial','Achats','Magasin',
                         'Comptabilité','Ressources Humaines') NOT NULL,
    date_embauche   DATE         NOT NULL DEFAULT (CURRENT_DATE),
    actif           BOOLEAN      NOT NULL DEFAULT TRUE,
    CONSTRAINT pk_employe PRIMARY KEY (matricule),
    CONSTRAINT uq_employe_tel UNIQUE (telephone)
) ENGINE=InnoDB;

/* 2.2 Comptes d'accès (RG1 : identifiant + mot de passe, module d'authentification)
       Le mot de passe est stocké sous forme d'empreinte SHA-256 de (sel + mot de passe) */
CREATE TABLE compte (
    id_compte       INT          NOT NULL AUTO_INCREMENT,
    matricule       VARCHAR(10)  NOT NULL,
    identifiant     VARCHAR(50)  NOT NULL,
    sel             CHAR(32)     NOT NULL COMMENT 'Sel aléatoire propre au compte',
    mot_de_passe    CHAR(64)     NOT NULL COMMENT 'SHA-256 de sel + mot de passe',
    profil          ENUM('direction','commercial','achats','magasin',
                         'comptabilite','rh','administrateur') NOT NULL,
    etat            ENUM('actif','verrouille','desactive') NOT NULL DEFAULT 'actif',
    date_creation   DATE         NOT NULL DEFAULT (CURRENT_DATE),
    CONSTRAINT pk_compte PRIMARY KEY (id_compte),
    CONSTRAINT uq_compte_identifiant UNIQUE (identifiant),
    CONSTRAINT uq_compte_employe UNIQUE (matricule),
    CONSTRAINT fk_compte_employe FOREIGN KEY (matricule)
        REFERENCES employe (matricule) ON UPDATE CASCADE ON DELETE CASCADE
) ENGINE=InnoDB;

/* 2.3 Clients */
CREATE TABLE client (
    id_client       INT          NOT NULL AUTO_INCREMENT,
    code_client     VARCHAR(10)  NOT NULL,
    nom             VARCHAR(80)  NOT NULL,
    prenoms         VARCHAR(100) NULL,
    type_client     ENUM('particulier','entreprise') NOT NULL,
    adresse         VARCHAR(150) NULL,
    telephone       VARCHAR(20)  NOT NULL,
    email           VARCHAR(100) NULL,
    date_creation   DATE         NOT NULL DEFAULT (CURRENT_DATE),
    actif           BOOLEAN      NOT NULL DEFAULT TRUE,
    CONSTRAINT pk_client PRIMARY KEY (id_client),
    CONSTRAINT uq_client_code UNIQUE (code_client),
    CONSTRAINT uq_client_tel UNIQUE (telephone)
) ENGINE=InnoDB;

/* 2.4 Catégories de produits */
CREATE TABLE categorie (
    id_categorie    INT          NOT NULL AUTO_INCREMENT,
    libelle         VARCHAR(50)  NOT NULL,
    CONSTRAINT pk_categorie PRIMARY KEY (id_categorie),
    CONSTRAINT uq_categorie_libelle UNIQUE (libelle)
) ENGINE=InnoDB;

/* 2.5 Produits (catalogue + stock) */
CREATE TABLE produit (
    id_produit       INT           NOT NULL AUTO_INCREMENT,
    reference        VARCHAR(20)   NOT NULL,
    designation      VARCHAR(100)  NOT NULL,
    id_categorie     INT           NOT NULL,
    description      VARCHAR(255)  NULL,
    prix_unitaire    DECIMAL(12,2) NOT NULL,
    stock_disponible INT           NOT NULL DEFAULT 0,
    seuil_critique   INT           NOT NULL DEFAULT 5,
    actif            BOOLEAN       NOT NULL DEFAULT TRUE,
    CONSTRAINT pk_produit PRIMARY KEY (id_produit),
    CONSTRAINT uq_produit_reference UNIQUE (reference),
    CONSTRAINT uq_produit_designation UNIQUE (designation),
    CONSTRAINT fk_produit_categorie FOREIGN KEY (id_categorie)
        REFERENCES categorie (id_categorie) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT ck_produit_prix CHECK (prix_unitaire > 0),
    CONSTRAINT ck_produit_stock CHECK (stock_disponible >= 0),
    CONSTRAINT ck_produit_seuil CHECK (seuil_critique >= 0)
) ENGINE=InnoDB;

/* 2.6 Fournisseurs */
CREATE TABLE fournisseur (
    id_fournisseur   INT          NOT NULL AUTO_INCREMENT,
    raison_sociale   VARCHAR(100) NOT NULL,
    adresse          VARCHAR(150) NULL,
    telephone        VARCHAR(20)  NOT NULL,
    email            VARCHAR(100) NULL,
    personne_contact VARCHAR(100) NULL,
    actif            BOOLEAN      NOT NULL DEFAULT TRUE,
    CONSTRAINT pk_fournisseur PRIMARY KEY (id_fournisseur),
    CONSTRAINT uq_fournisseur_rs UNIQUE (raison_sociale)
) ENGINE=InnoDB;

/* 2.7 Association Produit - Fournisseur (RG5 : un produit peut avoir plusieurs fournisseurs) */
CREATE TABLE fournir (
    id_produit            INT           NOT NULL,
    id_fournisseur        INT           NOT NULL,
    prix_achat            DECIMAL(12,2) NOT NULL,
    delai_livraison_jours INT           NULL,
    CONSTRAINT pk_fournir PRIMARY KEY (id_produit, id_fournisseur),
    CONSTRAINT fk_fournir_produit FOREIGN KEY (id_produit)
        REFERENCES produit (id_produit) ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_fournir_fournisseur FOREIGN KEY (id_fournisseur)
        REFERENCES fournisseur (id_fournisseur) ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT ck_fournir_prix CHECK (prix_achat > 0),
    CONSTRAINT ck_fournir_delai CHECK (delai_livraison_jours IS NULL OR delai_livraison_jours >= 0)
) ENGINE=InnoDB;

/* 2.8 Ventes (RG2) */
CREATE TABLE vente (
    id_vente             INT         NOT NULL AUTO_INCREMENT,
    date_vente           DATE        NOT NULL,
    id_client            INT         NOT NULL,
    matricule_commercial VARCHAR(10) NOT NULL,
    statut               ENUM('en_cours','validee','annulee') NOT NULL DEFAULT 'en_cours',
    CONSTRAINT pk_vente PRIMARY KEY (id_vente),
    CONSTRAINT fk_vente_client FOREIGN KEY (id_client)
        REFERENCES client (id_client) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_vente_commercial FOREIGN KEY (matricule_commercial)
        REFERENCES employe (matricule) ON UPDATE CASCADE ON DELETE RESTRICT
) ENGINE=InnoDB;

/* 2.9 Lignes de vente (un client peut acheter plusieurs produits par vente) */
CREATE TABLE ligne_vente (
    id_vente        INT           NOT NULL,
    id_produit      INT           NOT NULL,
    quantite        INT           NOT NULL,
    prix_unitaire   DECIMAL(12,2) NULL COMMENT 'Prix figé au moment de la vente',
    CONSTRAINT pk_ligne_vente PRIMARY KEY (id_vente, id_produit),
    CONSTRAINT fk_lv_vente FOREIGN KEY (id_vente)
        REFERENCES vente (id_vente) ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_lv_produit FOREIGN KEY (id_produit)
        REFERENCES produit (id_produit) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT ck_lv_quantite CHECK (quantite > 0)
) ENGINE=InnoDB;

/* 2.10 Factures (RG3 : une vente validée = une et une seule facture, sans TVA) */
CREATE TABLE facture (
    id_facture      INT           NOT NULL AUTO_INCREMENT,
    numero          VARCHAR(20)   NOT NULL,
    date_facture    DATE          NOT NULL,
    id_vente        INT           NOT NULL,
    montant_net     DECIMAL(14,2) NOT NULL COMMENT 'Net à payer, sans TVA',
    statut          ENUM('emise','annulee') NOT NULL DEFAULT 'emise',
    CONSTRAINT pk_facture PRIMARY KEY (id_facture),
    CONSTRAINT uq_facture_numero UNIQUE (numero),
    CONSTRAINT uq_facture_vente UNIQUE (id_vente),
    CONSTRAINT fk_facture_vente FOREIGN KEY (id_vente)
        REFERENCES vente (id_vente) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT ck_facture_montant CHECK (montant_net >= 0)
) ENGINE=InnoDB;

/* 2.11 Paiements (RG4 : un paiement intégral pour une seule facture) */
CREATE TABLE paiement (
    id_paiement         INT           NOT NULL AUTO_INCREMENT,
    id_facture          INT           NOT NULL,
    date_paiement       DATE          NOT NULL,
    montant             DECIMAL(14,2) NOT NULL,
    mode_paiement       ENUM('Espèces','Virement','Chèque','Mobile Money') NOT NULL,
    type_paiement       ENUM('comptant','differe') NOT NULL DEFAULT 'comptant'
                        COMMENT 'Calculé par trigger : comptant si payé le jour de la facture',
    matricule_comptable VARCHAR(10)   NOT NULL,
    CONSTRAINT pk_paiement PRIMARY KEY (id_paiement),
    CONSTRAINT uq_paiement_facture UNIQUE (id_facture),
    CONSTRAINT fk_paiement_facture FOREIGN KEY (id_facture)
        REFERENCES facture (id_facture) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_paiement_comptable FOREIGN KEY (matricule_comptable)
        REFERENCES employe (matricule) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT ck_paiement_montant CHECK (montant > 0)
) ENGINE=InnoDB;

/* 2.12 Commandes fournisseurs (RG5) */
CREATE TABLE commande_fournisseur (
    id_commande      INT          NOT NULL AUTO_INCREMENT,
    date_commande    DATE         NOT NULL,
    id_fournisseur   INT          NOT NULL,
    matricule_achats VARCHAR(10)  NOT NULL,
    statut           ENUM('emise','partiellement_recue','recue','annulee') NOT NULL DEFAULT 'emise',
    CONSTRAINT pk_commande PRIMARY KEY (id_commande),
    CONSTRAINT fk_cmd_fournisseur FOREIGN KEY (id_fournisseur)
        REFERENCES fournisseur (id_fournisseur) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_cmd_employe FOREIGN KEY (matricule_achats)
        REFERENCES employe (matricule) ON UPDATE CASCADE ON DELETE RESTRICT
) ENGINE=InnoDB;

CREATE TABLE ligne_commande (
    id_commande     INT           NOT NULL,
    id_produit      INT           NOT NULL,
    quantite        INT           NOT NULL,
    prix_achat      DECIMAL(12,2) NOT NULL,
    CONSTRAINT pk_ligne_commande PRIMARY KEY (id_commande, id_produit),
    CONSTRAINT fk_lc_commande FOREIGN KEY (id_commande)
        REFERENCES commande_fournisseur (id_commande) ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_lc_produit FOREIGN KEY (id_produit)
        REFERENCES produit (id_produit) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT ck_lc_quantite CHECK (quantite > 0),
    CONSTRAINT ck_lc_prix CHECK (prix_achat > 0)
) ENGINE=InnoDB;

/* 2.13 Réceptions : l'insertion des lignes de réception vaut validation de l'entrée
        en stock par le Magasin */
CREATE TABLE reception (
    id_reception      INT          NOT NULL AUTO_INCREMENT,
    id_commande       INT          NOT NULL,
    date_reception    DATE         NOT NULL,
    matricule_magasin VARCHAR(10)  NOT NULL,
    observations      VARCHAR(255) NULL COMMENT 'Écarts, produits défectueux',
    CONSTRAINT pk_reception PRIMARY KEY (id_reception),
    CONSTRAINT fk_rec_commande FOREIGN KEY (id_commande)
        REFERENCES commande_fournisseur (id_commande) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_rec_employe FOREIGN KEY (matricule_magasin)
        REFERENCES employe (matricule) ON UPDATE CASCADE ON DELETE RESTRICT
) ENGINE=InnoDB;

CREATE TABLE ligne_reception (
    id_reception    INT NOT NULL,
    id_produit      INT NOT NULL,
    quantite_recue  INT NOT NULL,
    CONSTRAINT pk_ligne_reception PRIMARY KEY (id_reception, id_produit),
    CONSTRAINT fk_lr_reception FOREIGN KEY (id_reception)
        REFERENCES reception (id_reception) ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_lr_produit FOREIGN KEY (id_produit)
        REFERENCES produit (id_produit) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT ck_lr_quantite CHECK (quantite_recue > 0)
) ENGINE=InnoDB;

/* 2.14 Mouvements de stock (entrées, sorties, retours, ajustements) */
CREATE TABLE mouvement_stock (
    id_mouvement   INT          NOT NULL AUTO_INCREMENT,
    date_mouvement DATETIME     NOT NULL,
    id_produit     INT          NOT NULL,
    nature         ENUM('sortie_vente','entree_reception','retour_annulation','ajustement') NOT NULL,
    quantite       INT          NOT NULL COMMENT 'Positive = entrée, négative = sortie',
    matricule      VARCHAR(10)  NULL,
    reference      VARCHAR(40)  NULL,
    motif          VARCHAR(150) NULL,
    CONSTRAINT pk_mouvement PRIMARY KEY (id_mouvement),
    CONSTRAINT fk_mvt_produit FOREIGN KEY (id_produit)
        REFERENCES produit (id_produit) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_mvt_employe FOREIGN KEY (matricule)
        REFERENCES employe (matricule) ON UPDATE CASCADE ON DELETE RESTRICT
) ENGINE=InnoDB;

/* 2.15 Journal des opérations sensibles (annulations, ajustements de stock) */
CREATE TABLE journal_operation (
    id_journal      INT          NOT NULL AUTO_INCREMENT,
    date_operation  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    utilisateur     VARCHAR(100) NOT NULL,
    action          VARCHAR(40)  NOT NULL,
    table_cible     VARCHAR(40)  NOT NULL,
    reference       VARCHAR(40)  NULL,
    detail          VARCHAR(255) NULL,
    CONSTRAINT pk_journal PRIMARY KEY (id_journal)
) ENGINE=InnoDB;

/* Index complémentaires pour les requêtes d'exploitation */
CREATE INDEX idx_vente_date     ON vente (date_vente);
CREATE INDEX idx_vente_client   ON vente (id_client);
CREATE INDEX idx_facture_date   ON facture (date_facture);
CREATE INDEX idx_mvt_produit    ON mouvement_stock (id_produit, date_mouvement);

/* ==========================================================================
   3. TRIGGERS ET PROCÉDURE STOCKÉE (règles de gestion)
   ========================================================================== */
DELIMITER $$

/* ---------- VENTES (RG2, RG3) ---------- */

/* Une vente est toujours créée « en_cours » : la validation passe par le trigger de mise à jour */
CREATE TRIGGER trg_vente_before_insert
BEFORE INSERT ON vente
FOR EACH ROW
BEGIN
    IF NEW.statut <> 'en_cours' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Une vente doit être créée au statut en_cours, puis validée';
    END IF;
END$$

/* Contrôles avant changement de statut ou modification d'une vente */
CREATE TRIGGER trg_vente_before_update
BEFORE UPDATE ON vente
FOR EACH ROW
BEGIN
    IF OLD.statut = 'annulee' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Vente annulée : aucune modification possible';
    END IF;

    IF OLD.statut = 'validee' THEN
        IF NEW.statut = 'validee' THEN
            IF NEW.date_vente <> OLD.date_vente
               OR NEW.id_client <> OLD.id_client
               OR NEW.matricule_commercial <> OLD.matricule_commercial THEN
                SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Vente validée : date, client et vendeur ne sont plus modifiables';
            END IF;
        ELSEIF NEW.statut = 'annulee' THEN
            IF EXISTS (SELECT 1 FROM paiement p
                       JOIN facture f ON f.id_facture = p.id_facture
                       WHERE f.id_vente = OLD.id_vente) THEN
                SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Annulation impossible : la facture est déjà payée';
            END IF;
        ELSE
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Une vente validée ne peut pas revenir au statut en_cours';
        END IF;
    END IF;

    /* RG2 : contrôle final du stock avant validation */
    IF OLD.statut = 'en_cours' AND NEW.statut = 'validee' THEN
        IF NOT EXISTS (SELECT 1 FROM ligne_vente WHERE id_vente = NEW.id_vente) THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Validation impossible : la vente ne contient aucun produit';
        END IF;
        IF EXISTS (SELECT 1
                   FROM ligne_vente l
                   JOIN produit p ON p.id_produit = l.id_produit
                   WHERE l.id_vente = NEW.id_vente
                     AND l.quantite > p.stock_disponible) THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Validation impossible : stock insuffisant';
        END IF;
    END IF;
END$$

/* RG2 + RG3 : validation = stock décrémenté + UNE facture (net à payer).
   Annulation d'une vente validée = stock restitué + facture annulée + journal. */
CREATE TRIGGER trg_vente_after_update
AFTER UPDATE ON vente
FOR EACH ROW
BEGIN
    IF OLD.statut = 'en_cours' AND NEW.statut = 'validee' THEN
        UPDATE produit p
        JOIN ligne_vente l ON l.id_produit = p.id_produit
        SET p.stock_disponible = p.stock_disponible - l.quantite
        WHERE l.id_vente = NEW.id_vente;

        INSERT INTO mouvement_stock (date_mouvement, id_produit, nature, quantite, matricule, reference)
        SELECT NEW.date_vente, l.id_produit, 'sortie_vente', -l.quantite,
               NEW.matricule_commercial, CONCAT('VENTE-', NEW.id_vente)
        FROM ligne_vente l
        WHERE l.id_vente = NEW.id_vente;

        INSERT INTO facture (numero, date_facture, id_vente, montant_net)
        SELECT CONCAT('FAC-', YEAR(NEW.date_vente), '-', LPAD(NEW.id_vente, 5, '0')),
               NEW.date_vente,
               NEW.id_vente,
               SUM(l.quantite * l.prix_unitaire)
        FROM ligne_vente l
        WHERE l.id_vente = NEW.id_vente;

    ELSEIF OLD.statut = 'validee' AND NEW.statut = 'annulee' THEN
        UPDATE produit p
        JOIN ligne_vente l ON l.id_produit = p.id_produit
        SET p.stock_disponible = p.stock_disponible + l.quantite
        WHERE l.id_vente = NEW.id_vente;

        INSERT INTO mouvement_stock (date_mouvement, id_produit, nature, quantite, matricule, reference)
        SELECT NOW(), l.id_produit, 'retour_annulation', l.quantite,
               NEW.matricule_commercial, CONCAT('VENTE-', NEW.id_vente)
        FROM ligne_vente l
        WHERE l.id_vente = NEW.id_vente;

        UPDATE facture SET statut = 'annulee' WHERE id_vente = NEW.id_vente;

        INSERT INTO journal_operation (utilisateur, action, table_cible, reference, detail)
        VALUES (USER(), 'ANNULATION_VENTE', 'vente', CONCAT('VENTE-', NEW.id_vente),
                'Vente validée annulée : stock restitué, facture annulée');
    END IF;
END$$

/* ---------- LIGNES DE VENTE (RG2) ---------- */

/* Fige le prix, bloque la ligne si stock insuffisant, refuse si la vente n'est plus en cours */
CREATE TRIGGER trg_lv_before_insert
BEFORE INSERT ON ligne_vente
FOR EACH ROW
BEGIN
    DECLARE v_stock  INT;
    DECLARE v_prix   DECIMAL(12,2);
    DECLARE v_actif  BOOLEAN;
    DECLARE v_statut VARCHAR(10);

    SET v_statut = (SELECT statut FROM vente WHERE id_vente = NEW.id_vente);
    IF v_statut IS NOT NULL AND v_statut <> 'en_cours' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Vente non modifiable : elle est déjà validée ou annulée';
    END IF;

    SET v_stock = (SELECT stock_disponible FROM produit WHERE id_produit = NEW.id_produit);
    SET v_prix  = (SELECT prix_unitaire    FROM produit WHERE id_produit = NEW.id_produit);
    SET v_actif = (SELECT actif            FROM produit WHERE id_produit = NEW.id_produit);

    IF v_actif = FALSE THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Produit retiré du catalogue : vente impossible';
    END IF;

    IF NEW.quantite > v_stock THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Vente bloquée : quantité demandée supérieure au stock disponible';
    END IF;

    IF NEW.prix_unitaire IS NULL THEN
        SET NEW.prix_unitaire = v_prix;
    END IF;
END$$

CREATE TRIGGER trg_lv_before_update
BEFORE UPDATE ON ligne_vente
FOR EACH ROW
BEGIN
    DECLARE v_stock  INT;
    DECLARE v_prix   DECIMAL(12,2);
    DECLARE v_ancien VARCHAR(10);
    DECLARE v_nouv   VARCHAR(10);

    SET v_ancien = (SELECT statut FROM vente WHERE id_vente = OLD.id_vente);
    SET v_nouv   = (SELECT statut FROM vente WHERE id_vente = NEW.id_vente);
    IF v_ancien <> 'en_cours' OR v_nouv <> 'en_cours' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Vente non modifiable : elle est déjà validée ou annulée';
    END IF;

    SET v_stock = (SELECT stock_disponible FROM produit WHERE id_produit = NEW.id_produit);
    SET v_prix  = (SELECT prix_unitaire    FROM produit WHERE id_produit = NEW.id_produit);
    IF NEW.quantite > v_stock THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Vente bloquée : quantité demandée supérieure au stock disponible';
    END IF;
    IF NEW.prix_unitaire IS NULL THEN
        SET NEW.prix_unitaire = v_prix;
    END IF;
END$$

CREATE TRIGGER trg_lv_before_delete
BEFORE DELETE ON ligne_vente
FOR EACH ROW
BEGIN
    IF (SELECT statut FROM vente WHERE id_vente = OLD.id_vente) <> 'en_cours' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Vente non modifiable : elle est déjà validée ou annulée';
    END IF;
END$$

/* ---------- FACTURES (RG3) ---------- */

/* Une facture émise n'est pas modifiable : seul le passage à « annulee » est permis */
CREATE TRIGGER trg_facture_before_update
BEFORE UPDATE ON facture
FOR EACH ROW
BEGIN
    IF NOT (OLD.statut = 'emise' AND NEW.statut = 'annulee'
            AND NEW.numero       = OLD.numero
            AND NEW.date_facture = OLD.date_facture
            AND NEW.id_vente     = OLD.id_vente
            AND NEW.montant_net  = OLD.montant_net) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Facture non modifiable : seule l''annulation est autorisée (RG3)';
    END IF;
END$$

CREATE TRIGGER trg_facture_before_delete
BEFORE DELETE ON facture
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
    SET MESSAGE_TEXT = 'Une facture ne peut pas être supprimée : utiliser l''annulation de la vente';
END$$

/* ---------- PAIEMENTS (RG4) ---------- */

/* Paiement intégral, sur une facture émise, daté au plus tôt du jour de la facture ;
   le type comptant/différé est calculé */
CREATE TRIGGER trg_paiement_before_insert
BEFORE INSERT ON paiement
FOR EACH ROW
BEGIN
    DECLARE v_net    DECIMAL(14,2);
    DECLARE v_statut VARCHAR(10);
    DECLARE v_date   DATE;

    SET v_net    = (SELECT montant_net  FROM facture WHERE id_facture = NEW.id_facture);
    SET v_statut = (SELECT statut       FROM facture WHERE id_facture = NEW.id_facture);
    SET v_date   = (SELECT date_facture FROM facture WHERE id_facture = NEW.id_facture);

    IF v_statut = 'annulee' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Paiement refusé : la facture est annulée';
    END IF;
    IF NEW.montant <> v_net THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Paiement refusé : le règlement doit être intégral (RG4)';
    END IF;
    IF NEW.date_paiement < v_date THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Paiement refusé : date antérieure à la facture';
    END IF;

    SET NEW.type_paiement = IF(NEW.date_paiement = v_date, 'comptant', 'differe');
END$$

CREATE TRIGGER trg_paiement_before_update
BEFORE UPDATE ON paiement
FOR EACH ROW
BEGIN
    DECLARE v_date DATE;

    IF NEW.id_facture <> OLD.id_facture OR NEW.montant <> OLD.montant THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Paiement : facture et montant ne sont pas modifiables (RG4)';
    END IF;

    SET v_date = (SELECT date_facture FROM facture WHERE id_facture = NEW.id_facture);
    IF NEW.date_paiement < v_date THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Paiement refusé : date antérieure à la facture';
    END IF;
    SET NEW.type_paiement = IF(NEW.date_paiement = v_date, 'comptant', 'differe');
END$$

/* ---------- RÉCEPTIONS (RG5) ---------- */

/* Le produit doit figurer dans la commande et la quantité cumulée reçue ne peut
   pas dépasser la quantité commandée */
CREATE TRIGGER trg_lr_before_insert
BEFORE INSERT ON ligne_reception
FOR EACH ROW
BEGIN
    DECLARE v_cmd    INT;
    DECLARE v_statut VARCHAR(20);
    DECLARE v_cmdee  INT;
    DECLARE v_deja   INT;

    SET v_cmd    = (SELECT id_commande FROM reception WHERE id_reception = NEW.id_reception);
    SET v_statut = (SELECT statut FROM commande_fournisseur WHERE id_commande = v_cmd);

    IF v_statut IN ('annulee', 'recue') THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Réception refusée : commande annulée ou déjà entièrement reçue';
    END IF;

    SET v_cmdee = (SELECT quantite FROM ligne_commande
                   WHERE id_commande = v_cmd AND id_produit = NEW.id_produit);
    IF v_cmdee IS NULL THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Réception refusée : ce produit ne figure pas dans la commande';
    END IF;

    SET v_deja = COALESCE((SELECT SUM(lr.quantite_recue)
                           FROM ligne_reception lr
                           JOIN reception r ON r.id_reception = lr.id_reception
                           WHERE r.id_commande = v_cmd AND lr.id_produit = NEW.id_produit), 0);
    IF NEW.quantite_recue + v_deja > v_cmdee THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Réception refusée : quantité reçue supérieure à la quantité commandée';
    END IF;
END$$

/* RG5 : la validation de la réception incrémente le stock, trace le mouvement
   et met à jour le statut de la commande (partielle ou totale) */
CREATE TRIGGER trg_lr_after_insert
AFTER INSERT ON ligne_reception
FOR EACH ROW
BEGIN
    DECLARE v_cmd INT;

    SET v_cmd = (SELECT id_commande FROM reception WHERE id_reception = NEW.id_reception);

    UPDATE produit
    SET stock_disponible = stock_disponible + NEW.quantite_recue
    WHERE id_produit = NEW.id_produit;

    INSERT INTO mouvement_stock (date_mouvement, id_produit, nature, quantite, matricule, reference)
    SELECT r.date_reception, NEW.id_produit, 'entree_reception', NEW.quantite_recue,
           r.matricule_magasin, CONCAT('RECEPTION-', r.id_reception)
    FROM reception r
    WHERE r.id_reception = NEW.id_reception;

    IF EXISTS (SELECT 1
               FROM ligne_commande lc
               WHERE lc.id_commande = v_cmd
                 AND lc.quantite > COALESCE((SELECT SUM(lr.quantite_recue)
                                             FROM ligne_reception lr
                                             JOIN reception r ON r.id_reception = lr.id_reception
                                             WHERE r.id_commande = lc.id_commande
                                               AND lr.id_produit = lc.id_produit), 0)) THEN
        UPDATE commande_fournisseur SET statut = 'partiellement_recue' WHERE id_commande = v_cmd;
    ELSE
        UPDATE commande_fournisseur SET statut = 'recue' WHERE id_commande = v_cmd;
    END IF;
END$$

/* ---------- AJUSTEMENT DE STOCK (inventaire) ---------- */

/* Seul moyen de corriger le stock à la main : motif obligatoire, mouvement et
   journal tracés. Le rôle Magasin n'a pas le droit de modifier directement
   stock_disponible. */
CREATE PROCEDURE sp_ajuster_stock(
    IN p_id_produit        INT,
    IN p_nouvelle_quantite INT,
    IN p_matricule         VARCHAR(10),
    IN p_motif             VARCHAR(150))
BEGIN
    DECLARE v_ancien INT;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF p_motif IS NULL OR TRIM(p_motif) = '' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Ajustement refusé : motif obligatoire';
    END IF;
    IF p_nouvelle_quantite IS NULL OR p_nouvelle_quantite < 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Ajustement refusé : quantité invalide';
    END IF;

    SET v_ancien = (SELECT stock_disponible FROM produit WHERE id_produit = p_id_produit);
    IF v_ancien IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Ajustement refusé : produit inconnu';
    END IF;

    START TRANSACTION;
        UPDATE produit SET stock_disponible = p_nouvelle_quantite WHERE id_produit = p_id_produit;

        IF p_nouvelle_quantite <> v_ancien THEN
            INSERT INTO mouvement_stock (date_mouvement, id_produit, nature, quantite, matricule, reference, motif)
            VALUES (NOW(), p_id_produit, 'ajustement', p_nouvelle_quantite - v_ancien,
                    p_matricule, CONCAT('INVENTAIRE-', p_id_produit), p_motif);
        END IF;

        INSERT INTO journal_operation (utilisateur, action, table_cible, reference, detail)
        VALUES (USER(), 'AJUSTEMENT_STOCK', 'produit', CONCAT('PRODUIT-', p_id_produit),
                CONCAT('ancien=', v_ancien, ' nouveau=', p_nouvelle_quantite, ' motif=', p_motif));
    COMMIT;
END$$

DELIMITER ;

/* ==========================================================================
   4. VUES
   ========================================================================== */

/* Statut de règlement de chaque facture (RG4) */
CREATE VIEW v_facture_statut AS
SELECT f.id_facture, f.numero, f.date_facture, f.id_vente, f.montant_net,
       CASE WHEN f.statut = 'annulee'   THEN 'Annulée'
            WHEN p.id_paiement IS NULL  THEN 'Impayée'
            ELSE 'Payée' END AS statut_paiement,
       p.date_paiement
FROM facture f
LEFT JOIN paiement p ON p.id_facture = f.id_facture;

/* Produits du catalogue ayant atteint le seuil critique (RG5) */
CREATE VIEW v_produits_seuil_critique AS
SELECT id_produit, designation, stock_disponible, seuil_critique
FROM produit
WHERE actif = TRUE AND stock_disponible <= seuil_critique;

/* Produits au seuil critique sans commande en cours : à commander par le service Achats */
CREATE VIEW v_produits_a_commander AS
SELECT s.id_produit, s.designation, s.stock_disponible, s.seuil_critique
FROM v_produits_seuil_critique s
WHERE NOT EXISTS (SELECT 1
                  FROM ligne_commande lc
                  JOIN commande_fournisseur c ON c.id_commande = lc.id_commande
                  WHERE lc.id_produit = s.id_produit
                    AND c.statut IN ('emise', 'partiellement_recue'));

/* ==========================================================================
   5. JEU DE DONNÉES DE TEST
   ========================================================================== */

/* 5.1 Employés */
INSERT INTO employe (matricule, nom, prenoms, adresse, telephone, fonction, service, date_embauche) VALUES
('EMP001','AGBODJAN','Hervé Casimir','Cotonou, Haie Vive','+22997000001','Directeur Général','Direction Générale','2018-03-01'),
('EMP002','HOUNGBO','Estelle Marie','Cotonou, Akpakpa','+22997000002','Responsable Commercial','Commercial','2019-06-15'),
('EMP003','DOSSOU','Mathias','Abomey-Calavi, Godomey','+22997000003','Agent Commercial','Commercial','2021-02-01'),
('EMP004','ADJOVI','Prisca','Cotonou, Fidjrossè','+22997000004','Responsable Achats','Achats','2019-09-10'),
('EMP005','TOKPO','Gilbert','Cotonou, Vedoko','+22997000005','Magasinier','Magasin','2020-01-20'),
('EMP006','AKPOVI','Rachelle','Porto-Novo, Ouando','+22997000006','Comptable','Comptabilité','2020-05-04'),
('EMP007','SOGLO','Brice','Cotonou, Cadjehoun','+22997000007','Responsable RH','Ressources Humaines','2018-11-12');

/* 5.2 Comptes : empreinte = SHA-256(sel + mot de passe), un sel aléatoire par compte */
SET @s1 = MD5(RAND()); SET @s2 = MD5(RAND()); SET @s3 = MD5(RAND()); SET @s4 = MD5(RAND());
SET @s5 = MD5(RAND()); SET @s6 = MD5(RAND()); SET @s7 = MD5(RAND());

INSERT INTO compte (matricule, identifiant, sel, mot_de_passe, profil) VALUES
('EMP001','dg.agbodjan', @s1, SHA2(CONCAT(@s1,'Dg@2026!'),256),  'direction'),
('EMP002','e.houngbo',   @s2, SHA2(CONCAT(@s2,'Com@2026!'),256), 'commercial'),
('EMP003','m.dossou',    @s3, SHA2(CONCAT(@s3,'Com@2026!'),256), 'commercial'),
('EMP004','p.adjovi',    @s4, SHA2(CONCAT(@s4,'Ach@2026!'),256), 'achats'),
('EMP005','g.tokpo',     @s5, SHA2(CONCAT(@s5,'Mag@2026!'),256), 'magasin'),
('EMP006','r.akpovi',    @s6, SHA2(CONCAT(@s6,'Cpt@2026!'),256), 'comptabilite'),
('EMP007','b.soglo',     @s7, SHA2(CONCAT(@s7,'Rh@2026!'),256),  'rh');

/* 5.3 Clients */
INSERT INTO client (code_client, nom, prenoms, type_client, adresse, telephone, email, date_creation) VALUES
('CLI001','Cabinet LAWSON & Associés', NULL,'entreprise','Cotonou, Ganhi','+22961100001','contact@lawson-assoc.bj','2026-01-10'),
('CLI002','École Sainte Rita', NULL,'entreprise','Cotonou, Zogbo','+22961100002','direction@saintrita.bj','2026-01-22'),
('CLI003','Pharmacie du Carrefour', NULL,'entreprise','Abomey-Calavi','+22961100003','pharma.carrefour@mail.bj','2026-02-05'),
('CLI004','KPADONOU','Armand','particulier','Porto-Novo','+22961100004','armand.kpadonou@mail.bj','2026-03-14'),
('CLI005','ONG Espoir Jeunesse', NULL,'entreprise','Parakou','+22961100005','info@espoirjeunesse.org','2026-04-02'),
('CLI006','GBEDO','Carine','particulier','Cotonou, Agla','+22961100006','carine.gbedo@mail.bj','2026-05-19'),
('CLI007','Cyber Café Le Savoir', NULL,'entreprise','Abomey','+22961100007','cybersavoir@mail.bj','2026-06-30'),
('CLI008','ZINSOU','Patrick','particulier','Ouidah','+22961100008','patrick.zinsou@mail.bj','2026-08-08');

/* 5.4 Catégories et produits
   Les stocks initiaux sont choisis pour que les produits commandés (commandes
   ci-dessous) soient réellement au seuil critique au moment de la
   commande (RG5). */
INSERT INTO categorie (id_categorie, libelle) VALUES
(1,'Ordinateurs'),(2,'Imprimantes'),(3,'Accessoires'),(4,'Écrans'),(5,'Bureautique'),
(6,'Consommables'),(7,'Stockage'),(8,'Scanners'),(9,'Énergie');

INSERT INTO produit (reference, designation, id_categorie, description, prix_unitaire, stock_disponible, seuil_critique) VALUES
('PRD-001','Ordinateur portable HP 15',        1,'15,6 pouces, 8 Go RAM, SSD 256 Go',450000,  5,  3),
('PRD-002','Ordinateur portable Dell Latitude',1,'14 pouces, 16 Go RAM, SSD 512 Go',520000,  8,  3),
('PRD-003','Imprimante HP LaserJet Pro',       2,'Laser monochrome, réseau',        180000,  3,  2),
('PRD-004','Souris sans fil Logitech',         3,'Sans fil 2,4 GHz',                  8000, 60, 15),
('PRD-005','Clavier USB AZERTY',               3,'Filaire, disposition AZERTY',      12000, 40, 10),
('PRD-006','Écran 24 pouces Samsung',          4,'Full HD, HDMI',                    95000, 15,  4),
('PRD-007','Ramette papier A4 (500 feuilles)', 5,'80 g/m²',                           3500, 78, 50),
('PRD-008','Cartouche d''encre HP 305',        6,'Noire, compatible DeskJet',        25000, 17, 10),
('PRD-009','Disque dur externe 1 To',          7,'USB 3.0',                          40000, 20,  5),
('PRD-010','Scanner Epson Perfection',         8,'A4 à plat, USB',                  110000,  7,  2),
('PRD-011','Onduleur APC 650VA',               9,'Protection bureautique',            60000, 12,  4);

/* 5.5 Fournisseurs */
INSERT INTO fournisseur (raison_sociale, adresse, telephone, email, personne_contact) VALUES
('TECHNO IMPORT Bénin',   'Cotonou, Zone Industrielle','+22921300001','ventes@technoimport.bj','Séverin AHOUANDJINOU'),
('GLOBAL IT Distribution','Lomé, Togo',               '+22822500002','commercial@globalit.tg','Kodjo AMEGAN'),
('PAPETERIE MODERNE',     'Cotonou, Dantokpa',        '+22921300003','contact@papeteriemoderne.bj','Josiane GANDONOU'),
('ELEC POWER SARL',       'Abomey-Calavi',            '+22921300004','info@elecpower.bj','Romuald TCHIBOZO');

/* 5.6 Produit - Fournisseur (prix d'achat et délai de livraison en jours) */
INSERT INTO fournir (id_produit, id_fournisseur, prix_achat, delai_livraison_jours) VALUES
(1,1,400000,7),(1,2,410000,12),
(2,1,470000,7),(2,2,480000,12),
(3,1,150000,7),
(4,1,6000,5),(4,2,6200,10),
(5,1,9000,5),
(6,2,80000,12),
(7,3,2500,3),
(8,3,20000,3),(8,1,21000,7),
(9,1,32000,7),(9,2,33000,12),
(10,2,90000,12),
(11,4,48000,10);

/* 5.7 Ventes : insérées « en_cours », lignes ajoutées, puis validées (déclenche stock + facture) */
INSERT INTO vente (id_vente, date_vente, id_client, matricule_commercial) VALUES
(1 ,'2026-10-02',1,'EMP002'),
(2 ,'2026-10-03',2,'EMP003'),
(3 ,'2026-10-05',1,'EMP002'),
(4 ,'2026-10-07',3,'EMP002'),
(5 ,'2026-10-10',4,'EMP003'),
(6 ,'2026-10-14',1,'EMP003'),
(7 ,'2026-10-18',5,'EMP002'),
(8 ,'2026-10-21',2,'EMP002'),
(9 ,'2026-11-02',6,'EMP003'),
(10,'2026-11-05',3,'EMP003'),
(11,'2026-11-10',2,'EMP002'),
(12,'2026-11-15',1,'EMP002'),
(13,'2026-11-20',7,'EMP003'),
(14,'2026-11-28',3,'EMP002'),
(15,'2026-11-30',8,'EMP003');

INSERT INTO ligne_vente (id_vente, id_produit, quantite) VALUES
(1 ,1,2),(1 ,4,2),
(2 ,3,1),(2 ,8,4),
(3 ,6,3),
(4 ,7,20),(4 ,8,2),
(5 ,2,1),(5 ,5,2),
(6 ,4,5),(6 ,5,5),
(7 ,9,3),
(8 ,4,10),(8 ,7,10),
(9 ,1,1),
(10,6,2),(10,9,2),
(11,5,3),
(12,8,3),
(13,4,6),
(14,7,30),
(15,5,1);

/* Validation des ventes 1 à 14 (décrémentation du stock + génération des factures) */
UPDATE vente SET statut = 'validee' WHERE id_vente BETWEEN 1 AND 14;

/* La vente 15 est validée puis annulée (facture impayée) : démontre la restitution
   du stock et l'annulation de la facture. Elle n'apparaît dans aucune requête
   d'exploitation. */
UPDATE vente SET statut = 'validee' WHERE id_vente = 15;
UPDATE vente SET statut = 'annulee' WHERE id_vente = 15;

/* 5.8 Paiements (ventes 6, 8, 12, 13 et 14 restent impayées ; le type comptant/différé
       est calculé par le trigger) */
INSERT INTO paiement (id_facture, date_paiement, montant, mode_paiement, matricule_comptable)
SELECT f.id_facture, DATE_ADD(f.date_facture, INTERVAL d.delai DAY), f.montant_net, d.mode, 'EMP006'
FROM facture f
JOIN (
    SELECT 1 AS id_vente, 0 AS delai, 'Virement'      AS mode UNION ALL
    SELECT 2 , 1 , 'Espèces'       UNION ALL
    SELECT 3 , 3 , 'Chèque'        UNION ALL
    SELECT 4 , 0 , 'Espèces'       UNION ALL
    SELECT 5 , 5 , 'Mobile Money'  UNION ALL
    SELECT 7 , 2 , 'Virement'      UNION ALL
    SELECT 9 , 0 , 'Mobile Money'  UNION ALL
    SELECT 10, 4 , 'Chèque'        UNION ALL
    SELECT 11, 1 , 'Espèces'
) d ON d.id_vente = f.id_vente;

/* 5.9 Approvisionnement (RG5)
   - commande 1 (3 nov.) : ordinateur HP 15 et imprimante, au seuil critique depuis la vente 1 ;
     reçue en totalité le 12 nov.
   - commande 2 (25 nov.) : ramettes A4, au seuil critique ; reçue partiellement (60 sur 100)
   - la cartouche HP 305 est au seuil critique sans commande en cours : elle apparaît
     dans v_produits_a_commander */
INSERT INTO commande_fournisseur (id_commande, date_commande, id_fournisseur, matricule_achats) VALUES
(1,'2026-11-03',1,'EMP004'),
(2,'2026-11-25',3,'EMP004');

INSERT INTO ligne_commande (id_commande, id_produit, quantite, prix_achat) VALUES
(1,1,5,400000),
(1,3,4,150000),
(2,7,100,2500);

INSERT INTO reception (id_reception, id_commande, date_reception, matricule_magasin, observations) VALUES
(1,1,'2026-11-12','EMP005','Livraison conforme'),
(2,2,'2026-12-01','EMP005','Livraison partielle, solde attendu');

INSERT INTO ligne_reception (id_reception, id_produit, quantite_recue) VALUES
(1,1,5),(1,3,4),
(2,7,60);

/* 5.10 Inventaire : un scanner défectueux retiré du stock (ajustement tracé) */
CALL sp_ajuster_stock(10, 6, 'EMP005', 'Inventaire : un scanner défectueux retiré du stock');

/* ==========================================================================
   6. REQUÊTES SQL D'EXPLOITATION
   ========================================================================== */

/* 6.1 Les 5 produits les plus vendus (en quantité).
       Les ex æquo sont départagés par le montant vendu, puis par la désignation. */
SELECT p.id_produit, p.designation,
       SUM(l.quantite)                    AS quantite_vendue,
       SUM(l.quantite * l.prix_unitaire)  AS montant_vendu
FROM ligne_vente l
JOIN vente v   ON v.id_vente = l.id_vente AND v.statut = 'validee'
JOIN produit p ON p.id_produit = l.id_produit
GROUP BY p.id_produit, p.designation
ORDER BY quantite_vendue DESC, montant_vendu DESC, p.designation
LIMIT 5;

/* 6.2 Clients ayant effectué moins de 3 achats (y compris ceux sans achat) */
SELECT c.id_client, c.code_client, c.nom, c.prenoms, COUNT(v.id_vente) AS nombre_achats
FROM client c
LEFT JOIN vente v ON v.id_client = c.id_client AND v.statut = 'validee'
GROUP BY c.id_client, c.code_client, c.nom, c.prenoms
HAVING COUNT(v.id_vente) < 3
ORDER BY nombre_achats, c.nom;

/* 6.3 Volume total des ventes par commercial (toutes factures confondues) */
SELECT e.matricule, e.nom, e.prenoms,
       COUNT(f.id_facture)              AS nombre_factures,
       COALESCE(SUM(f.montant_net), 0)  AS volume_total_ventes
FROM employe e
LEFT JOIN vente v   ON v.matricule_commercial = e.matricule AND v.statut = 'validee'
LEFT JOIN facture f ON f.id_vente = v.id_vente
WHERE e.service = 'Commercial'
GROUP BY e.matricule, e.nom, e.prenoms
ORDER BY volume_total_ventes DESC;

/* 6.4 Liste complète des fournisseurs */
SELECT id_fournisseur, raison_sociale, adresse, telephone, email, personne_contact
FROM fournisseur
ORDER BY raison_sociale;

/* 6.5 Produits du catalogue jamais vendus (aucune vente validée) */
SELECT p.id_produit, p.reference, p.designation, c.libelle AS categorie,
       p.prix_unitaire, p.stock_disponible
FROM produit p
JOIN categorie c ON c.id_categorie = p.id_categorie
WHERE NOT EXISTS (SELECT 1
                  FROM ligne_vente l
                  JOIN vente v ON v.id_vente = l.id_vente AND v.statut = 'validee'
                  WHERE l.id_produit = p.id_produit);

/* 6.6 Factures impayées (en attente de règlement) : factures émises sans paiement */
SELECT f.id_facture, f.numero, f.date_facture, c.nom AS client, f.montant_net
FROM facture f
JOIN vente v  ON v.id_vente = f.id_vente
JOIN client c ON c.id_client = v.id_client
LEFT JOIN paiement p ON p.id_facture = f.id_facture
WHERE f.statut = 'emise' AND p.id_paiement IS NULL
ORDER BY f.date_facture;

/* 6.7 Montant total des paiements encaissés */
SELECT COALESCE(SUM(montant), 0) AS total_encaisse
FROM paiement;

/* 6.8 Ventes réalisées entre deux dates données (modifier @date_debut et @date_fin) */
SET @date_debut = '2026-10-01';
SET @date_fin   = '2026-10-31';

SELECT v.id_vente, v.date_vente, c.nom AS client,
       CONCAT(e.nom, ' ', e.prenoms) AS commercial,
       f.numero AS facture, f.montant_net
FROM vente v
JOIN client c  ON c.id_client = v.id_client
JOIN employe e ON e.matricule = v.matricule_commercial
JOIN facture f ON f.id_vente  = v.id_vente
WHERE v.statut = 'validee'
  AND v.date_vente BETWEEN @date_debut AND @date_fin
ORDER BY v.date_vente;

/* 6.9 Meilleur client selon le montant total de ses achats */
SELECT c.id_client, c.nom, c.prenoms, SUM(f.montant_net) AS total_achats
FROM client c
JOIN vente v   ON v.id_client = c.id_client AND v.statut = 'validee'
JOIN facture f ON f.id_vente  = v.id_vente
GROUP BY c.id_client, c.nom, c.prenoms
ORDER BY total_achats DESC
LIMIT 1;

/* 6.10 Chiffre d'affaires réellement encaissé par commercial (factures payées uniquement) */
SELECT e.matricule, e.nom, e.prenoms,
       COALESCE(SUM(p.montant), 0) AS ca_encaisse
FROM employe e
LEFT JOIN vente v     ON v.matricule_commercial = e.matricule AND v.statut = 'validee'
LEFT JOIN facture f   ON f.id_vente = v.id_vente
LEFT JOIN paiement p  ON p.id_facture = f.id_facture
WHERE e.service = 'Commercial'
GROUP BY e.matricule, e.nom, e.prenoms
ORDER BY ca_encaisse DESC;
