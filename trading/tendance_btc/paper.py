"""Paper trading (dry-run) : bougies réelles via CCXT (données publiques, aucune clé), exécutions SIMULÉES.

  python -m tendance_btc.paper --symbol BTC/USDT:USDT --timeframe 1h --journal logs/paper.jsonl

Aucun ordre réel n'est envoyé : ce module n'a volontairement pas de branche « live ».
Le moteur est le même que celui du backtest : mêmes règles, mêmes frais, même slippage modélisé.
"""
import argparse
import json
import logging
import time
from pathlib import Path

from .config import StrategyParams, RiskParams
from .engine import Engine
from .journal import Journal
from .strategy import compute_features
from . import data

log = logging.getLogger("trading")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--symbol", default="BTC/USDT:USDT")
    ap.add_argument("--timeframe", default="1h")
    ap.add_argument("--exchange", default="binanceusdm")
    ap.add_argument("--journal", default="logs/paper.jsonl")
    ap.add_argument("--state", default="logs/paper_state.json")
    ap.add_argument("--poll", type=int, default=30, help="secondes entre deux vérifications")
    args = ap.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(message)s")

    sp, rp = StrategyParams(), RiskParams()
    ex = data.make_exchange(args.exchange)
    journal = Journal(args.journal, echo=True)
    eng = Engine(sp, rp, journal=journal)
    limit = min(1500, sp.warmup + 200)
    last_ts = None
    journal({"t": time.time(), "event": "paper_start", "symbol": args.symbol, "timeframe": args.timeframe,
             "capital": rp.initial_capital})
    while True:
        try:
            df = data.fetch_recent(ex, args.symbol, args.timeframe, limit=limit)   # bougies CLÔTURÉES seulement
            if last_ts is None:
                last_ts = df.index[-1]   # on démarre à plat : l'historique ne sert qu'aux indicateurs
            new = df.index[df.index > last_ts]
            if len(new):
                feat = compute_features(df, sp)
                for t in new:
                    r = feat.loc[t]
                    eng.on_bar(t, r.open, r.high, r.low, r.close, r.atr, int(r.signal),
                               bool(r.exit_long), bool(r.exit_short))
                    journal({"t": t, "event": "bar", "close": r.close, "regime": r.regime,
                             "signal": int(r.signal), "equity": eng.last_equity})
                last_ts = new[-1]
                Path(args.state).write_text(json.dumps(eng.state(), default=str, indent=2))
                if eng.halted:
                    log.warning("Kill switch drawdown atteint : arrêt du paper trading.")
                    break
        except Exception as e:  # réseau, limite d'API… on journalise et on réessaie
            journal({"t": time.time(), "event": "error", "error": repr(e)})
        time.sleep(args.poll)


if __name__ == "__main__":
    main()
