# tendance_btc : suivi de tendance avec filtre de régime

Projet de trading indépendant du kit de shorts. Python, pandas et numpy ; CCXT pour les vraies données et le paper trading.

Hypothèses par défaut (dans `config.py`) : BTC/USDT perpétuel (Binance USDⓈ-M), bougies de 1 h, 5 000 € de capital,
1 % de risque par trade, 0,05 % de frais par exécution, slippage de 0,02 % + 5 % de l'ATR.

## Logique
- **Régime** : EMA50 > EMA200 et clôture > EMA200 (haussier), l'inverse pour baissier ; ADX(14) ≥ 20 (tendance, sinon range : pas d'entrée) ;
  ATR % sous son 95e percentile sur 500 bougies (pas d'entrée en volatilité extrême).
- **Entrée** : clôture au-dessus du plus haut des 40 bougies précédentes (long), au-dessous du plus bas (short).
  Signal calculé à la clôture de t, exécuté à l'ouverture de t+1.
- **Sortie** : stop initial à 2 ATR, puis stop suiveur (chandelier) à 3 ATR de l'extrême atteint, qui ne recule jamais ;
  sortie aussi quand l'EMA50 recroise l'EMA200, et retournement sur le signal opposé.
- **Risque** : taille = (1 % du capital) / (distance au stop + frais + slippage estimé), plafonnée à 3x de levier ;
  -3 % sur la journée : on coupe et plus d'entrée jusqu'au lendemain (UTC) ; -20 % depuis le plus haut : arrêt définitif.

## Commandes (depuis le dossier `trading/`)
```
pip install -r tendance_btc/requirements.txt
python -m pytest tendance_btc/tests                                   # tests anti-lookahead et risque
python -m tendance_btc.backtest --source synthetic --mode wf          # vérifier le code
python -m tendance_btc.backtest --source ccxt --since 2021-01-01 --mode wf
python -m tendance_btc.backtest --source ccxt --mode single --journal logs/bt.jsonl --trades-csv logs/trades.csv
python -m tendance_btc.paper --journal logs/paper.jsonl               # paper trading, aucun ordre réel
```
Modes : `single` (paramètres par défaut, tout l'historique), `split` (optimisation sur 70 %, test sur 30 %),
`wf` (walk-forward : 1 an d'optimisation, 3 mois hors échantillon, en glissant).
