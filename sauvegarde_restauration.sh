#!/usr/bin/env bash
# Sauvegarde complète de africa_business puis restauration dans africa_busines_test
# Prérequis : administration_africa_business.sql déjà exécuté (comptes + base de test créés)
set -euo pipefail

FICHIER="sauvegarde_africa_business_$(date +%Y%m%d_%H%M%S).sql"

echo "1/2 Sauvegarde de africa_business (mot de passe de u_backup demandé)..."
mysqldump -u u_backup -p \
  --single-transaction --triggers --routines --no-tablespaces \
  --default-character-set=utf8mb4 \
  --result-file="$FICHIER" africa_business

echo "2/2 Restauration dans africa_busines_test (mot de passe de root demandé)..."
mysql -u root -p africa_busines_test -e "source $FICHIER"

echo "Terminé : $FICHIER restauré dans africa_busines_test."
