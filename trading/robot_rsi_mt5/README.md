# robot_rsi_mt5 : robot RSI pour MetaTrader 5

Projet indépendant. Un seul fichier : `RobotRSI.mq5`.

**Installer** : MetaTrader 5 > Fichier > Ouvrir le dossier des données > `MQL5/Experts/`, y copier `RobotRSI.mq5`,
l'ouvrir dans MetaEditor et compiler (F7).

**Règle filtrée** (par défaut) : achat quand le RSI(14) passe sous 30 sur la bougie qui vient de clôturer,
si la clôture est au-dessus de la MM200 ; sortie quand le RSI clôture au-dessus de 50 ; stop sous le plus bas
des 10 dernières bougies ; 1 % du solde risqué.

**ModeNaif = true** : achat quand le RSI clôture sous 30, sortie quand il clôture au-dessus de 70, sans filtre de
tendance (achat uniquement : « vente » = fermeture de l'achat). Même stop et même risque, pour une comparaison juste.

**Comparer** : testeur de stratégie, même symbole, même période, mêmes dates, modèle « Chaque tick basé sur des ticks
réels », lancé une fois avec ModeNaif = false et une fois avec ModeNaif = true.
