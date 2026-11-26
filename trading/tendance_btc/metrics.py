"""Statistiques de performance."""
import numpy as np
import pandas as pd


def bars_per_year(index: pd.DatetimeIndex) -> float:
    step = pd.Series(index).diff().median()
    return pd.Timedelta(days=365) / step  # crypto : marché ouvert 24/7


def max_drawdown(equity: pd.Series) -> float:
    return float((equity / equity.cummax() - 1).min()) if len(equity) else 0.0


def compute(equity: pd.Series, trades: list[dict], start_equity: float) -> dict:
    r = equity.pct_change().dropna()
    bpy = bars_per_year(equity.index) if len(equity) > 2 else np.nan
    sharpe = float(r.mean() / r.std() * np.sqrt(bpy)) if len(r) > 1 and r.std() > 0 else 0.0
    pnl = np.array([t["net_pnl"] for t in trades]) if trades else np.array([])
    wins, losses = pnl[pnl > 0].sum(), -pnl[pnl < 0].sum()
    years = (equity.index[-1] - equity.index[0]) / pd.Timedelta(days=365) if len(equity) > 1 else 0
    final = float(equity.iloc[-1]) if len(equity) else start_equity
    return {
        "total_return": final / start_equity - 1,
        "cagr": (final / start_equity) ** (1 / years) - 1 if years > 0 and final > 0 else np.nan,
        "max_drawdown": max_drawdown(equity),
        "sharpe": sharpe,
        "win_rate": float((pnl > 0).mean()) if len(pnl) else 0.0,
        "profit_factor": float(wins / losses) if losses > 0 else (np.inf if wins > 0 else 0.0),
        "n_trades": int(len(pnl)),
        "avg_r": float(np.mean([t["r_multiple"] for t in trades])) if trades else 0.0,
        "fees_paid": float(sum(t["fees"] for t in trades)),
        "slippage_paid": float(sum(t["slippage_cost"] for t in trades)),
        "final_equity": final,
    }


def monte_carlo_drawdown(trades: list[dict], n: int = 2000, seed: int = 0) -> dict:
    """Mélange l'ordre des trades (rendement par trade sur le capital) : distribution du drawdown max."""
    rets = np.array([t["return_on_equity"] for t in trades])
    if len(rets) < 5:
        return {}
    rng = np.random.default_rng(seed)
    dds = []
    for _ in range(n):
        eq = np.cumprod(1 + rng.permutation(rets))
        dds.append((eq / np.maximum.accumulate(eq) - 1).min())
    dds = np.array(dds)
    return {"dd_p50": float(np.percentile(dds, 50)), "dd_p95": float(np.percentile(dds, 5)),
            "dd_worst": float(dds.min())}


def fmt(m: dict) -> str:
    pct = lambda x: f"{x * 100:7.2f} %"
    return (f"rendement total {pct(m['total_return'])} | drawdown max {pct(m['max_drawdown'])} | "
            f"Sharpe {m['sharpe']:5.2f} | win rate {pct(m['win_rate'])} | profit factor {m['profit_factor']:5.2f} | "
            f"trades {m['n_trades']:4d} | R moyen {m['avg_r']:5.2f} | frais {m['fees_paid']:8.2f} | "
            f"slippage {m['slippage_paid']:8.2f}")
