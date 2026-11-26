"""Données OHLCV : CSV, CCXT (bougies clôturées uniquement) ou série synthétique pour tester le code."""
import time
import numpy as np
import pandas as pd

TF_MS = {"1m": 60_000, "5m": 300_000, "15m": 900_000, "1h": 3_600_000, "4h": 14_400_000, "1d": 86_400_000}


def _to_df(rows) -> pd.DataFrame:
    df = pd.DataFrame(rows, columns=["ts", "open", "high", "low", "close", "volume"])
    df["ts"] = pd.to_datetime(df["ts"], unit="ms", utc=True)
    return df.drop_duplicates("ts").set_index("ts").sort_index().astype(float)


def drop_unclosed(df: pd.DataFrame, timeframe: str, now_ms: int | None = None) -> pd.DataFrame:
    """Retire la bougie en cours : sa clôture n'existe pas encore (source classique de lookahead en live)."""
    now_ms = now_ms or int(time.time() * 1000)
    close_ms = df.index.view("int64") // 1_000_000 + TF_MS[timeframe]
    return df[close_ms <= now_ms]


def load_csv(path: str) -> pd.DataFrame:
    df = pd.read_csv(path)
    ts = df.columns[0]
    df[ts] = pd.to_datetime(df[ts], utc=True)
    return df.set_index(ts).sort_index()[["open", "high", "low", "close", "volume"]].astype(float)


def make_exchange(exchange_id: str = "binanceusdm"):
    import ccxt  # dépendance optionnelle
    return getattr(ccxt, exchange_id)({"enableRateLimit": True})


def fetch_ccxt(symbol: str, timeframe: str, since: str, exchange_id: str = "binanceusdm",
               until: str | None = None) -> pd.DataFrame:
    ex = make_exchange(exchange_id)
    since_ms = ex.parse8601(pd.Timestamp(since, tz="UTC").isoformat())
    end_ms = ex.parse8601(pd.Timestamp(until, tz="UTC").isoformat()) if until else ex.milliseconds()
    rows = []
    while since_ms < end_ms:
        batch = ex.fetch_ohlcv(symbol, timeframe, since=since_ms, limit=1000)
        if not batch:
            break
        rows += batch
        since_ms = batch[-1][0] + TF_MS[timeframe]
    df = _to_df(rows)
    return drop_unclosed(df[df.index < pd.Timestamp(end_ms, unit="ms", tz="UTC")], timeframe)


def fetch_recent(ex, symbol: str, timeframe: str, limit: int = 1000) -> pd.DataFrame:
    return drop_unclosed(_to_df(ex.fetch_ohlcv(symbol, timeframe, limit=limit)), timeframe)


def synthetic(n: int = 20_000, seed: int = 42, start: str = "2023-01-01") -> pd.DataFrame:
    """Marche aléatoire à régimes (tendance haussière, baissière, range) : sert à TESTER le code, pas la stratégie."""
    rng = np.random.default_rng(seed)
    drift = np.zeros(n)
    vol = np.zeros(n)
    i = 0
    while i < n:
        length = rng.integers(200, 1500)
        regime = rng.choice(["up", "down", "range"], p=[0.35, 0.25, 0.40])
        drift[i:i + length] = {"up": 0.0004, "down": -0.0004, "range": 0.0}[regime]
        vol[i:i + length] = rng.uniform(0.004, 0.012)
        i += length
    rets = drift + vol * rng.standard_t(4, n) / np.sqrt(2)
    close = 30_000 * np.exp(np.cumsum(rets))
    open_ = np.r_[close[0], close[:-1]]
    wick = np.abs(rng.normal(0, vol / 2, n))
    high = np.maximum(open_, close) * (1 + wick)
    low = np.minimum(open_, close) * (1 - np.abs(rng.normal(0, vol / 2, n)))
    idx = pd.date_range(start, periods=n, freq="1h", tz="UTC")
    return pd.DataFrame({"open": open_, "high": high, "low": low, "close": close,
                         "volume": rng.uniform(100, 1000, n)}, index=idx)
