"""Signaux de la stratégie, calculés à la CLÔTURE de chaque bougie et exécutés à l'OUVERTURE de la suivante.

Long  : close > EMA200, EMA50 > EMA200, ADX >= seuil, volatilité non extrême, close > plus haut Donchian précédent.
Short : symétrique.
Sortie de tendance : EMA50 repasse sous (long) / au-dessus (short) de l'EMA200.
"""
import numpy as np
import pandas as pd

from .config import StrategyParams
from . import indicators as ind


def compute_features(df: pd.DataFrame, p: StrategyParams) -> pd.DataFrame:
    out = df[["open", "high", "low", "close"]].copy()
    c = out["close"]
    out["ema_fast"] = ind.ema(c, p.ema_fast)
    out["ema_slow"] = ind.ema(c, p.ema_slow)
    out["atr"] = ind.atr(out, p.atr_period)
    out["adx"] = ind.adx(out, p.adx_period)
    out["don_high"], out["don_low"] = ind.donchian_prev(out, p.donchian)

    atr_pct = out["atr"] / c
    # percentile glissant sur le passé (fenêtre se terminant à t inclus, bougie t clôturée)
    vol_cap = atr_pct.rolling(p.vol_window, min_periods=p.vol_window).quantile(p.vol_max_quantile)

    trending = out["adx"] >= p.adx_min            # filtre de régime tendance / range
    vol_ok = atr_pct <= vol_cap                   # filtre de volatilité extrême
    bull = (c > out["ema_slow"]) & (out["ema_fast"] > out["ema_slow"])
    bear = (c < out["ema_slow"]) & (out["ema_fast"] < out["ema_slow"])

    long_sig = bull & trending & vol_ok & (c > out["don_high"])
    short_sig = bear & trending & vol_ok & (c < out["don_low"]) & p.allow_short

    valid = out[["ema_slow", "atr", "adx", "don_high"]].notna().all(axis=1) & vol_cap.notna()
    out["signal"] = np.where(valid & long_sig, 1, np.where(valid & short_sig, -1, 0)).astype(int)
    out["exit_long"] = (out["ema_fast"] < out["ema_slow"]).fillna(False)
    out["exit_short"] = (out["ema_fast"] > out["ema_slow"]).fillna(False)
    out["regime"] = np.where(~valid, "warmup", np.where(trending, "trend", "range"))
    return out
