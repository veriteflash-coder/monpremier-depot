"""Backtest simple, split train/test et walk-forward.

Exemples (depuis le dossier trading/) :
  python -m tendance_btc.backtest --source synthetic --mode wf
  python -m tendance_btc.backtest --source ccxt --symbol BTC/USDT:USDT --timeframe 1h --since 2021-01-01 --mode wf
  python -m tendance_btc.backtest --source csv --csv btc_1h.csv --mode split
"""
import argparse
import itertools
import logging
from dataclasses import replace

import numpy as np
import pandas as pd

from .config import StrategyParams, RiskParams
from .engine import Engine
from .journal import Journal
from .strategy import compute_features
from . import metrics, data

# Petite grille volontairement réduite : 27 combinaisons, paramètres « ronds » (limite la sur-optimisation)
GRID = {"donchian": [20, 40, 55], "stop_atr": [1.5, 2.0, 3.0], "adx_min": [15.0, 20.0, 25.0]}
MIN_TRADES_TRAIN = 15


def run_range(feat: pd.DataFrame, sp: StrategyParams, rp: RiskParams, start: int, end: int,
              equity: float | None = None, journal=None) -> dict:
    """Fait tourner le moteur sur les bougies [start, end) de features déjà calculées (causales)."""
    eng = Engine(sp, rp, equity=equity, journal=journal)
    cols = [feat[c].to_numpy() for c in ("open", "high", "low", "close", "atr", "signal", "exit_long", "exit_short")]
    idx = feat.index
    for i in range(start, end):
        o, h, l, c, a, s, el, es = (col[i] for col in cols)
        eng.on_bar(idx[i], o, h, l, c, a, int(s), bool(el), bool(es))
    eng.force_close(idx[end - 1], cols[3][end - 1])   # positions fermées en fin de période
    eq = pd.Series([e for _, e in eng.equity_curve], index=[t for t, _ in eng.equity_curve])
    start_eq = rp.initial_capital if equity is None else equity
    return {"equity": eq, "trades": eng.trades, "metrics": metrics.compute(eq, eng.trades, start_eq),
            "engine": eng}


def grid_params(base: StrategyParams):
    keys = list(GRID)
    for values in itertools.product(*GRID.values()):
        yield replace(base, **dict(zip(keys, values)))


class FeatureCache:
    """Les indicateurs sont causaux (vérifié par tests/test_lookahead.py) : on peut les calculer une fois sur tout
    l'historique puis ne lire que la fenêtre voulue, sans fuite d'information."""
    def __init__(self, df):
        self.df, self.cache = df, {}

    def get(self, sp):
        if sp not in self.cache:
            self.cache[sp] = compute_features(self.df, sp)
        return self.cache[sp]


def optimize(fc: FeatureCache, base: StrategyParams, rp: RiskParams, start: int, end: int):
    rows = []
    for sp in grid_params(base):
        m = run_range(fc.get(sp), sp, rp, start, end)["metrics"]
        score = m["sharpe"] if m["n_trades"] >= MIN_TRADES_TRAIN else -np.inf
        rows.append({**{k: getattr(sp, k) for k in GRID}, **m, "score": score, "sp": sp})
    table = pd.DataFrame(rows).sort_values("score", ascending=False)
    return table.iloc[0]["sp"], table


def walk_forward(df, base, rp, train_bars, test_bars):
    fc = FeatureCache(df)
    warm = base.warmup
    i = warm + train_bars
    equity = rp.initial_capital
    folds, oos_eq, oos_trades = [], [], []
    while i < len(df):
        tr, te = (i - train_bars, i), (i, min(i + test_bars, len(df)))
        best, table = optimize(fc, base, rp, *tr)
        is_m = table.iloc[0]
        res = run_range(fc.get(best), best, rp, *te, equity=equity)
        equity = res["metrics"]["final_equity"]
        oos_eq.append(res["equity"])
        oos_trades += res["trades"]
        folds.append({"test_start": df.index[te[0]].date(), "test_end": df.index[te[1] - 1].date(),
                      **{k: getattr(best, k) for k in GRID},
                      "IS_sharpe": is_m["sharpe"], "OOS_sharpe": res["metrics"]["sharpe"],
                      "OOS_return": res["metrics"]["total_return"], "OOS_trades": res["metrics"]["n_trades"]})
        i += test_bars
    eq = pd.concat(oos_eq)
    return pd.DataFrame(folds), eq, oos_trades, metrics.compute(eq, oos_trades, rp.initial_capital)


def report(title, m, trades=None):
    print(f"\n=== {title} ===\n{metrics.fmt(m)}")
    if trades:
        mc = metrics.monte_carlo_drawdown(trades)
        if mc:
            print(f"Monte Carlo (ordre des trades mélangé) : DD médian {mc['dd_p50']:.1%}, "
                  f"DD 95e pct {mc['dd_p95']:.1%}, pire {mc['dd_worst']:.1%}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--source", choices=["synthetic", "csv", "ccxt"], default="synthetic")
    ap.add_argument("--csv")
    ap.add_argument("--symbol", default="BTC/USDT:USDT")
    ap.add_argument("--timeframe", default="1h")
    ap.add_argument("--since", default="2021-01-01")
    ap.add_argument("--exchange", default="binanceusdm")
    ap.add_argument("--mode", choices=["single", "split", "wf"], default="wf")
    ap.add_argument("--train-bars", type=int, default=24 * 365)     # 1 an d'entraînement
    ap.add_argument("--test-bars", type=int, default=24 * 90)       # 3 mois hors échantillon
    ap.add_argument("--journal", help="fichier JSONL des événements (mode single)")
    ap.add_argument("--trades-csv", help="export des trades")
    args = ap.parse_args()
    logging.basicConfig(level=logging.WARNING)

    if args.source == "synthetic":
        df = data.synthetic()
    elif args.source == "csv":
        df = data.load_csv(args.csv)
    else:
        df = data.fetch_ccxt(args.symbol, args.timeframe, args.since, args.exchange)
    sp, rp = StrategyParams(), RiskParams()
    print(f"{len(df)} bougies, {df.index[0]} -> {df.index[-1]}")
    bh = df["close"].iloc[-1] / df["close"].iloc[sp.warmup] - 1
    print(f"Buy & hold sur la même période : {bh:.1%}")

    if args.mode == "single":
        j = Journal(args.journal, echo=False) if args.journal else None
        res = run_range(compute_features(df, sp), sp, rp, sp.warmup, len(df), journal=j)
        report("Paramètres par défaut, tout l'historique (PAS une estimation hors échantillon)", res["metrics"],
               res["trades"])
        trades = res["trades"]
    elif args.mode == "split":
        cut = sp.warmup + int((len(df) - sp.warmup) * 0.7)
        fc = FeatureCache(df)
        best, table = optimize(fc, sp, rp, sp.warmup, cut)
        print("\nTop 5 sur le train :")
        print(table.drop(columns="sp").head(5)[list(GRID) + ["sharpe", "total_return", "max_drawdown", "n_trades"]]
              .to_string(index=False))
        report("TRAIN 70 % (optimisé)", table.iloc[0].to_dict())
        res = run_range(fc.get(best), best, rp, cut, len(df))
        report(f"TEST 30 % hors échantillon, params {dict((k, getattr(best, k)) for k in GRID)}",
               res["metrics"], res["trades"])
        trades = res["trades"]
    else:
        folds, eq, trades, m = walk_forward(df, sp, rp, args.train_bars, args.test_bars)
        pd.set_option("display.width", 200)
        print("\nPlis walk-forward :")
        print(folds.to_string(index=False, float_format=lambda x: f"{x:.3f}"))
        report("WALK-FORWARD : équité hors échantillon enchaînée", m, trades)
        ratio = folds["OOS_sharpe"].mean() / folds["IS_sharpe"].mean() if folds["IS_sharpe"].mean() else np.nan
        print(f"Efficacité walk-forward (Sharpe OOS / IS) : {ratio:.2f}  (< 0.5 = signe de sur-optimisation)")
        print(f"Stabilité des paramètres choisis : {folds[list(GRID)].nunique().to_dict()} valeurs distinctes")

    if args.trades_csv and trades:
        pd.DataFrame(trades).to_csv(args.trades_csv, index=False)
        print(f"Trades exportés : {args.trades_csv}")


if __name__ == "__main__":
    main()
