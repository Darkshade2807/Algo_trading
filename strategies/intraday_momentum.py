import pandas as pd
from .base import BaseStrategy

class IntradayMomentumStrategy(BaseStrategy):
    def __init__(self, breakout_bars=2, ema_exit=3, vol_multiplier=1.0):
        super().__init__("Intraday Momentum")
        self.breakout_bars = breakout_bars; self.ema_exit = ema_exit; self.vol_multiplier = vol_multiplier
        self.params = {"breakout_bars": breakout_bars, "ema_exit": ema_exit, "vol_multiplier": vol_multiplier}

    def generate_signals(self, df):
        d = df.copy()
        d["prev_high"]  = d["high"].shift(1).rolling(self.breakout_bars).max()
        d["ema_exit"]   = d["close"].ewm(span=self.ema_exit).mean()
        d["avg_volume"] = d["volume"].rolling(self.breakout_bars).mean()
        d["signal"] = 0
        d.loc[(d["close"] > d["prev_high"]) & (d["volume"] > d["avg_volume"] * self.vol_multiplier), "signal"] = 1
        d.loc[(d["close"] < d["ema_exit"]) & (d["signal"] == 0), "signal"] = -1
        return d.dropna(subset=["prev_high","ema_exit"])
