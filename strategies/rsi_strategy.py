import pandas as pd
from .base import BaseStrategy

class RSIStrategy(BaseStrategy):
    def __init__(self, period=10, oversold=38, overbought=62):
        super().__init__("RSI Mean Reversion")
        self.period = period; self.oversold = oversold; self.overbought = overbought
        self.params = {"rsi_period": period, "oversold": oversold, "overbought": overbought}

    def _rsi(self, s):
        d = s.diff()
        g = d.clip(lower=0).ewm(com=self.period-1, min_periods=self.period).mean()
        l = (-d.clip(upper=0)).ewm(com=self.period-1, min_periods=self.period).mean()
        return 100 - 100/(1 + g/l.replace(0,1e-10))

    def generate_signals(self, df):
        d = df.copy()
        d["rsi"] = self._rsi(d["close"])
        d["signal"] = 0
        d.loc[(d["rsi"] < self.oversold) & (d["rsi"].shift(1) >= self.oversold), "signal"] = 1
        d.loc[(d["rsi"] > self.overbought) & (d["rsi"].shift(1) <= self.overbought), "signal"] = -1
        return d.dropna(subset=["rsi"])
