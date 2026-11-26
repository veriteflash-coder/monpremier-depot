"""Moteur bougie par bougie, commun au backtest et au paper trading.

Ordre des opérations pour la bougie t (aucune donnée future) :
  1. OUVERTURE  : on exécute les ordres décidés à la clôture de t-1 (sortie, puis entrée) au prix d'ouverture + slippage.
  2. INTRABARRE : stop touché ? (low/high de t contre le stop fixé à la clôture de t-1). Gap => exécution à l'ouverture.
                  Hypothèse prudente : si le stop est dans la bougie, il est considéré touché, même sur la bougie d'entrée.
  3. CLÔTURE    : valorisation, limites de risque, mise à jour du stop suiveur avec l'ATR de t, nouveaux signaux.
Le slippage et le stop utilisent l'ATR connu à la clôture précédente.
"""
from dataclasses import dataclass, asdict
import math

from .config import StrategyParams, RiskParams


@dataclass
class Position:
    side: int                 # +1 long, -1 short
    qty: float
    entry_time: object
    entry_price: float
    stop: float
    initial_stop: float
    extreme: float            # plus haut (long) / plus bas (short) depuis l'entrée
    entry_fee: float
    entry_slip_cost: float
    risk_cash: float
    equity_at_entry: float
    reason: str


class Engine:
    def __init__(self, sp: StrategyParams, rp: RiskParams, equity: float | None = None, journal=None):
        self.sp, self.rp = sp, rp
        self.cash = rp.initial_capital if equity is None else equity
        self.journal = journal or (lambda e: None)
        self.pos: Position | None = None
        self.pending_exit: str | None = None
        self.pending_entry: tuple[int, str] | None = None
        self.last_equity = self.cash
        self.peak = self.cash
        self.last_atr = math.nan
        self.day = None
        self.day_start = self.cash
        self.day_blocked = False
        self.halted = False
        self.trades: list[dict] = []
        self.equity_curve: list[tuple] = []

    # ------------------------------------------------------------------ outils
    def _slip(self, price: float) -> float:
        a = self.last_atr if not math.isnan(self.last_atr) else 0.0
        return price * self.rp.slippage_rate + self.rp.slippage_atr * a

    def _mark(self, price: float) -> float:
        if not self.pos:
            return self.cash
        return self.cash + self.pos.side * self.pos.qty * (price - self.pos.entry_price)

    # ------------------------------------------------------------------ ordres
    def _open(self, t, price: float, side: int, reason: str) -> None:
        atr = self.last_atr
        if math.isnan(atr) or atr <= 0:
            return
        slip = self._slip(price)
        fill = price + side * slip
        stop = fill - side * self.sp.stop_atr * atr
        if (side == 1 and stop <= 0):
            return
        # risque par unité = distance au stop + frais aller/retour + slippage estimé à la sortie
        per_unit = abs(fill - stop) + self.rp.fee_rate * (fill + stop) + self._slip(stop)
        equity = self.cash  # à plat : capital = cash
        risk_cash = equity * self.rp.risk_per_trade
        qty = risk_cash / per_unit
        qty = min(qty, equity * self.rp.max_leverage / fill)   # plafond de levier
        if qty * fill < self.rp.min_notional:
            self.journal({"t": t, "event": "entry_skipped", "reason": "below_min_notional"})
            return
        fee = qty * fill * self.rp.fee_rate
        self.cash -= fee
        self.pos = Position(side, qty, t, fill, stop, stop, fill, fee, qty * slip,
                            qty * per_unit, equity, reason)
        self.journal({"t": t, "event": "entry", "side": "long" if side == 1 else "short", "qty": qty,
                      "price": fill, "ref_price": price, "slippage": slip, "fee": fee, "stop": stop,
                      "risk_cash": qty * per_unit, "reason": reason})

    def _close(self, t, raw_price: float, reason: str) -> None:
        p = self.pos
        slip = self._slip(raw_price)
        fill = raw_price - p.side * slip
        gross = p.side * p.qty * (fill - p.entry_price)
        fee = p.qty * fill * self.rp.fee_rate
        self.cash += gross - fee
        net = gross - fee - p.entry_fee
        trade = {"entry_time": p.entry_time, "exit_time": t, "side": "long" if p.side == 1 else "short",
                 "qty": p.qty, "entry_price": p.entry_price, "exit_price": fill, "initial_stop": p.initial_stop,
                 "entry_reason": p.reason, "exit_reason": reason, "gross_pnl": gross,
                 "fees": fee + p.entry_fee, "slippage_cost": p.entry_slip_cost + p.qty * slip,
                 "net_pnl": net, "r_multiple": net / p.risk_cash if p.risk_cash else 0.0,
                 "return_on_equity": net / p.equity_at_entry}
        self.trades.append(trade)
        self.journal({"t": t, "event": "exit", **trade})
        self.pos = None

    # ------------------------------------------------------------------ boucle
    def on_bar(self, t, o: float, h: float, l: float, c: float,
               atr: float, signal: int, exit_long: bool, exit_short: bool) -> None:
        # nouveau jour UTC : la limite journalière repart du capital de la clôture précédente
        d = t.date() if hasattr(t, "date") else None
        if d != self.day:
            self.day, self.day_start, self.day_blocked = d, self.last_equity, False

        # 1. ouverture
        if self.pending_exit and self.pos:
            self._close(t, o, self.pending_exit)
        self.pending_exit = None
        if self.pending_entry and self.pos is None and not self.halted and not self.day_blocked:
            self._open(t, o, *self.pending_entry)
        self.pending_entry = None

        # 2. stop intrabarre
        p = self.pos
        if p:
            hit = (p.side == 1 and l <= p.stop) or (p.side == -1 and h >= p.stop)
            if hit:
                raw = min(o, p.stop) if p.side == 1 else max(o, p.stop)
                self._close(t, raw, "stop_loss" if p.stop == p.initial_stop else "trailing_stop")

        # 3. clôture
        eq = self._mark(c)
        self.last_equity = eq
        self.peak = max(self.peak, eq)
        if not math.isnan(atr):
            self.last_atr = atr

        if not self.halted and eq <= self.peak * (1 - self.rp.max_drawdown):
            self.halted = True
            self.journal({"t": t, "event": "kill_switch", "equity": eq, "peak": self.peak})
            if self.pos:
                self.pending_exit = "max_drawdown_kill"
        if not self.day_blocked and eq <= self.day_start * (1 - self.rp.daily_loss_limit):
            self.day_blocked = True
            self.journal({"t": t, "event": "daily_loss_limit", "equity": eq, "day_start": self.day_start})
            if self.pos:
                self.pending_exit = "daily_loss_limit"

        p = self.pos
        if p and not self.pending_exit and not math.isnan(atr):
            if p.side == 1:
                p.extreme = max(p.extreme, h)
                p.stop = max(p.stop, p.extreme - self.sp.trail_atr * atr)   # le stop ne recule jamais
                if exit_long:
                    self.pending_exit = "trend_flip"
            else:
                p.extreme = min(p.extreme, l)
                p.stop = min(p.stop, p.extreme + self.sp.trail_atr * atr)
                if exit_short:
                    self.pending_exit = "trend_flip"

        if not self.halted and not self.day_blocked and signal != 0:
            reason = "donchian_breakout_up" if signal == 1 else "donchian_breakout_down"
            if self.pos is None:
                self.pending_entry = (signal, reason)
            elif signal == -self.pos.side:
                self.pending_exit = "reverse_signal"
                self.pending_entry = (signal, reason)

        self.equity_curve.append((t, eq))

    def force_close(self, t, price: float, reason: str = "end_of_period") -> None:
        if self.pos:
            self._close(t, price, reason)
            if self.equity_curve:
                self.equity_curve[-1] = (t, self.cash)
        self.pending_entry = self.pending_exit = None

    def state(self) -> dict:
        return {"cash": self.cash, "equity": self.last_equity, "peak": self.peak, "halted": self.halted,
                "day_blocked": self.day_blocked, "position": asdict(self.pos) if self.pos else None}
