"""Tests anti-biais : les features à t ne doivent pas changer quand on retire les bougies futures,
et le risque par trade doit respecter la limite."""
import numpy as np
import pandas as pd

from tendance_btc.config import StrategyParams, RiskParams
from tendance_btc.strategy import compute_features
from tendance_btc.backtest import run_range
from tendance_btc import data

SP = StrategyParams()
COLS = ["ema_fast", "ema_slow", "atr", "adx", "don_high", "don_low", "signal", "exit_long", "exit_short"]


def test_no_lookahead_in_features():
    df = data.synthetic(n=3000, seed=1)
    full = compute_features(df, SP)
    for cut in (800, 1500, 2999):
        part = compute_features(df.iloc[:cut], SP)
        pd.testing.assert_frame_equal(part[COLS], full[COLS].iloc[:cut], check_exact=False, rtol=1e-9)


def test_future_shock_does_not_change_past_signals():
    df = data.synthetic(n=3000, seed=2)
    shocked = df.copy()
    shocked.iloc[2000:, :4] *= 3.0   # on modifie violemment le futur
    a, b = compute_features(df, SP), compute_features(shocked, SP)
    assert (a["signal"].iloc[:2000] == b["signal"].iloc[:2000]).all()


def test_risk_per_trade_and_stops():
    df = data.synthetic(n=8000, seed=3)
    rp = RiskParams()
    res = run_range(compute_features(df, SP), SP, rp, SP.warmup, len(df))
    assert res["trades"], "aucun trade : test non significatif"
    for t in res["trades"]:
        assert t["initial_stop"] > 0
        # perte au stop (frais et slippage modélisés compris) <= 1 % du capital à l'entrée, sauf gap
        if t["exit_reason"] == "stop_loss":
            equity_at_entry = t["net_pnl"] / t["return_on_equity"]
            assert t["net_pnl"] >= -1.5 * rp.risk_per_trade * equity_at_entry
    assert np.isfinite(res["metrics"]["sharpe"])
