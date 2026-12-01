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

**Protection contre les gaps** (activée par défaut) : la position est fermée 15 min avant chaque fermeture du marché
(nuit, week-end, pause de cotation, lues dans les horaires de séance du symbole chez le broker), et aucune entrée
n'est prise pendant les 30 premières minutes après une réouverture, ni quand la fermeture arrive avant la fin de la
bougie suivante. Sur un marché coté 24 h/24 et 7 j/7, rien n'est fermé. À utiliser en M15 ou H1 : en D1, chaque
décision tombe à l'ouverture du marché et serait bloquée.

**Annonces économiques** (activé par défaut) : la position est fermée 30 min avant chaque annonce importante
des devises du symbole, aucune entrée de 30 min avant à au moins 60 min après l'annonce. Si le calendrier ne répond
pas, le robot n'ouvre rien. En direct, le robot lit le calendrier économique de MT5. Dans le testeur, ce calendrier
n'existe pas : copier `ExporterAnnonces.mq5` dans `MQL5/Scripts/`, le compiler, le lancer une fois sur un graphique
(compte connecté) ; il écrit `annonces_rsi.csv` dans le dossier commun, que le robot lit dans le testeur.
Pour un indice ou l'or, ajouter si besoin la devise dans « Autres devises » (ex. USD pour US500 ou XAUUSD).

**Break-even** (activé par défaut) : dès que le trade gagne plus de 40 pips, le stop passe au prix d'entrée + 2 pips
(spread et commission couverts) ;
la position continue jusqu'à sa sortie normale (RSI au-dessus de 50). Pip automatique : 10 points pour les symboles à 3 ou 5 décimales, sinon 1 point ;
pour l'or ou un indice, régler « Taille d'un pip en points » selon le broker.
