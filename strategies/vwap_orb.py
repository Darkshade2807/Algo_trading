import pandas as pd
from .base import BaseStrategy

class VWAPORBStrategy(BaseStrategy):
    def __init__(self, orb_bars=2, vwap_window=5):
        super().__init__("VWAP + ORB")
        self.orb_bars = orb_bars; self.vwap_window = vwap_window
        self.params = {"orb_bars": orb_bars, "vwap_window": vwap_window}

    def _vwap(self, df, w):
        tp = (df["high"] + df["low"] + df["close"]) / 3
        return (tp * df["volume"]).rolling(w).sum() / df["volume"].rolling(w).sum()

    def generate_signals(self, df):
        d = df.copy()
        d["vwap"]     = self._vwap(d, self.vwap_window)
        d["orb_high"] = d["high"].rolling(self.orb_bars).max().shift(1)
        d["orb_low"]  = d["low"].rolling(self.orb_bars).min().shift(1)
        d["signal"] = 0
        d.loc[(d["close"] > d["orb_high"]) & (d["close"] > d["vwap"]), "signal"] = 1
        d.loc[(d["close"] < d["vwap"]) & (d["signal"] == 0), "signal"] = -1
        return d.dropna(subset=["vwap","orb_high"])
