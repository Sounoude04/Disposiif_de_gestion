/* ==========================================================================
   PROJET : Mise en place d'un dispositif de gestion d'une entreprise
   ENTREPRISE : AFRICA BUSINESS SARL (matériel informatique et bureautique)
   SGBD : MySQL 8.0+
   Contenu :
     1. Création de la base
     2. Création des tables et contraintes d'intégrité
     3. Triggers (règles de gestion RG2, RG3, RG4, RG5)
     4. Vues utiles (factures impayées, produits sous seuil critique)
     5. Jeu de données de test
     6. Requêtes SQL d'exploitation
     7. Administration (rôles et utilisateurs)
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
    matricule   VARCHAR(10)  NOT NULL,
    nom         VARCHAR(50)  NOT NULL,
    prenoms     VARCHAR(100) NOT NULL,
    adresse     VARCHAR(150) NOT NULL,
    telephone   VARCHAR(20)  NOT NULL,
    fonction    VARCHAR(50)  NOT NULL,
    service     ENUM('Direction Générale','Commercial','Achats','Magasin',
                     'Comptabilité','Ressources Humaines') NOT NULL,
    CONSTRAINT pk_employe PRIMARY KEY (matricule),
    CONSTRAINT uq_employe_tel UNIQUE (telephone)
) ENGINE=InnoDB;

/* 2.2 Comptes d'accès (RG1 : identifiant + mot de passe, module d'authentification) */
CREATE TABLE compte (
    id_compte       INT          NOT NULL AUTO_INCREMENT,
    matricule       VARCHAR(10)  NOT NULL,
    identifiant     VARCHAR(50)  NOT NULL,
    mot_de_passe    CHAR(64)     NOT NULL COMMENT 'Empreinte SHA-256',
    actif           BOOLEAN      NOT NULL DEFAULT TRUE,
    date_creation   DATE         NOT NULL DEFAULT (CURRENT_DATE),
    CONSTRAINT pk_compte PRIMARY KEY (id_compte),
    CONSTRAINT uq_compte_identifiant UNIQUE (identifiant),
    CONSTRAINT uq_compte_employe UNIQUE (matricule),
    CONSTRAINT fk_compte_employe FOREIGN KEY (matricule)
        REFERENCES employe (matricule) ON UPDATE CASCADE ON DELETE CASCADE
) ENGINE=InnoDB;

/* 2.3 Clients */
CREATE TABLE client (
    id_client   INT          NOT NULL AUTO_INCREMENT,
    nom         VARCHAR(80)  NOT NULL,
    prenoms     VARCHAR(100) NULL,
    adresse     VARCHAR(150) NULL,
    telephone   VARCHAR(20)  NOT NULL,
    email       VARCHAR(100) NULL,
    CONSTRAINT pk_client PRIMARY KEY (id_client),
    CONSTRAINT uq_client_tel UNIQUE (telephone)
) ENGINE=InnoDB;

/* 2.4 Produits (catalogue + stock) */
CREATE TABLE produit (
    id_produit      INT           NOT NULL AUTO_INCREMENT,
    designation     VARCHAR(100)  NOT NULL,
    categorie       VARCHAR(50)   NOT NULL,
    prix_unitaire   DECIMAL(12,2) NOT NULL,
    stock_disponible INT          NOT NULL DEFAULT 0,
    seuil_critique  INT           NOT NULL DEFAULT 5,
    CONSTRAINT pk_produit PRIMARY KEY (id_produit),
    CONSTRAINT uq_produit_designation UNIQUE (designation),
    CONSTRAINT ck_produit_prix CHECK (prix_unitaire > 0),
    CONSTRAINT ck_produit_stock CHECK (stock_disponible >= 0),
    CONSTRAINT ck_produit_seuil CHECK (seuil_critique >= 0)
) ENGINE=InnoDB;

/* 2.5 Fournisseurs */
CREATE TABLE fournisseur (
    id_fournisseur  INT          NOT NULL AUTO_INCREMENT,
    raison_sociale  VARCHAR(100) NOT NULL,
    adresse         VARCHAR(150) NULL,
    telephone       VARCHAR(20)  NOT NULL,
    email           VARCHAR(100) NULL,
    CONSTRAINT pk_fournisseur PRIMARY KEY (id_fournisseur),
    CONSTRAINT uq_fournisseur_rs UNIQUE (raison_sociale)
) ENGINE=InnoDB;

/* 2.6 Association Produit - Fournisseur (RG5 : un produit peut avoir plusieurs fournisseurs) */
CREATE TABLE fournir (
    id_produit      INT           NOT NULL,
    id_fournisseur  INT           NOT NULL,
    prix_achat      DECIMAL(12,2) NOT NULL,
    CONSTRAINT pk_fournir PRIMARY KEY (id_produit, id_fournisseur),
    CONSTRAINT fk_fournir_produit FOREIGN KEY (id_produit)
        REFERENCES produit (id_produit) ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_fournir_fournisseur FOREIGN KEY (id_fournisseur)
        REFERENCES fournisseur (id_fournisseur) ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT ck_fournir_prix CHECK (prix_achat > 0)
) ENGINE=InnoDB;

/* 2.7 Ventes (RG2) */
CREATE TABLE vente (
    id_vente        INT         NOT NULL AUTO_INCREMENT,
    date_vente      DATE        NOT NULL,
    id_client       INT         NOT NULL,
    matricule_commercial VARCHAR(10) NOT NULL,
    statut          ENUM('en_cours','validee','annulee') NOT NULL DEFAULT 'en_cours',
    CONSTRAINT pk_vente PRIMARY KEY (id_vente),
    CONSTRAINT fk_vente_client FOREIGN KEY (id_client)
        REFERENCES client (id_client) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_vente_commercial FOREIGN KEY (matricule_commercial)
        REFERENCES employe (matricule) ON UPDATE CASCADE ON DELETE RESTRICT
) ENGINE=InnoDB;

/* 2.8 Lignes de vente (un client peut acheter plusieurs produits par vente) */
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

/* 2.9 Factures (RG3 : une vente validée = une et une seule facture, sans TVA) */
CREATE TABLE facture (
    id_facture      INT           NOT NULL AUTO_INCREMENT,
    numero          VARCHAR(20)   NOT NULL,
    date_facture    DATE          NOT NULL,
    id_vente        INT           NOT NULL,
    montant_net     DECIMAL(14,2) NOT NULL COMMENT 'Net à payer, sans TVA',
    CONSTRAINT pk_facture PRIMARY KEY (id_facture),
    CONSTRAINT uq_facture_numero UNIQUE (numero),
    CONSTRAINT uq_facture_vente UNIQUE (id_vente),
    CONSTRAINT fk_facture_vente FOREIGN KEY (id_vente)
        REFERENCES vente (id_vente) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT ck_facture_montant CHECK (montant_net >= 0)
) ENGINE=InnoDB;

/* 2.10 Paiements (RG4 : un paiement intégral pour une seule facture) */
CREATE TABLE paiement (
    id_paiement     INT           NOT NULL AUTO_INCREMENT,
    id_facture      INT           NOT NULL,
    date_paiement   DATE          NOT NULL,
    montant         DECIMAL(14,2) NOT NULL,
    mode_paiement   ENUM('Espèces','Virement','Chèque','Mobile Money') NOT NULL,
    matricule_comptable VARCHAR(10) NOT NULL,
    CONSTRAINT pk_paiement PRIMARY KEY (id_paiement),
    CONSTRAINT uq_paiement_facture UNIQUE (id_facture),
    CONSTRAINT fk_paiement_facture FOREIGN KEY (id_facture)
        REFERENCES facture (id_facture) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_paiement_comptable FOREIGN KEY (matricule_comptable)
        REFERENCES employe (matricule) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT ck_paiement_montant CHECK (montant > 0)
) ENGINE=InnoDB;

/* 2.11 Commandes fournisseurs (RG5) */
CREATE TABLE commande_fournisseur (
    id_commande     INT          NOT NULL AUTO_INCREMENT,
    date_commande   DATE         NOT NULL,
    id_fournisseur  INT          NOT NULL,
    matricule_achats VARCHAR(10) NOT NULL,
    statut          ENUM('emise','recue','annulee') NOT NULL DEFAULT 'emise',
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

/* 2.12 Réceptions (validation de l'entrée en stock par le Magasin) */
CREATE TABLE reception (
    id_reception    INT          NOT NULL AUTO_INCREMENT,
    id_commande     INT          NOT NULL,
    date_reception  DATE         NOT NULL,
    matricule_magasin VARCHAR(10) NOT NULL,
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

/* Index complémentaires pour les requêtes d'exploitation */
CREATE INDEX idx_vente_date    ON vente (date_vente);
CREATE INDEX idx_vente_client  ON vente (id_client);
CREATE INDEX idx_facture_date  ON facture (date_facture);

/* ==========================================================================
   3. TRIGGERS (règles de gestion)
   ========================================================================== */
DELIMITER $$

/* RG2 : fige le prix et bloque la ligne si la quantité dépasse le stock */
CREATE TRIGGER trg_lv_before_insert
BEFORE INSERT ON ligne_vente
FOR EACH ROW
BEGIN
    DECLARE v_stock INT;
    DECLARE v_prix  DECIMAL(12,2);

    SELECT stock_disponible, prix_unitaire INTO v_stock, v_prix
    FROM produit WHERE id_produit = NEW.id_produit;

    IF NEW.quantite > v_stock THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Vente bloquée : quantité demandée supérieure au stock disponible';
    END IF;

    IF NEW.prix_unitaire IS NULL THEN
        SET NEW.prix_unitaire = v_prix;
    END IF;
END$$

/* RG2 : contrôle final du stock avant validation d'une vente */
CREATE TRIGGER trg_vente_before_update
BEFORE UPDATE ON vente
FOR EACH ROW
BEGIN
    IF OLD.statut <> 'validee' AND NEW.statut = 'validee' THEN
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

/* RG2 + RG3 : la validation décrémente le stock et génère UNE facture (net à payer) */
CREATE TRIGGER trg_vente_after_update
AFTER UPDATE ON vente
FOR EACH ROW
BEGIN
    IF OLD.statut <> 'validee' AND NEW.statut = 'validee' THEN
        UPDATE produit p
        JOIN ligne_vente l ON l.id_produit = p.id_produit
        SET p.stock_disponible = p.stock_disponible - l.quantite
        WHERE l.id_vente = NEW.id_vente;

        INSERT INTO facture (numero, date_facture, id_vente, montant_net)
        SELECT CONCAT('FAC-', YEAR(NEW.date_vente), '-', LPAD(NEW.id_vente, 5, '0')),
               NEW.date_vente,
               NEW.id_vente,
               SUM(l.quantite * l.prix_unitaire)
        FROM ligne_vente l
        WHERE l.id_vente = NEW.id_vente;
    END IF;
END$$

/* RG4 : le paiement doit être intégral (montant = net à payer) */
CREATE TRIGGER trg_paiement_before_insert
BEFORE INSERT ON paiement
FOR EACH ROW
BEGIN
    DECLARE v_net DECIMAL(14,2);
    SELECT montant_net INTO v_net FROM facture WHERE id_facture = NEW.id_facture;
    IF NEW.montant <> v_net THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Paiement refusé : le règlement doit être intégral (RG4)';
    END IF;
END$$

/* RG5 : la validation de la réception incrémente le stock et clôture la commande */
CREATE TRIGGER trg_lr_after_insert
AFTER INSERT ON ligne_reception
FOR EACH ROW
BEGIN
    UPDATE produit
    SET stock_disponible = stock_disponible + NEW.quantite_recue
    WHERE id_produit = NEW.id_produit;

    UPDATE commande_fournisseur c
    JOIN reception r ON r.id_commande = c.id_commande
    SET c.statut = 'recue'
    WHERE r.id_reception = NEW.id_reception;
END$$

DELIMITER ;

/* ==========================================================================
   4. VUES
   ========================================================================== */

/* Statut de règlement de chaque facture (RG4) */
CREATE VIEW v_facture_statut AS
SELECT f.id_facture, f.numero, f.date_facture, f.id_vente, f.montant_net,
       CASE WHEN p.id_paiement IS NULL THEN 'Impayée' ELSE 'Payée' END AS statut_paiement,
       p.date_paiement
FROM facture f
LEFT JOIN paiement p ON p.id_facture = f.id_facture;

/* Produits ayant atteint le seuil critique (déclenche une commande, RG5) */
CREATE VIEW v_produits_seuil_critique AS
SELECT id_produit, designation, stock_disponible, seuil_critique
FROM produit
WHERE stock_disponible <= seuil_critique;

/* ==========================================================================
   5. JEU DE DONNÉES DE TEST
   ========================================================================== */

/* 5.1 Employés */
INSERT INTO employe (matricule, nom, prenoms, adresse, telephone, fonction, service) VALUES
('EMP001','AGBODJAN','Hervé Casimir','Cotonou, Haie Vive','+22997000001','Directeur Général','Direction Générale'),
('EMP002','HOUNGBO','Estelle Marie','Cotonou, Akpakpa','+22997000002','Responsable Commercial','Commercial'),
('EMP003','DOSSOU','Mathias','Abomey-Calavi, Godomey','+22997000003','Agent Commercial','Commercial'),
('EMP004','ADJOVI','Prisca','Cotonou, Fidjrossè','+22997000004','Responsable Achats','Achats'),
('EMP005','TOKPO','Gilbert','Cotonou, Vedoko','+22997000005','Magasinier','Magasin'),
('EMP006','AKPOVI','Rachelle','Porto-Novo, Ouando','+22997000006','Comptable','Comptabilité'),
('EMP007','SOGLO','Brice','Cotonou, Cadjehoun','+22997000007','Responsable RH','Ressources Humaines');

/* 5.2 Comptes (mots de passe hachés en SHA-256) */
INSERT INTO compte (matricule, identifiant, mot_de_passe) VALUES
('EMP001','dg.agbodjan',    SHA2('Dg@2026!',256)),
('EMP002','e.houngbo',      SHA2('Com@2026!',256)),
('EMP003','m.dossou',       SHA2('Com@2026!',256)),
('EMP004','p.adjovi',       SHA2('Ach@2026!',256)),
('EMP005','g.tokpo',        SHA2('Mag@2026!',256)),
('EMP006','r.akpovi',       SHA2('Cpt@2026!',256)),
('EMP007','b.soglo',        SHA2('Rh@2026!',256));

/* 5.3 Clients */
INSERT INTO client (nom, prenoms, adresse, telephone, email) VALUES
('Cabinet LAWSON & Associés', NULL,'Cotonou, Ganhi','+22961100001','contact@lawson-assoc.bj'),
('École Sainte Rita', NULL,'Cotonou, Zogbo','+22961100002','direction@saintrita.bj'),
('Pharmacie du Carrefour', NULL,'Abomey-Calavi','+22961100003','pharma.carrefour@mail.bj'),
('KPADONOU','Armand','Porto-Novo','+22961100004','armand.kpadonou@mail.bj'),
('ONG Espoir Jeunesse', NULL,'Parakou','+22961100005','info@espoirjeunesse.org'),
('GBEDO','Carine','Cotonou, Agla','+22961100006','carine.gbedo@mail.bj'),
('Cyber Café Le Savoir', NULL,'Abomey','+22961100007','cybersavoir@mail.bj'),
('ZINSOU','Patrick','Ouidah','+22961100008','patrick.zinsou@mail.bj');

/* 5.4 Produits */
INSERT INTO produit (designation, categorie, prix_unitaire, stock_disponible, seuil_critique) VALUES
('Ordinateur portable HP 15',        'Ordinateurs',  450000, 10,  3),
('Ordinateur portable Dell Latitude','Ordinateurs',  520000,  8,  3),
('Imprimante HP LaserJet Pro',       'Imprimantes',  180000,  6,  2),
('Souris sans fil Logitech',         'Accessoires',    8000, 60, 15),
('Clavier USB AZERTY',               'Accessoires',   12000, 40, 10),
('Écran 24 pouces Samsung',          'Écrans',        95000, 15,  4),
('Ramette papier A4 (500 feuilles)', 'Bureautique',    3500,200, 50),
('Cartouche d''encre HP 305',        'Consommables',  25000, 30, 10),
('Disque dur externe 1 To',          'Stockage',      40000, 20,  5),
('Scanner Epson Perfection',         'Scanners',     110000,  7,  2),
('Onduleur APC 650VA',               'Énergie',       60000, 12,  4);

/* 5.5 Fournisseurs */
INSERT INTO fournisseur (raison_sociale, adresse, telephone, email) VALUES
('TECHNO IMPORT Bénin',   'Cotonou, Zone Industrielle','+22921300001','ventes@technoimport.bj'),
('GLOBAL IT Distribution','Lomé, Togo',               '+22822500002','commercial@globalit.tg'),
('PAPETERIE MODERNE',     'Cotonou, Dantokpa',        '+22921300003','contact@papeteriemoderne.bj'),
('ELEC POWER SARL',       'Abomey-Calavi',            '+22921300004','info@elecpower.bj');

/* 5.6 Produit - Fournisseur */
INSERT INTO fournir (id_produit, id_fournisseur, prix_achat) VALUES
(1,1,400000),(1,2,410000),
(2,1,470000),(2,2,480000),
(3,1,150000),
(4,1,6000),(4,2,6200),
(5,1,9000),
(6,2,80000),
(7,3,2500),
(8,3,20000),(8,1,21000),
(9,1,32000),(9,2,33000),
(10,2,90000),
(11,4,48000);

/* 5.7 Ventes : insérées 'en_cours', lignes ajoutées, puis validées (déclenche stock + facture) */
INSERT INTO vente (id_vente, date_vente, id_client, matricule_commercial, statut) VALUES
(1 ,'2026-10-02',1,'EMP002','en_cours'),
(2 ,'2026-10-03',2,'EMP003','en_cours'),
(3 ,'2026-10-05',1,'EMP002','en_cours'),
(4 ,'2026-10-07',3,'EMP002','en_cours'),
(5 ,'2026-10-10',4,'EMP003','en_cours'),
(6 ,'2026-10-14',1,'EMP003','en_cours'),
(7 ,'2026-10-18',5,'EMP002','en_cours'),
(8 ,'2026-10-21',2,'EMP002','en_cours'),
(9 ,'2026-11-02',6,'EMP003','en_cours'),
(10,'2026-11-05',3,'EMP003','en_cours'),
(11,'2026-11-10',2,'EMP002','en_cours'),
(12,'2026-11-15',1,'EMP002','en_cours'),
(13,'2026-11-20',7,'EMP003','en_cours'),
(14,'2026-11-28',3,'EMP002','en_cours');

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
(14,7,30);

/* Validation des ventes (décrémentation du stock + génération des factures) */
UPDATE vente SET statut = 'validee' WHERE id_vente BETWEEN 1 AND 14;

/* 5.8 Paiements (ventes 6, 8, 12, 13 et 14 restent impayées) */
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

/* 5.9 Approvisionnement : une commande reçue, une commande en attente */
INSERT INTO commande_fournisseur (id_commande, date_commande, id_fournisseur, matricule_achats, statut) VALUES
(1,'2026-11-03',1,'EMP004','emise'),
(2,'2026-11-25',3,'EMP004','emise');

INSERT INTO ligne_commande (id_commande, id_produit, quantite, prix_achat) VALUES
(1,1,5,400000),
(1,3,4,150000),
(2,7,100,2500),
(2,8,20,20000);

/* Réception de la commande 1 par le Magasin (incrémente le stock, statut -> recue) */
INSERT INTO reception (id_reception, id_commande, date_reception, matricule_magasin) VALUES
(1,1,'2026-11-12','EMP005');
INSERT INTO ligne_reception (id_reception, id_produit, quantite_recue) VALUES
(1,1,5),(1,3,4);

/* ==========================================================================
   6. REQUÊTES SQL D'EXPLOITATION
   ========================================================================== */

/* 6.1 Les 5 produits les plus vendus (en quantité) */
SELECT p.id_produit, p.designation, SUM(l.quantite) AS quantite_vendue
FROM ligne_vente l
JOIN vente v   ON v.id_vente = l.id_vente AND v.statut = 'validee'
JOIN produit p ON p.id_produit = l.id_produit
GROUP BY p.id_produit, p.designation
ORDER BY quantite_vendue DESC
LIMIT 5;

/* 6.2 Clients ayant effectué moins de 3 achats (y compris ceux sans achat) */
SELECT c.id_client, c.nom, c.prenoms, COUNT(v.id_vente) AS nombre_achats
FROM client c
LEFT JOIN vente v ON v.id_client = c.id_client AND v.statut = 'validee'
GROUP BY c.id_client, c.nom, c.prenoms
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
SELECT id_fournisseur, raison_sociale, adresse, telephone, email
FROM fournisseur
ORDER BY raison_sociale;

/* 6.5 Produits du catalogue jamais vendus */
SELECT p.id_produit, p.designation, p.categorie, p.prix_unitaire, p.stock_disponible
FROM produit p
LEFT JOIN ligne_vente l ON l.id_produit = p.id_produit
WHERE l.id_produit IS NULL;

/* 6.6 Factures impayées (en attente de règlement) */
SELECT f.id_facture, f.numero, f.date_facture, c.nom AS client, f.montant_net
FROM facture f
JOIN vente v  ON v.id_vente = f.id_vente
JOIN client c ON c.id_client = v.id_client
LEFT JOIN paiement p ON p.id_facture = f.id_facture
WHERE p.id_paiement IS NULL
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

/* ==========================================================================
   7. ADMINISTRATION DE LA BASE (rôles et utilisateurs)
   ========================================================================== */

CREATE ROLE IF NOT EXISTS 'role_direction', 'role_commercial', 'role_achats',
                          'role_magasin', 'role_comptabilite', 'role_rh';

/* Direction : lecture seule sur l'ensemble de la base (rapports de gestion) */
GRANT SELECT ON africa_business.* TO 'role_direction';

/* Commercial : clients et ventes, lecture du catalogue et des factures */
GRANT SELECT, INSERT, UPDATE ON africa_business.client       TO 'role_commercial';
GRANT SELECT, INSERT, UPDATE ON africa_business.vente        TO 'role_commercial';
GRANT SELECT, INSERT, UPDATE, DELETE ON africa_business.ligne_vente TO 'role_commercial';
GRANT SELECT ON africa_business.produit TO 'role_commercial';
GRANT SELECT ON africa_business.facture TO 'role_commercial';

/* Achats : fournisseurs et commandes */
GRANT SELECT, INSERT, UPDATE ON africa_business.fournisseur          TO 'role_achats';
GRANT SELECT, INSERT, UPDATE, DELETE ON africa_business.fournir      TO 'role_achats';
GRANT SELECT, INSERT, UPDATE ON africa_business.commande_fournisseur TO 'role_achats';
GRANT SELECT, INSERT, UPDATE, DELETE ON africa_business.ligne_commande TO 'role_achats';
GRANT SELECT ON africa_business.produit TO 'role_achats';
GRANT SELECT ON africa_business.v_produits_seuil_critique TO 'role_achats';

/* Magasin : catalogue, stock et réceptions */
GRANT SELECT, INSERT, UPDATE ON africa_business.produit        TO 'role_magasin';
GRANT SELECT, INSERT ON africa_business.reception              TO 'role_magasin';
GRANT SELECT, INSERT ON africa_business.ligne_reception        TO 'role_magasin';
GRANT SELECT ON africa_business.commande_fournisseur           TO 'role_magasin';
GRANT SELECT ON africa_business.ligne_commande                 TO 'role_magasin';

/* Comptabilité : factures et paiements */
GRANT SELECT ON africa_business.facture   TO 'role_comptabilite';
GRANT SELECT ON africa_business.vente     TO 'role_comptabilite';
GRANT SELECT ON africa_business.client    TO 'role_comptabilite';
GRANT SELECT, INSERT, UPDATE ON africa_business.paiement TO 'role_comptabilite';
GRANT SELECT ON africa_business.v_facture_statut TO 'role_comptabilite';

/* RH : employés et comptes d'accès */
GRANT SELECT, INSERT, UPDATE, DELETE ON africa_business.employe TO 'role_rh';
GRANT SELECT, INSERT, UPDATE, DELETE ON africa_business.compte  TO 'role_rh';

/* Utilisateurs MySQL associés */
CREATE USER IF NOT EXISTS 'u_direction'@'localhost'    IDENTIFIED BY 'Direction#2026';
CREATE USER IF NOT EXISTS 'u_commercial'@'localhost'   IDENTIFIED BY 'Commercial#2026';
CREATE USER IF NOT EXISTS 'u_achats'@'localhost'       IDENTIFIED BY 'Achats#2026';
CREATE USER IF NOT EXISTS 'u_magasin'@'localhost'      IDENTIFIED BY 'Magasin#2026';
CREATE USER IF NOT EXISTS 'u_comptabilite'@'localhost' IDENTIFIED BY 'Compta#2026';
CREATE USER IF NOT EXISTS 'u_rh'@'localhost'           IDENTIFIED BY 'Rh#2026';

GRANT 'role_direction'    TO 'u_direction'@'localhost';
GRANT 'role_commercial'   TO 'u_commercial'@'localhost';
GRANT 'role_achats'       TO 'u_achats'@'localhost';
GRANT 'role_magasin'      TO 'u_magasin'@'localhost';
GRANT 'role_comptabilite' TO 'u_comptabilite'@'localhost';
GRANT 'role_rh'           TO 'u_rh'@'localhost';

SET DEFAULT ROLE ALL TO
    'u_direction'@'localhost', 'u_commercial'@'localhost', 'u_achats'@'localhost',
    'u_magasin'@'localhost', 'u_comptabilite'@'localhost', 'u_rh'@'localhost';

FLUSH PRIVILEGES;

/* Sauvegarde recommandée (à exécuter en ligne de commande, hors MySQL) :
   mysqldump -u root -p --routines --triggers africa_business > sauvegarde_africa_business.sql */
