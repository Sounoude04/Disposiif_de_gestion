@echo off
REM Sauvegarde complete de africa_business puis restauration dans africa_busines_test
REM Prerequis : administration_africa_business.sql deja execute (comptes + base de test crees)
REM mysqldump et mysql doivent etre dans le PATH (dossier bin de MySQL)

set FICHIER=sauvegarde_africa_business.sql

echo 1/2 Sauvegarde de africa_business (mot de passe de u_backup demande)...
mysqldump -u u_backup -p --single-transaction --triggers --routines --no-tablespaces --default-character-set=utf8mb4 --result-file=%FICHIER% africa_business
if errorlevel 1 goto erreur

echo 2/2 Restauration dans africa_busines_test (mot de passe de root demande)...
mysql -u root -p africa_busines_test -e "source %FICHIER%"
if errorlevel 1 goto erreur

echo Termine : %FICHIER% restaure dans africa_busines_test.
goto fin

:erreur
echo ERREUR : operation interrompue.

:fin
pause
