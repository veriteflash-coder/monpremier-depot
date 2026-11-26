"""Paramètres de la stratégie et du risque (valeurs par défaut = hypothèses de départ, pas des valeurs optimisées)."""
from dataclasses import dataclass


@dataclass(frozen=True)
class StrategyParams:
    ema_fast: int = 50            # EMA rapide : direction de la tendance
    ema_slow: int = 200           # EMA lente : régime haussier / baissier
    adx_period: int = 14
    adx_min: float = 20.0         # filtre de régime : ADX >= seuil => marché en tendance (sinon range, pas d'entrée)
    atr_period: int = 14
    donchian: int = 40            # cassure du plus haut / plus bas des N bougies PRÉCÉDENTES
    vol_window: int = 500         # fenêtre du percentile de volatilité (ATR %)
    vol_max_quantile: float = 0.95  # filtre de volatilité : pas d'entrée si l'ATR % est dans les 5 % les plus extrêmes
    stop_atr: float = 2.0         # stop initial = entrée -/+ 2 ATR
    trail_atr: float = 3.0        # stop suiveur (chandelier) = extrême depuis l'entrée -/+ 3 ATR
    allow_short: bool = True

    @property
    def warmup(self) -> int:
        """Nombre de bougies avant que tous les indicateurs soient valides."""
        return max(self.ema_slow, self.donchian + 1, 3 * self.adx_period, self.vol_window) + 1


@dataclass(frozen=True)
class RiskParams:
    initial_capital: float = 5000.0
    risk_per_trade: float = 0.01      # 1 % du capital risqué par trade (frais et slippage du stop inclus)
    max_leverage: float = 3.0         # plafond de notionnel = 3 x capital, même si le stop est très serré
    daily_loss_limit: float = 0.03    # -3 % sur la journée (UTC) => on coupe et plus d'entrée jusqu'au lendemain
    max_drawdown: float = 0.20        # -20 % depuis le plus haut du capital => arrêt définitif (kill switch)
    fee_rate: float = 0.0005          # 0,05 % par exécution (taker)
    slippage_rate: float = 0.0002     # 0,02 % de slippage fixe par exécution
    slippage_atr: float = 0.05        # + 5 % de l'ATR : le slippage grandit avec la volatilité (stops en marché rapide)
    min_notional: float = 10.0        # taille minimale d'ordre
